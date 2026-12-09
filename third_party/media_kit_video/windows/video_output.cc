// This file is a part of media_kit
// (https://github.com/media-kit/media-kit).
//
// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the
// LICENSE file.

#include "video_output.h"
#include "../common/video_dimensions.h"
#include "sw_dimensions.h"

#include <algorithm>
#include <new>
#include <string>

// Limit the frame size to 1080p in software rendering.
// This is for performance reasons & to avoid allocating too much memory.
#define SW_RENDERING_MAX_WIDTH 1920
#define SW_RENDERING_MAX_HEIGHT 1080
#define SW_RENDERING_PIXEL_BUFFER_SIZE \
  (SW_RENDERING_MAX_WIDTH) * (SW_RENDERING_MAX_HEIGHT) * (4)

VideoOutput::VideoOutput(int64_t handle,
                         VideoOutputConfiguration configuration,
                         flutter::PluginRegistrarWindows* registrar,
                         ThreadPool* thread_pool_ref)
    : handle_(reinterpret_cast<mpv_handle*>(handle)),
      width_(configuration.width),
      height_(configuration.height),
      configuration_(configuration),
      registrar_(registrar),
      thread_pool_ref_(thread_pool_ref) {
  // The constructor must be invoked through the thread pool.
  auto future = thread_pool_ref_->Post([&]() {
    mpv_set_option_string(handle_, "video-sync", "audio");
    mpv_set_option_string(handle_, "video-timing-offset", "0");
    
    // Initialize video playback with hardware acceleration using native D3D11.
    auto is_hardware_acceleration_enabled = false;
    
    if (configuration.enable_hardware_acceleration) {
      Microsoft::WRL::ComPtr<IDXGIAdapter> flutter_adapter;
      if (auto* view = registrar_->GetView()) {
        // The Flutter view returns an owned reference.
        flutter_adapter.Attach(view->GetGraphicsAdapter());
      }
      std::string failure_stage;
      const HRESULT create_hr = D3D11Renderer::Create(
          static_cast<int32_t>(width_.value_or(1)),
          static_cast<int32_t>(height_.value_or(1)),
          flutter_adapter.Get(), &d3d11_renderer_, &failure_stage,
          &last_d3d11_diagnostics_);
      if (SUCCEEDED(create_hr) && d3d11_renderer_ != nullptr) {
        // Initialize mpv with the D3D11 device. The render target is supplied
        // per frame through MPV_RENDER_PARAM_D3D11_FBO in Render().
        mpv_d3d11_init_params init_params = {d3d11_renderer_->device()};

        // MPV_RENDER_PARAM_RENDERER is left unset on purpose: libmpv then
        // renders with gpu-next (libplacebo's D3D11 backend on this device)
        // and falls back to the gpu renderer when gpu-next cannot initialize.
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_API_TYPE, MPV_RENDER_API_TYPE_D3D11},
            {MPV_RENDER_PARAM_D3D11_INIT_PARAMS, &init_params},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };

        // Create render context.
        const int mpv_rc =
            mpv_render_context_create(&render_context_, handle_, params);
        if (mpv_rc == 0 && render_context_ != nullptr) {
          mpv_render_context_set_update_callback(
              render_context_,
              [](void* context) {
                auto that = reinterpret_cast<VideoOutput*>(context);
                that->NotifyRender();
              },
              reinterpret_cast<void*>(this));

          // Now create the Flutter texture after successful render context creation
          Resize(width_.value_or(1), height_.value_or(1));

          if (d3d11_renderer_ != nullptr && !d3d11_renderer_->HasFailed() &&
              texture_id_ != 0) {
            is_hardware_acceleration_enabled = true;
            std::cout
                << "media_kit: VideoOutput: Using native D3D11 H/W rendering."
                << std::endl;
          }
        } else {
          std::cout << "media_kit: VideoOutput: Failed to create mpv D3D11 "
                       "render context (rc="
                    << mpv_rc << ", "
                    << last_d3d11_diagnostics_.FormatSummary()
                    << "), falling back to S/W." << std::endl;
          d3d11_renderer_.reset(nullptr);
        }
      } else {
        std::cout << "media_kit: VideoOutput: Failed to initialize D3D11 "
                     "(stage="
                  << (failure_stage.empty() ? "unknown" : failure_stage)
                  << ", hr=0x" << std::hex << static_cast<uint32_t>(create_hr)
                  << std::dec << ", "
                  << last_d3d11_diagnostics_.FormatSummary()
                  << "), falling back to S/W." << std::endl;
        d3d11_renderer_.reset(nullptr);
      }
    }

    if (!is_hardware_acceleration_enabled && pixel_buffer_ == nullptr) {
      sw_fallback_attempted_ = true;
      InitializeSoftwareRenderer();
    }
  });
  future.wait();
}

VideoOutput::~VideoOutput() {
  // Stop future notifications and drain work already queued for this object
  // before its texture or render context can be released.
  std::future<void> callbacks_stopped;
  {
    std::lock_guard<std::mutex> lock(callback_mutex_);
    destroyed_ = true;
    // Read render_context_ on the single render worker after any in-flight
    // FallbackToSoftware() finishes swapping contexts.
    callbacks_stopped = thread_pool_ref_->Post([this]() {
      if (render_context_) {
        mpv_render_context_set_update_callback(render_context_, nullptr,
                                               nullptr);
      }
    });
  }
  callbacks_stopped.get();

  if (texture_id_) {
    auto promise = std::promise<void>();
    auto texture_released = promise.get_future();
    registrar_->texture_registrar()->UnregisterTexture(
        texture_id_, [&, texture_id = texture_id_]() {
          auto future = thread_pool_ref_->Post([&, id = texture_id]() {
            std::cout << "media_kit: VideoOutput: Free Texture: " << id
                      << std::endl;
            std::cout << "VideoOutput::~VideoOutput: "
                      << reinterpret_cast<int64_t>(handle_) << std::endl;
            std::lock_guard<std::mutex> lock(textures_mutex_);
            texture_variants_.clear();
            // H/W
            textures_.clear();
            // S/W
            pixel_buffer_textures_.clear();
            promise.set_value();
          });
        });
    texture_released.get();
  }

  texture_id_ = 0;

  // libmpv requires this to finish before mpv_terminate_destroy(ctx). Keep
  // the D3D11 device alive until the render context has released it, and read
  // render_context_ on the worker thread to avoid racing FallbackToSoftware().
  thread_pool_ref_->Post([this]() {
    if (render_context_) {
      mpv_render_context_free(render_context_);
      render_context_ = nullptr;
    }
    d3d11_renderer_.reset(nullptr);
  }).get();
}

void VideoOutput::RetireCurrentTexture() {
  if (!texture_id_) return;
  const int64_t retiring_id = texture_id_;
  auto completed = std::make_shared<std::promise<void>>();
  auto retired = completed->get_future();
  registrar_->texture_registrar()->UnregisterTexture(
      retiring_id, [this, retiring_id, completed]() {
        {
          std::lock_guard<std::mutex> lock(textures_mutex_);
          texture_variants_.erase(retiring_id);
          textures_.erase(retiring_id);
          pixel_buffer_textures_.erase(retiring_id);
        }
        // Always complete, including when destruction has begun. The
        // destructor drains this render worker before releasing the owner.
        completed->set_value();
      });
  retired.get();
  texture_id_ = 0;
}

bool VideoOutput::InitializeSoftwareRenderer() {
  if (destroyed_) return false;
  std::cout << "media_kit: VideoOutput: Using S/W rendering." << std::endl;
  // Use nothrow allocation so OOM never calls abort() under _HAS_EXCEPTIONS=0.
  pixel_buffer_.reset(new (std::nothrow) uint8_t[SW_RENDERING_PIXEL_BUFFER_SIZE]);
  if (pixel_buffer_ == nullptr) {
    std::cout << "media_kit: VideoOutput: Failed to allocate S/W pixel buffer."
              << std::endl;
    return false;
  }
  if (width_.has_value()) {
    width_ = std::clamp<int64_t>(width_.value(), 1, SW_RENDERING_MAX_WIDTH);
  }
  if (height_.has_value()) {
    height_ = std::clamp<int64_t>(height_.value(), 1, SW_RENDERING_MAX_HEIGHT);
  }
  mpv_render_param params[] = {
      {MPV_RENDER_PARAM_API_TYPE, MPV_RENDER_API_TYPE_SW},
      {MPV_RENDER_PARAM_INVALID, nullptr},
  };
  const int mpv_rc =
      mpv_render_context_create(&render_context_, handle_, params);
  if (mpv_rc != 0 || render_context_ == nullptr) {
    std::cout << "media_kit: VideoOutput: Failed to create S/W mpv render "
                 "context (rc="
              << mpv_rc << ")." << std::endl;
    pixel_buffer_.reset();
    render_context_ = nullptr;
    return false;
  }
  const int64_t target_w = std::clamp<int64_t>(
      std::max<int64_t>(1, GetVideoWidth()), 1, SW_RENDERING_MAX_WIDTH);
  const int64_t target_h = std::clamp<int64_t>(
      std::max<int64_t>(1, GetVideoHeight()), 1, SW_RENDERING_MAX_HEIGHT);
  Resize(target_w, target_h);
  if (destroyed_ || texture_id_ == 0) {
    if (!destroyed_ && render_context_ != nullptr) {
      mpv_render_context_free(render_context_);
      render_context_ = nullptr;
      pixel_buffer_.reset();
    }
    return false;
  }
  mpv_render_context_set_update_callback(
      render_context_,
      [](void* context) {
        auto that = reinterpret_cast<VideoOutput*>(context);
        that->NotifyRender();
      },
      reinterpret_cast<void*>(this));
  return true;
}

bool VideoOutput::FallbackToSoftware(const char* reason, HRESULT hr) {
  if (destroyed_ || pixel_buffer_ != nullptr || sw_fallback_attempted_) {
    return false;
  }
  sw_fallback_attempted_ = true;
  HRESULT device_reason = S_OK;
  if (d3d11_renderer_ != nullptr) {
    last_d3d11_diagnostics_ = d3d11_renderer_->diagnostics();
    if (d3d11_renderer_->device() != nullptr) {
      device_reason = d3d11_renderer_->device()->GetDeviceRemovedReason();
    }
  }
  std::cout << "media_kit: VideoOutput: Falling back from D3D11 to S/W pixel "
               "buffer (reason="
            << (reason ? reason : "unknown") << ", hr=0x" << std::hex
            << static_cast<uint32_t>(hr) << ", device=0x"
            << static_cast<uint32_t>(device_reason) << std::dec << ", "
            << last_d3d11_diagnostics_.FormatSummary() << ")" << std::endl;

  if (render_context_ != nullptr) {
    mpv_render_context_set_update_callback(render_context_, nullptr, nullptr);
  }
  // Retire the GPU texture completely before tearing down the render context
  // and D3D11 device so Flutter's raster thread never touches freed state.
  RetireCurrentTexture();
  if (render_context_ != nullptr) {
    mpv_render_context_free(render_context_);
    render_context_ = nullptr;
  }
  d3d11_renderer_.reset();
  consecutive_hw_render_errors_ = 0;
  next_resize_attempt_ = {};
  if (destroyed_) {
    return false;
  }
  return InitializeSoftwareRenderer();
}

void VideoOutput::NotifyRender() {
  std::lock_guard<std::mutex> lock(callback_mutex_);
  if (destroyed_) {
    return;
  }
  thread_pool_ref_->Post(std::bind(&VideoOutput::CheckAndResize, this));
  thread_pool_ref_->Post(std::bind(&VideoOutput::Render, this));
}

void VideoOutput::Render() {
  if (destroyed_ || !render_context_) return;
  if (texture_id_) {
    bool completed_frame_available = false;
    // H/W
    if (d3d11_renderer_ != nullptr) {
      if (d3d11_renderer_->HasFailed() ||
          d3d11_renderer_->render_target() == nullptr) {
        if (!FallbackToSoftware("mailbox_failed",
                                d3d11_renderer_->FailureReason())) {
          return;
        }
      } else {
        // mpv renders into the mailbox slot owned by the producer and flushes
        // its work to the immediate context before returning.
        mpv_d3d11_fbo fbo = {d3d11_renderer_->render_target()};
        mpv_render_param params[]{
            {MPV_RENDER_PARAM_D3D11_FBO, &fbo},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };
        const int render_rc =
            mpv_render_context_render(render_context_, params);
        // Publish the slot only if mpv actually rendered into it.
        if (render_rc >= 0) {
          consecutive_hw_render_errors_ = 0;
          mpv_render_context_report_swap(render_context_);
          completed_frame_available = d3d11_renderer_->ProducerCommit();
        } else {
          ++consecutive_hw_render_errors_;
          HRESULT dev_hr = S_OK;
          const bool healthy = d3d11_renderer_->CheckDeviceHealth(&dev_hr);
          if (!healthy || consecutive_hw_render_errors_ >= 3) {
            if (!FallbackToSoftware("mpv_d3d11_render_failed",
                                    FAILED(dev_hr) ? dev_hr : E_FAIL)) {
              return;
            }
          } else {
            return;
          }
        }
        // A known bad device must transition to S/W rather than stranding
        // playback on a permanent black screen.
        if (d3d11_renderer_ != nullptr && d3d11_renderer_->HasFailed()) {
          if (!FallbackToSoftware("producer_commit_failed",
                                  d3d11_renderer_->FailureReason())) {
            return;
          }
        }
      }
    }
    // S/W
    if (pixel_buffer_ != nullptr && texture_id_ != 0 &&
        render_context_ != nullptr) {
      const int32_t sw_w = static_cast<int32_t>(std::clamp<int64_t>(
          sw_width_.load(std::memory_order_acquire), 1,
          SW_RENDERING_MAX_WIDTH));
      const int32_t sw_h = static_cast<int32_t>(std::clamp<int64_t>(
          sw_height_.load(std::memory_order_acquire), 1,
          SW_RENDERING_MAX_HEIGHT));
      int32_t size[]{sw_w, sw_h};
      auto pitch = 4 * size[0];
      mpv_render_param params[]{
          {MPV_RENDER_PARAM_SW_SIZE, size},
          {MPV_RENDER_PARAM_SW_FORMAT, const_cast<char*>("rgb0")},
          {MPV_RENDER_PARAM_SW_STRIDE, &pitch},
          {MPV_RENDER_PARAM_SW_POINTER, pixel_buffer_.get()},
          {MPV_RENDER_PARAM_INVALID, nullptr},
      };
      if (mpv_render_context_render(render_context_, params) >= 0) {
        completed_frame_available = true;
      }
    }
    if (!texture_id_) return;
    // Notify Flutter that a new frame is available.
    registrar_->texture_registrar()->MarkTextureFrameAvailable(texture_id_);
    if (completed_frame_available) {
      const auto now = std::chrono::steady_clock::now();
      if (last_frame_update_.time_since_epoch().count() == 0 ||
          now - last_frame_update_ >= std::chrono::milliseconds(500)) {
        last_frame_update_ = now;
        frame_update_callback_();
      }
    }
  }
}

void VideoOutput::SetTextureUpdateCallback(
    std::function<void(int64_t, int64_t, int64_t)> callback) {
  texture_update_callback_ = callback;
  texture_update_callback_(texture_id_, GetVideoWidth(), GetVideoHeight());
}

void VideoOutput::SetFrameUpdateCallback(std::function<void()> callback) {
  frame_update_callback_ = std::move(callback);
}

void VideoOutput::SetSize(std::optional<int64_t> width,
                          std::optional<int64_t> height) {
  thread_pool_ref_->Post([&, width, height]() {
    if (width.has_value()) {
      // H/W
      if (d3d11_renderer_ != nullptr) {
        width_ = width.value();
      }
      // S/W
      if (pixel_buffer_ != nullptr) {
        // Limit width if software rendering is being used.
        width_ = std::clamp(width.value(), static_cast<int64_t>(0),
                            static_cast<int64_t>(SW_RENDERING_MAX_WIDTH));
      }
    } else {
      width_ = std::nullopt;
    }
    if (height.has_value()) {
      // H/W
      if (d3d11_renderer_ != nullptr) {
        height_ = height.value();
      }
      // S/W
      if (pixel_buffer_ != nullptr) {
        // Limit width if software rendering is being used.
        height_ = std::clamp(height.value(), static_cast<int64_t>(0),
                             static_cast<int64_t>(SW_RENDERING_MAX_HEIGHT));
      }
    } else {
      height_ = std::nullopt;
    }
  });
}

void VideoOutput::CheckAndResize() {
  if (destroyed_) return;
  if (d3d11_renderer_ != nullptr && d3d11_renderer_->HasFailed()) {
    FallbackToSoftware("resize_check_mailbox_failed",
                       d3d11_renderer_->FailureReason());
    return;
  }
  // Check if a new texture with different dimensions is needed.
  auto required_width = GetVideoWidth(), required_height = GetVideoHeight();
  if (required_width < 1 || required_height < 1) {
    // Invalid.
    return;
  }
  int64_t current_width = -1, current_height = -1;
  if (d3d11_renderer_ != nullptr) {
    current_width = d3d11_renderer_->width();
    current_height = d3d11_renderer_->height();
  } else if (pixel_buffer_ != nullptr) {
    current_width = sw_width_.load(std::memory_order_acquire);
    current_height = sw_height_.load(std::memory_order_acquire);
  }
  // Never assert/abort when no active renderer is attached.
  if (current_width < 1 || current_height < 1) {
    return;
  }
  if (required_width == current_width && required_height == current_height) {
    // No creation of new texture required.
    return;
  }
  if (std::chrono::steady_clock::now() < next_resize_attempt_) return;
  Resize(required_width, required_height);
}

void VideoOutput::Resize(int64_t required_width, int64_t required_height) {
  if (destroyed_) return;
  // Reusing dimensions cannot revive a failed D3D device; fall back to S/W
  // pixel buffer instead of stranding the output on a dead mailbox.
  if (d3d11_renderer_ && d3d11_renderer_->HasFailed()) {
    FallbackToSoftware("resize_mailbox_failed",
                       d3d11_renderer_->FailureReason());
    return;
  }
  std::cout << required_width << " " << required_height << std::endl;
  // Flutter can still sample/import the old descriptor until asynchronous
  // unregister completes. Do not resize its shared mailbox while it is live.
  RetireCurrentTexture();
  if (destroyed_) return;
  // H/W
  if (d3d11_renderer_ != nullptr) {
    // Resize the D3D11 texture.
    const HRESULT resize_hr = d3d11_renderer_->SetSizeWithResult(
        static_cast<int32_t>(required_width),
        static_cast<int32_t>(required_height));
    if (d3d11_renderer_->HasFailed()) {
      FallbackToSoftware(
          "resize_device_lost",
          FAILED(resize_hr) ? resize_hr : d3d11_renderer_->FailureReason());
      return;
    }
    if (d3d11_renderer_->width() != required_width ||
        d3d11_renderer_->height() != required_height) {
      next_resize_attempt_ = std::chrono::steady_clock::now() + std::chrono::seconds(1);
    } else {
      next_resize_attempt_ = {};
    }
    
    const HANDLE seed_handle = d3d11_renderer_->ReadHandleSnapshot();
    if (!seed_handle) {
      FallbackToSoftware("null_shared_handle",
                         d3d11_renderer_->FailureReason());
      return;
    }
    auto texture = std::make_unique<FlutterDesktopGpuSurfaceDescriptor>();
    texture->struct_size = sizeof(FlutterDesktopGpuSurfaceDescriptor);
    // Seed with the latest-completed-slot handle so Flutter has a valid
    // surface even before the first mpv frame is committed.
    texture->handle = seed_handle;
    texture->width = texture->visible_width = d3d11_renderer_->width();
    texture->height = texture->visible_height = d3d11_renderer_->height();
    texture->release_context = nullptr;
    texture->release_callback = [](void*) {};
    texture->format = kFlutterDesktopPixelFormatBGRA8888;

    auto texture_variant =
        std::make_unique<flutter::TextureVariant>(flutter::GpuSurfaceTexture(
            kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle, [&](auto, auto) {
              std::lock_guard<std::mutex> lock(textures_mutex_);
              const auto found = textures_.find(texture_id_);
              if (!destroyed_ && texture_id_ && found != textures_.end()) {
                auto* desc = found->second.get();
                // ConsumerAcquire() is lock-free.  texture_id_ != 0 implies
                // d3d11_renderer_ is valid: UnregisterTexture guarantees that
                // Flutter stops invoking this callback before the destructor
                // resets d3d11_renderer_.
                const auto handle = d3d11_renderer_->ConsumerAcquire();
                // Flutter requires the whole descriptor to be absent when no
                // valid shared surface is available, not a null handle in it.
                if (!handle) return (FlutterDesktopGpuSurfaceDescriptor*)nullptr;
                desc->handle = handle;
                return desc;
              }
              return (FlutterDesktopGpuSurfaceDescriptor*)nullptr;
            }));
    // Register and publish the descriptor under the same lock used by the
    // raster callback. Exposing the ID before map insertion let Flutter call
    // textures_.at(new_id) in that gap and terminate on std::out_of_range.
    std::lock_guard<std::mutex> lock(textures_mutex_);
    texture_id_ =
        registrar_->texture_registrar()->RegisterTexture(texture_variant.get());
    std::cout << "media_kit: VideoOutput: Create Texture: " << texture_id_
              << std::endl;
    textures_.emplace(std::make_pair(texture_id_, std::move(texture)));
    texture_variants_.emplace(
        std::make_pair(texture_id_, std::move(texture_variant)));
    // Notify public texture update callback.
    texture_update_callback_(texture_id_, d3d11_renderer_->width(), d3d11_renderer_->height());
  }
  // S/W
  if (pixel_buffer_ != nullptr) {
    const int64_t clamped_w =
        std::clamp<int64_t>(required_width, 1, SW_RENDERING_MAX_WIDTH);
    const int64_t clamped_h =
        std::clamp<int64_t>(required_height, 1, SW_RENDERING_MAX_HEIGHT);
    sw_width_.store(clamped_w, std::memory_order_release);
    sw_height_.store(clamped_h, std::memory_order_release);
    auto pixel_buffer_texture = std::make_unique<FlutterDesktopPixelBuffer>();
    pixel_buffer_texture->buffer = pixel_buffer_.get();
    pixel_buffer_texture->width = static_cast<size_t>(clamped_w);
    pixel_buffer_texture->height = static_cast<size_t>(clamped_h);
    pixel_buffer_texture->release_context = nullptr;
    pixel_buffer_texture->release_callback = [](void*) {};
    auto texture_variant = std::make_unique<flutter::TextureVariant>(
        flutter::PixelBufferTexture([&](auto, auto) {
          std::lock_guard<std::mutex> lock(textures_mutex_);
          const auto found = pixel_buffer_textures_.find(texture_id_);
          if (!destroyed_ && texture_id_ && found != pixel_buffer_textures_.end()) {
            return found->second.get();
          } else {
            return (FlutterDesktopPixelBuffer*)nullptr;
          }
        }));
    // Register and publish the descriptor under the same lock used by the
    // raster callback. Exposing the ID before map insertion let Flutter call
    // textures_.at(new_id) in that gap and terminate on std::out_of_range.
    std::lock_guard<std::mutex> lock(textures_mutex_);
    texture_id_ =
        registrar_->texture_registrar()->RegisterTexture(texture_variant.get());
    std::cout << "media_kit: VideoOutput: Create Texture: " << texture_id_
              << std::endl;
    pixel_buffer_textures_.emplace(
        std::make_pair(texture_id_, std::move(pixel_buffer_texture)));
    texture_variants_.emplace(
        std::make_pair(texture_id_, std::move(texture_variant)));
    // Notify public texture update callback.
    texture_update_callback_(texture_id_, clamped_w, clamped_h);
  }
}

int64_t VideoOutput::GetVideoWidth() {
  // Fixed width.
  if (width_) {
    return width_.value();
  }
  // Video resolution dependent width.
  const auto [width, height] = media_kit::GetVideoDimensions(handle_);

  if (pixel_buffer_ != nullptr) {
    return media_kit_windows::ClampSoftwareVideoDimensions(
               width, height, SW_RENDERING_MAX_WIDTH, SW_RENDERING_MAX_HEIGHT)
        .first;
  }

  return width;
}

int64_t VideoOutput::GetVideoHeight() {
  // Fixed height.
  if (height_) {
    return height_.value();
  }
  // Video resolution dependent height.
  const auto [width, height] = media_kit::GetVideoDimensions(handle_);

  if (pixel_buffer_ != nullptr) {
    return media_kit_windows::ClampSoftwareVideoDimensions(
               width, height, SW_RENDERING_MAX_WIDTH, SW_RENDERING_MAX_HEIGHT)
        .second;
  }

  return height;
}
