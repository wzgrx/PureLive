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
#include <d3d11.h>
#include <dxgi.h>
#include <wrl/client.h>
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
// The pinned ANGLE helper has one process-wide display reference count.
// Distinct window engines have different workers; serialize lifetime only.
std::mutex display_lifetime;

// A shared DXGI handle is local to the creating adapter. The monitor that
// contains the HWND need not belong to Flutter's rendering adapter.
std::optional<LUID> FlutterAdapter(flutter::PluginRegistrarWindows* owner) {
  auto* view = owner->GetView();
  if (!view) return std::nullopt;
  Microsoft::WRL::ComPtr<IDXGIAdapter> adapter;
  adapter.Attach(view->GetGraphicsAdapter());
  DXGI_ADAPTER_DESC desc{};
  if (!adapter || FAILED(adapter->GetDesc(&desc))) return std::nullopt;
  return desc.AdapterLuid;
}

bool MatchesAdapter(ID3D11Device* device, LUID expected) {
  if (!device || FAILED(device->GetDeviceRemovedReason())) return false;
  Microsoft::WRL::ComPtr<IDXGIDevice> dxgi;
  Microsoft::WRL::ComPtr<IDXGIAdapter> adapter;
  DXGI_ADAPTER_DESC desc{};
  return SUCCEEDED(device->QueryInterface(IID_PPV_ARGS(dxgi.GetAddressOf()))) &&
         dxgi && SUCCEEDED(dxgi->GetAdapter(adapter.GetAddressOf())) && adapter &&
         SUCCEEDED(adapter->GetDesc(&desc)) &&
         desc.AdapterLuid.HighPart == expected.HighPart &&
         desc.AdapterLuid.LowPart == expected.LowPart;
}

struct Frame {
  Gpu gpu{};
  Microsoft::WRL::ComPtr<ID3D11Texture2D> resource;
  Microsoft::WRL::ComPtr<ID3D11Device> device;
  bool raster_device_check = false;
  std::atomic<bool> removed{false};
  std::function<void()> wake;
  struct Buffer {
    // Flutter's pixel buffer is tightly packed RGBA8. Keeping one word per
    // pixel also guarantees libmpv's required four-byte pixel alignment.
    std::vector<uint32_t> pixels;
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
      lease->view.buffer = reinterpret_cast<const uint8_t*>(buffer.pixels.data());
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
    // A paused video may get no further mpv updates. Never export a dead
    // handle to Flutter; wake the serial worker once to replace this frame.
    if (frame->removed) return nullptr;
    if (frame->raster_device_check && FAILED(frame->device->GetDeviceRemovedReason())) {
      if (!frame->removed.exchange(true) && frame->wake) frame->wake();
      return nullptr;
    }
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
  if (w < 2 || h < 2) return {0, 0};
  if (angle % 180 != 0) std::swap(w, h);
  // A source parameter event may follow a wall layout update. Keep the
  // wall budget separate from media_kit's desired full-size dimensions.
  if (!config.viewport) {
    w = config.width.value_or(w);
    h = config.height.value_or(h);
  }
  if (w < 2 || h < 2 || w > 65536 || h > 65536) return {0, 0};
  double scale = (std::min)({1.0, (software ? 1920.0 : 8192.0) / static_cast<double>(w),
                                  (software ? 1080.0 : 8192.0) / static_cast<double>(h)});
  if (config.viewport) {
    const auto& view = *config.viewport;
    const double horizontal = static_cast<double>(view.width) / static_cast<double>(w);
    const double vertical = static_cast<double>(view.height) / static_cast<double>(h);
    double requested = (std::min)(horizontal, vertical);
    if (view.fit == ViewFit::Cover) requested = (std::max)(horizontal, vertical);
    if (view.fit == ViewFit::Width) requested = horizontal;
    if (view.fit == ViewFit::Height) requested = vertical;
    scale = (std::min)(scale, requested);
  }
  return {(std::max)(1, static_cast<int>(std::round(static_cast<double>(w) * scale))),
          (std::max)(1, static_cast<int>(std::round(static_cast<double>(h) * scale)))};
}
}  // namespace

// All mpv/ANGLE operations run on the manager's one worker. Texture callbacks
// lease one immutable registration and can signal the worker via a weak owner.
class AstraVideo : public std::enable_shared_from_this<AstraVideo> {
 public:
  AstraVideo(int64_t handle, flutter::TextureRegistrar* registrar, ThreadPool* queue,
             VideoOutputConfiguration config, VideoOutputManager::Changed notify)
      : player_(reinterpret_cast<mpv_handle*>(handle)), registrar_(registrar),
        queue_(queue), config_(config), notify_(std::move(notify)) {}

  void Start(std::optional<LUID> adapter) {
    if (adapter) {
      adapter_ = *adapter;
      try {
        {
          std::lock_guard<std::mutex> guard(display_lifetime);
          surface_ = std::make_unique<Surface>(1, 1);
        }
        if (Bootstrap()) return;
      } catch (...) {
        // An initial texture or device can fail before the first mpv update.
      }
      StopRender();
    }
    try {
      if (Software() && Bootstrap()) return;
    } catch (...) {
      // Both renderers failed. Unblock the Dart controller without a frame.
    }
    StopRender();
    notify_(-1, 0, 0);
  }

  bool Bootstrap() {
    // media_kit needs a texture ID to start mpv, but a positive rectangle
    // completes its first-frame future. Defer that rectangle until Paint.
    // Validate the export against this engine before creating an mpv GL
    // context. A mismatched device should go straight to software output.
    auto first = Prepare(1, 1);
    if (!first || (surface_ && !StartGraphics())) return false;
    if (!Publish(std::move(first), false)) return false;
    Listen();
    return true;
  }

  void Resize(std::optional<int64_t> w, std::optional<int64_t> h) {
    config_.width = w;
    config_.height = h;
    Schedule(this);
  }

  void Viewport(std::optional<VideoViewport> viewport) {
    config_.viewport = viewport;
    Schedule(this);
  }

  void Shutdown() {
    {
      // Synchronize with the last outstanding registrar completion. A
      // completion after shutdown must not post to a destroyed work queue.
      std::lock_guard<std::mutex> guard(retirement_);
      stopped_ = true;
      deferred_ = false;
    }
    StopRender();
    Retire(std::move(output_));
  }

 private:
  bool StartGraphics() {
    surface_->MakeCurrent(true);
    const auto current = eglGetCurrentContext();
    if (current != EGL_NO_CONTEXT) {
      mpv_opengl_init_params gl{
          [](void*, const char* name) -> void* {
            return reinterpret_cast<void*>(eglGetProcAddress(name));
          }, nullptr};
      mpv_render_param params[] = {
          {MPV_RENDER_PARAM_API_TYPE, const_cast<char*>(MPV_RENDER_API_TYPE_OPENGL)},
          {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl},
          {MPV_RENDER_PARAM_INVALID, nullptr}};
      if (mpv_render_context_create(&context_, player_, params) < 0) context_ = nullptr;
    }
    surface_->MakeCurrent(false);
    return context_ != nullptr;
  }

  bool Software() {
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_API_TYPE, const_cast<char*>(MPV_RENDER_API_TYPE_SW)},
        {MPV_RENDER_PARAM_INVALID, nullptr}};
    if (mpv_render_context_create(&context_, player_, params) >= 0 && context_) return true;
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
    if (surface_) {
      std::lock_guard<std::mutex> guard(display_lifetime);
      surface_.reset();
    }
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
    {
      std::lock_guard<std::mutex> guard(retirement_);
      ++pending_release_;
    }
    registrar_->UnregisterTexture(id, [weak = weak_from_this(), keep = std::move(old)]() mutable {
      keep.reset();
      const auto owner = weak.lock();
      if (!owner) return;
      std::lock_guard<std::mutex> guard(owner->retirement_);
      --owner->pending_release_;
      if (owner->deferred_ && !owner->stopped_) {
        owner->deferred_ = false;
        Schedule(owner.get());
      }
    });
  }

  std::shared_ptr<Registration> Prepare(int w, int h) {
    auto next = std::make_shared<Registration>();
    auto frame = next->frame = std::make_shared<Frame>();
    frame->width = w;
    frame->height = h;
    if (surface_) {
      if (!surface_->DeviceAvailable()) return nullptr;
      surface_->SetSize(w, h);
      frame->resource = surface_->ExportedTexture();
      if (!frame->resource || !surface_->handle()) return nullptr;
      frame->resource->GetDevice(frame->device.GetAddressOf());
      if (!MatchesAdapter(frame->device.Get(), adapter_)) return nullptr;
      frame->raster_device_check =
          (frame->device->GetCreationFlags() & D3D11_CREATE_DEVICE_SINGLETHREADED) == 0;
      frame->wake = [weak = weak_from_this()] {
        if (const auto owner = weak.lock()) {
          std::lock_guard<std::mutex> guard(owner->retirement_);
          if (!owner->stopped_) Schedule(owner.get());
        }
      };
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
        buffer.pixels.resize(static_cast<size_t>(w) * h);
      }
      next->texture = std::make_unique<Variant>(flutter::PixelBufferTexture(
          [frame](size_t, size_t) { return Frame::pixels(frame); }));
    }
    return next;
  }

  bool Publish(std::shared_ptr<Registration> next, bool painted) {
    if (!next) return false;
    // Registration may synchronously invoke the raster callback.
    next->id = registrar_->RegisterTexture(next->texture.get());
    if (next->id < 0) return false;
    if (next->frame->removed || (painted && !registrar_->MarkTextureFrameAvailable(next->id))) {
      Retire(std::move(next));
      return false;
    }
    auto previous = std::exchange(output_, std::move(next));
    const auto& frame = output_->frame;
    notify_(output_->id, painted ? frame->width : 0, painted ? frame->height : 0);
    Retire(std::move(previous));
    return true;
  }

  enum class DrawResult { Ready, Busy, Failed };

  DrawResult Render(Frame& target) {
    const int w = target.width, h = target.height;
    if (surface_) {
      if (target.removed || !surface_->DeviceAvailable()) return DrawResult::Failed;
      bool drew = false;
      surface_->Draw([&]() {
        if (eglGetCurrentContext() == EGL_NO_CONTEXT) return;
        mpv_opengl_fbo fbo{0, w, h, 0};
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_OPENGL_FBO, &fbo},
            {MPV_RENDER_PARAM_INVALID, nullptr}};
        drew = mpv_render_context_render(context_, params) >= 0;
      });
      if (!drew || !surface_->DeviceAvailable()) return DrawResult::Failed;
      surface_->Read();
      return surface_->DeviceAvailable() ? DrawResult::Ready : DrawResult::Failed;
    }
    const int index = target.writable();
    if (index < 0) return DrawResult::Busy;
    int size[] = {w, h};
    auto& pixels = target.pool[index].pixels;
    // MPV_RENDER_PARAM_SW_STRIDE is the distance between adjacent rows.
    // The backing allocation spans h such rows, including the last one.
    size_t pitch = static_cast<size_t>(w) * sizeof(uint32_t);
    if (pixels.size() != static_cast<size_t>(w) * h) return DrawResult::Failed;
    char format[] = "rgb0";
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_SW_SIZE, size},
        {MPV_RENDER_PARAM_SW_STRIDE, &pitch},
        {MPV_RENDER_PARAM_SW_FORMAT, format},
        {MPV_RENDER_PARAM_SW_POINTER, pixels.data()},
        {MPV_RENDER_PARAM_INVALID, nullptr}};
    if (mpv_render_context_render(context_, params) < 0) return DrawResult::Failed;
    // mpv rgb0 leaves the fourth component unspecified. Windows is little
    // endian and Flutter uploads RGBA, so make this video fully opaque
    // before the raster thread can claim this buffer.
    for (auto& pixel : pixels) pixel |= 0xff000000u;
    target.latest.store(index);
    return DrawResult::Ready;
  }

  void Fallback() {
    if (stopped_) return;
    const bool try_software = surface_ != nullptr;
    // Keep the previous registration and all its leases until a software
    // frame replaces it. Retry even if the movie paused during the resize.
    StopRender();
    if (try_software && Software()) {
      Listen();
      Schedule(this);
    } else {
      notify_(-1, 0, 0);
    }
  }

  void Paint() {
    if (!context_ || stopped_) return;
    try {
      if (surface_ && (!surface_->DeviceAvailable() ||
                       (output_ && output_->frame->removed))) {
        Fallback();
        return;
      }
      const auto [w, h] = dimensions(player_, config_, !surface_);
      if (w < 2 || h < 2) return;
      const bool replacing = !output_ || output_->frame->width != w ||
          output_->frame->height != h ||
          (surface_ && output_->frame->gpu.handle != surface_->handle()) ||
          (output_->frame->resource.Get() != nullptr) != (surface_ != nullptr);
      if (replacing) {
        // A slow raster thread must not accumulate a new backing texture
        // on every resize. Retain the last good image and retry only the
        // newest requested size when a registration has been released.
        std::lock_guard<std::mutex> guard(retirement_);
        if (pending_release_ >= 2) {
          deferred_ = true;
          return;
        }
        deferred_ = false;
      }
      auto next = replacing ? Prepare(w, h) : output_;
      const auto result = next ? Render(*next->frame) : DrawResult::Failed;
      // All free buffers on loan is temporary. A failed renderer needs
      // either a new context or a terminal signal to the session owner.
      if (result == DrawResult::Busy) return;
      if (result == DrawResult::Failed) {
        Fallback();
        return;
      }
      if (replacing) {
        if (!Publish(std::move(next), true)) Fallback();
      } else if (!registrar_->MarkTextureFrameAvailable(output_->id)) {
        Fallback();
      }
    } catch (...) {
      Fallback();
    }
  }

  mpv_handle* player_;
  flutter::TextureRegistrar* registrar_;
  ThreadPool* queue_;
  VideoOutputConfiguration config_;
  VideoOutputManager::Changed notify_;
  std::mutex retirement_;
  unsigned pending_release_ = 0;
  bool deferred_ = false;
  std::atomic<bool> stopped_{false};
  std::atomic<bool> queued_{false};
  mpv_render_context* context_ = nullptr;
  LUID adapter_{};
  std::unique_ptr<Surface> surface_;
  std::shared_ptr<Registration> output_;
};

VideoOutputManager::VideoOutputManager(flutter::PluginRegistrarWindows* registrar)
    : owner_(registrar), worker_(std::make_unique<ThreadPool>(1)) {}

void VideoOutputManager::Create(int64_t handle, VideoOutputConfiguration config, Changed update) {
  // Read the Flutter view on its platform thread, separately for each
  // engine. Software Flutter views have no graphics adapter to share with.
  auto* textures = owner_->texture_registrar();
  const auto adapter = config.enable_hardware_acceleration ? FlutterAdapter(owner_) : std::nullopt;
  worker_->Post([this, handle, config, textures, adapter, update = std::move(update)] {
    if (videos_.count(handle)) return;
    auto notify = [this, handle, update](int64_t id, int64_t w, int64_t h) {
      {
        std::lock_guard<std::mutex> guard(current_mutex_);
        ids_[handle] = id;
      }
      update(id, w, h);
    };
    auto video = std::make_shared<AstraVideo>(handle, textures, worker_.get(), config, notify);
    videos_.emplace(handle, video);
    video->Start(adapter);
  });
}

void VideoOutputManager::SetSize(int64_t handle, std::optional<int64_t> width,
                                 std::optional<int64_t> height) {
  worker_->Post([this, handle, width, height] {
    auto it = videos_.find(handle);
    if (it != videos_.end()) it->second->Resize(width, height);
  });
}

void VideoOutputManager::SetViewport(int64_t handle, std::optional<VideoViewport> viewport) {
  worker_->Post([this, handle, viewport] {
    const auto current = videos_.find(handle);
    if (current != videos_.end()) current->second->Viewport(viewport);
  });
}

void VideoOutputManager::Dispose(int64_t handle, std::function<void()> complete) {
  // Dispose shares the render queue with Create, SetSize and Paint. The
  // platform thread keeps pumping messages until the worker releases mpv.
  worker_->Post([this, handle, complete = std::move(complete)] {
    auto it = videos_.find(handle);
    if (it != videos_.end()) {
      it->second->Shutdown();
      videos_.erase(it);
    }
    {
      std::lock_guard<std::mutex> guard(current_mutex_);
      ids_.erase(handle);
    }
    complete();
  });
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
