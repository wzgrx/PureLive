// PureLive Windows output, for the media_kit_video 2.0.1 channel ABI.
#include "video_output_manager.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <condition_variable>
#include <thread>
#include <cstring>
#include <mutex>
#include <new>
#include <utility>
#include <vector>
#include <client.h>
#include <render.h>
#include <render_gl.h>

#include "angle_surface_manager.h"
#include "thread_pool.h"

namespace {
using Gpu = FlutterDesktopGpuSurfaceDescriptor;
using Cpu = FlutterDesktopPixelBuffer;
using Variant = flutter::TextureVariant;
using Surface = ANGLESurfaceManager;

struct Frame {
  Gpu gpu{};
  Microsoft::WRL::ComPtr<ID3D11Texture2D> resource;
  struct Buffer {
    std::vector<uint8_t> bytes;
    std::atomic<unsigned> readers{0};
  };
  std::array<Buffer, 3> pool;
  std::atomic<int> latest{0};
  int width = 1;
  int height = 1;
  std::mutex access;

  // The producer is serial. Only the raster thread can add a reader
  // and it can only claim the current published index, under access.
  int writable() {
    std::lock_guard<std::mutex> lock(access);
    for (int i = 0; i < 3; ++i) {
      if (latest.load() != i && pool[i].readers.load() == 0) return i;
    }
    return -1;
  }

  struct ReadPixels {
    Cpu view{};
    std::shared_ptr<Frame> frame;
    int index = 0;
  };

  static const Cpu* pixels(const std::shared_ptr<Frame>& frame) {
    auto* lease = new (std::nothrow) ReadPixels;
    if (!lease) return nullptr;
    lease->frame = frame;
    {
      std::lock_guard<std::mutex> lock(frame->access);
      lease->index = frame->latest.load();
      auto& buffer = frame->pool[lease->index];
      ++buffer.readers;
      lease->view.buffer = buffer.bytes.data();
    }
    lease->view.width = frame->width;
    lease->view.height = frame->height;
    lease->view.release_context = lease;
    lease->view.release_callback = [](void* context) {
      auto* read = static_cast<ReadPixels*>(context);
      --read->frame->pool[read->index].readers;
      delete read;
    };
    return &lease->view;
  }

  struct ReadGpu {
    Gpu view{};
    std::shared_ptr<Frame> frame;
  };

  static const Gpu* surface(const std::shared_ptr<Frame>& frame) {
    auto* lease = new (std::nothrow) ReadGpu;
    if (!lease) return nullptr;
    lease->frame = frame;
    lease->view = frame->gpu;
    lease->view.release_context = lease;
    lease->view.release_callback = [](void* context) {
      delete static_cast<ReadGpu*>(context);
    };
    return &lease->view;
  }
};

struct Registration {
  int64_t id = -1;
  std::shared_ptr<Frame> frame;
  std::unique_ptr<Variant> texture;
};

std::pair<int, int> dimensions(mpv_handle* player,
                               const VideoOutputConfiguration& config,
                               bool software) {
  int64_t w = 0, h = 0, angle = 0;
  mpv_node result{};
  if (mpv_get_property(player, "video-out-params", MPV_FORMAT_NODE, &result) >= 0) {
    if (result.format == MPV_FORMAT_NODE_MAP && result.u.list) {
      const auto& map = *result.u.list;
      for (int i = 0; i < map.num; ++i) {
        const auto& value = map.values[i];
        const auto* key = map.keys[i];
        if (!key || value.format != MPV_FORMAT_INT64) continue;
        if (!std::strcmp(key, "dw")) w = value.u.int64;
        if (!std::strcmp(key, "dh")) h = value.u.int64;
        if (!std::strcmp(key, "rotate")) angle = value.u.int64;
      }
    }
    mpv_free_node_contents(&result);
  }
  if (angle % 180 != 0) std::swap(w, h);
  w = config.width.value_or(w);
  h = config.height.value_or(h);
  if (w < 1 || h < 1 || w > 65536 || h > 65536) return {0, 0};
  const double scale = (std::min)({1.0, (software ? 1920.0 : 8192.0) / static_cast<double>(w),
                                        (software ? 1080.0 : 8192.0) / static_cast<double>(h)});
  return {(std::max)(1, static_cast<int>(std::round(static_cast<double>(w) * scale))),
          (std::max)(1, static_cast<int>(std::round(static_cast<double>(h) * scale)))};
}
}  // namespace

// All mpv/ANGLE operations run on the manager's one worker. Neither Flutter
// texture callback dereferences AstraVideo or looks up a changing texture ID.
class AstraVideo : public std::enable_shared_from_this<AstraVideo> {
 public:
  AstraVideo(int64_t handle, flutter::TextureRegistrar* registrar, ThreadPool* queue,
             VideoOutputConfiguration config, VideoOutputManager::Changed notify)
      : player_(reinterpret_cast<mpv_handle*>(handle)), registrar_(registrar),
        queue_(queue), config_(config), notify_(std::move(notify)) {}

  void Start() {
    if (config_.enable_hardware_acceleration) {
      try {
        surface_ = std::make_unique<Surface>(1, 1);
        surface_->MakeCurrent(true);
        mpv_opengl_init_params gl{
            [](void*, const char* name) -> void* {
              return reinterpret_cast<void*>(eglGetProcAddress(name));
            }, nullptr};
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_API_TYPE, const_cast<char*>(MPV_RENDER_API_TYPE_OPENGL)},
            {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl},
            {MPV_RENDER_PARAM_INVALID, nullptr}};
        const int status = mpv_render_context_create(&context_, player_, params);
        surface_->MakeCurrent(false);
        if (status < 0) {
          context_ = nullptr;
          surface_.reset();
        }
      } catch (...) {
        StopRender();
      }
    }
    if (!context_ && !Software()) {
      notify_(-1, 0, 0);
      return;
    }
    try {
      if (!Allocate(1, 1)) {
        StopRender();
        notify_(-1, 0, 0);
        return;
      }
    } catch (...) {
      StopRender();
      notify_(-1, 0, 0);
      return;
    }
    Listen();
  }

  void Resize(std::optional<int64_t> w, std::optional<int64_t> h) {
    config_.width = w;
    config_.height = h;
    Schedule(this);
  }

  void Shutdown() {
    stopped_ = true;
    StopRender();
    Retire(std::move(output_));
  }

 private:
  bool Software() {
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_API_TYPE, const_cast<char*>(MPV_RENDER_API_TYPE_SW)},
        {MPV_RENDER_PARAM_INVALID, nullptr}};
    if (mpv_render_context_create(&context_, player_, params) >= 0) return true;
    context_ = nullptr;
    return false;
  }

  void Listen() {
    mpv_render_context_set_update_callback(context_, &AstraVideo::Schedule, this);
  }

  void StopRender() {
    if (context_) {
      mpv_render_context_set_update_callback(context_, nullptr, nullptr);
      if (surface_) surface_->MakeCurrent(true);
      mpv_render_context_free(context_);
      context_ = nullptr;
      if (surface_) surface_->MakeCurrent(false);
    }
    surface_.reset();
  }

  static void Schedule(void* opaque) noexcept {
    auto* video = static_cast<AstraVideo*>(opaque);
    if (video->stopped_ || video->queued_.exchange(true)) return;
    try {
      video->queue_->Post([weak = video->weak_from_this()] {
        const auto owner = weak.lock();
        if (!owner || owner->stopped_) return;
        owner->queued_ = false;
        owner->Paint();
      });
    } catch (...) {
      video->queued_ = false;
    }
  }

  void Retire(std::shared_ptr<Registration> old) {
    if (!old || old->id < 0) return;
    const int64_t id = old->id;
    registrar_->UnregisterTexture(id, [keep = std::move(old)]() mutable { keep.reset(); });
  }

  bool Allocate(int w, int h) {
    auto next = std::make_shared<Registration>();
    auto frame = next->frame = std::make_shared<Frame>();
    frame->width = w;
    frame->height = h;
    if (surface_) {
      surface_->SetSize(w, h);
      frame->resource = surface_->ExportedTexture();
      if (!frame->resource || !surface_->handle()) return false;
      auto& gpu = frame->gpu;
      gpu.struct_size = sizeof(Gpu);
      gpu.width = gpu.visible_width = w;
      gpu.height = gpu.visible_height = h;
      gpu.format = kFlutterDesktopPixelFormatBGRA8888;
      gpu.handle = surface_->handle();
      next->texture = std::make_unique<Variant>(flutter::GpuSurfaceTexture(
          kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle,
          [frame](size_t, size_t) { return Frame::surface(frame); }));
    } else {
      for (auto& buffer : frame->pool) {
        buffer.bytes.resize(static_cast<size_t>(w) * h * 4);
      }
      next->texture = std::make_unique<Variant>(flutter::PixelBufferTexture(
          [frame](size_t, size_t) { return Frame::pixels(frame); }));
    }
    // Even an immediate raster callback now sees a complete descriptor.
    next->id = registrar_->RegisterTexture(next->texture.get());
    if (next->id < 0) return false;
    auto old = std::exchange(output_, std::move(next));
    notify_(output_->id, w, h);
    Retire(std::move(old));
    return true;
  }

  void Paint() {
    if (!context_) return;
    try {
      const auto [w, h] = dimensions(player_, config_, !surface_);
      if (w < 1 || h < 1) return;
      if (!output_ || output_->frame->width != w || output_->frame->height != h ||
          (surface_ && output_->frame->gpu.handle != surface_->handle()) ||
          (output_->frame->resource.Get() != nullptr) != (surface_ != nullptr)) {
        if (!Allocate(w, h)) return;
      }
      if (surface_) {
        surface_->Draw([&]() {
          mpv_opengl_fbo fbo{0, w, h, 0};
          mpv_render_param params[] = {
              {MPV_RENDER_PARAM_OPENGL_FBO, &fbo},
              {MPV_RENDER_PARAM_INVALID, nullptr}};
          mpv_render_context_render(context_, params);
        });
        surface_->Read();
      } else {
        auto& frame = *output_->frame;
        const int index = frame.writable();
        if (index < 0) return;
        int size[] = {w, h};
        size_t pitch = static_cast<size_t>(w) * 4;
        char format[] = "rgb0";
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_SW_SIZE, size},
            {MPV_RENDER_PARAM_SW_STRIDE, &pitch},
            {MPV_RENDER_PARAM_SW_FORMAT, format},
            {MPV_RENDER_PARAM_SW_POINTER, frame.pool[index].bytes.data()},
            {MPV_RENDER_PARAM_INVALID, nullptr}};
        if (mpv_render_context_render(context_, params) < 0) return;
        frame.latest.store(index);
      }
      registrar_->MarkTextureFrameAvailable(output_->id);
    } catch (...) {
      // The old frame retains its D3D resource through a failed resize.
      // Do not draw into a partially constructed ANGLE surface.
      if (surface_) {
        StopRender();
        if (Software()) Listen();
      }
    }
  }

  mpv_handle* player_;
  flutter::TextureRegistrar* registrar_;
  ThreadPool* queue_;
  VideoOutputConfiguration config_;
  VideoOutputManager::Changed notify_;
  std::atomic<bool> stopped_{false};
  std::atomic<bool> queued_{false};
  mpv_render_context* context_ = nullptr;
  std::unique_ptr<Surface> surface_;
  std::shared_ptr<Registration> output_;
};

VideoOutputManager::VideoOutputManager(flutter::PluginRegistrarWindows* registrar)
    : registrar_(registrar->texture_registrar()), worker_(std::make_unique<ThreadPool>(1)) {}

void VideoOutputManager::Create(int64_t handle, VideoOutputConfiguration config, Changed update) {
  worker_->Post([this, handle, config, update = std::move(update)] {
    if (videos_.count(handle)) return;
    auto notify = [this, handle, update](int64_t id, int64_t w, int64_t h) {
      {
        std::lock_guard<std::mutex> guard(current_mutex_);
        ids_[handle] = id;
      }
      update(id, w, h);
    };
    auto video = std::make_shared<AstraVideo>(handle, registrar_, worker_.get(), config, notify);
    videos_.emplace(handle, video);
    video->Start();
  });
}

void VideoOutputManager::SetSize(int64_t handle, std::optional<int64_t> width,
                                 std::optional<int64_t> height) {
  worker_->Post([this, handle, width, height] {
    auto it = videos_.find(handle);
    if (it != videos_.end()) it->second->Resize(width, height);
  });
}

void VideoOutputManager::Dispose(int64_t handle) {
  // Free the mpv render context before returning the channel response. Never
  // wait on a Flutter texture callback from the main thread.
  worker_->Post([this, handle] {
    auto it = videos_.find(handle);
    if (it == videos_.end()) return;
    it->second->Shutdown();
    videos_.erase(it);
    std::lock_guard<std::mutex> guard(current_mutex_);
    ids_.erase(handle);
  }).wait();
}

bool VideoOutputManager::Current(int64_t handle, int64_t id) {
  std::lock_guard<std::mutex> guard(current_mutex_);
  const auto it = ids_.find(handle);
  return it != ids_.end() && it->second == id;
}

VideoOutputManager::~VideoOutputManager() {
  worker_->Post([this] {
    for (auto& item : videos_) item.second->Shutdown();
    videos_.clear();
  }).wait();
  worker_.reset();
}
