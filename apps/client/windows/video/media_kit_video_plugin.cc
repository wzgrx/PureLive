#include "media_kit_video_plugin.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <charconv>
#include <cstdint>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <system_error>
#include <unordered_map>
#include <utility>
#include <vector>

#include "utils.h"
#include "video_output_manager.h"

namespace media_kit_video {
namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using Result = flutter::MethodResult<Value>;
using Registrar = flutter::PluginRegistrarWindows;

template <typename T>
const T* field(const Map& data, const char* key) {
  const auto it = data.find(Value(key));
  return it == data.end() ? nullptr : std::get_if<T>(&it->second);
}

bool number(const Map& data, const char* key, std::optional<int64_t>& out) {
  const auto* text = field<std::string>(data, key);
  if (!text || text->empty()) return false;
  if (*text == "null") {
    out.reset();
    return true;
  }
  int64_t value = 0;
  const auto end = text->data() + text->size();
  const auto parsed = std::from_chars(text->data(), end, value);
  if (parsed.ec != std::errc{} || parsed.ptr != end || value < 1) return false;
  out = value;
  return true;
}

struct Extent {
  int64_t texture;
  int64_t width;
  int64_t height;
  uint64_t version;
};

// One messenger, window delegate and completion queue per engine. A second
// window does not replace the first one's WNDPROC or receive its texture IDs.
class Bridge final : public flutter::Plugin {
 public:
  explicit Bridge(Registrar* owner)
      : registrar_(owner),
        channel_(owner->messenger(), "com.alexmercerind/media_kit_video",
                 &flutter::StandardMethodCodec::GetInstance()),
        manager_(std::make_unique<VideoOutputManager>(owner)) {
    if (owner->GetView()) {
      delegate_ = owner->RegisterTopLevelWindowProcDelegate(
          [this](HWND hwnd, UINT msg, WPARAM target, LPARAM) -> std::optional<LRESULT> {
            if (hwnd != window_ || msg != signal_ ||
                target != reinterpret_cast<WPARAM>(this)) return std::nullopt;
            Deliver();
            return 0;
          });
    }
    channel_.SetMethodCallHandler([this](const auto& call, auto result) {
      Handle(call, std::move(result));
    });
  }

  ~Bridge() override {
    // This bridge is owned by the engine registrar for its entire lifetime.
    // FlutterWindowsEngine detaches its messenger before destroying plugins.
    // The engine owns the channel registration and clears it with the
    // dispatcher. Calling SetMethodCallHandler here dereferences a dead engine.
    if (delegate_) registrar_->UnregisterTopLevelWindowProcDelegate(*delegate_);
    {
      std::lock_guard<std::mutex> guard(mutex_);
      closing_ = true;
      pending_.clear();
    }
    // Join while the queues and texture registrar still exist. No worker waits
    // for a message from the window or a registrar release callback.
    manager_.reset();
    Deliver();
  }

 private:
  void SignalLocked() {
    if (!closing_ && !scheduled_) {
      scheduled_ = ::PostMessageW(window_, signal_, reinterpret_cast<WPARAM>(this), 0) != FALSE;
    }
  }

  void ResizeReady(int64_t handle, Extent next) {
    std::lock_guard<std::mutex> guard(mutex_);
    if (closing_) return;
    // Coalesce a resize burst. A previous handle incarnation must never
    // displace its replacement, even when the OS reuses the same address.
    const auto current = pending_.find(handle);
    if (current != pending_.end() && current->second.version > next.version) return;
    pending_.insert_or_assign(handle, next);
    SignalLocked();
  }

  void Released(const std::shared_ptr<Result>& result) {
    std::lock_guard<std::mutex> guard(mutex_);
    completed_.push_back(result);
    SignalLocked();
  }

  void Deliver() {
    std::unordered_map<int64_t, Extent> updates;
    std::vector<std::shared_ptr<Result>> finished;
    {
      std::lock_guard<std::mutex> guard(mutex_);
      updates.swap(pending_);
      finished.swap(completed_);
      scheduled_ = false;
    }
    for (const auto& result : finished) result->Success();
    if (closing_) return;
    for (const auto& pair : updates) {
      const int64_t handle = pair.first;
      const Extent& size = pair.second;
      const auto current = active_.find(handle);
      if (current == active_.end() || current->second != size.version ||
          !manager_->Current(handle, size.texture)) continue;
      Map rect{{Value("left"), Value(0)}, {Value("top"), Value(0)},
               {Value("width"), Value(size.width)}, {Value("height"), Value(size.height)}};
      Map args{{Value("handle"), Value(handle)}, {Value("id"), Value(size.texture)},
               {Value("rect"), Value(std::move(rect))}};
      channel_.InvokeMethod("VideoOutput.Resize", std::make_unique<Value>(std::move(args)));
    }
  }

  void Handle(const flutter::MethodCall<Value>& call, std::unique_ptr<Result> reply) {
    const auto& name = call.method_name();
    // The runner registers plugins before SetChildContent reparents the
    // Flutter view. Resolve the top-level HWND on the first method call,
    // before submitting any work. It remains fixed for this engine.
    if (!window_ && delegate_) {
      const auto view = registrar_->GetView();
      if (view) window_ = ::GetAncestor(view->GetNativeWindow(), GA_ROOT);
    }
    if (!window_) {
      reply->Error("no-window", "No Windows video host");
      return;
    }
    if (name == "Utils.EnterNativeFullscreen" || name == "Utils.ExitNativeFullscreen") {
      if (name == "Utils.EnterNativeFullscreen") Utils::EnterNativeFullscreen(window_);
      else Utils::ExitNativeFullscreen(window_);
      reply->Success();
      return;
    }
    if (name != "VideoOutputManager.Create" && name != "VideoOutputManager.SetSize" &&
        name != "VideoOutputManager.SetViewport" && name != "VideoOutputManager.Dispose") {
      reply->NotImplemented();
      return;
    }

    const auto* args = call.arguments() ? std::get_if<Map>(call.arguments()) : nullptr;
    std::optional<int64_t> key;
    if (!args || !number(*args, "handle", key) || !key) {
      reply->Error("invalid-handle", "Missing playback handle");
      return;
    }
    const int64_t handle = *key;
    if (name == "VideoOutputManager.Dispose") {
      active_.erase(handle);
      // Even a duplicate dispose must wait for earlier render work to finish.
      auto result = std::shared_ptr<Result>(std::move(reply));
      manager_->Dispose(handle, [this, result] { Released(result); });
      return;
    }

    const bool creating = name == "VideoOutputManager.Create";
    const auto* data = creating ? field<Map>(*args, "configuration") : args;
    VideoOutputConfiguration config;
    if (!data || !number(*data, "width", config.width) ||
        !number(*data, "height", config.height)) {
      reply->Error("invalid-size", "Invalid video dimensions");
      return;
    }
    if (name == "VideoOutputManager.SetViewport") {
      std::optional<VideoViewport> bounds;
      if (config.width && config.height) {
        const auto* fit = field<std::string>(*args, "fit");
        auto mode = ViewFit::Contain;
        if (fit && *fit == "cover") mode = ViewFit::Cover;
        if (fit && *fit == "width") mode = ViewFit::Width;
        if (fit && *fit == "height") mode = ViewFit::Height;
        bounds = VideoViewport{*config.width, *config.height, mode};
      }
      if (active_.count(handle)) manager_->SetViewport(handle, bounds);
      reply->Success();
      return;
    }
    if (!creating) {
      if (active_.count(handle)) manager_->SetSize(handle, config.width, config.height);
      reply->Success();
      return;
    }

    if (const auto* gpu = field<bool>(*data, "enableHardwareAcceleration")) {
      config.enable_hardware_acceleration = *gpu;
    }
    if (active_.count(handle)) {
      reply->Error("duplicate-output", "Playback already has a video output");
      return;
    }
    const uint64_t version = ++serial_;
    active_[handle] = version;
    manager_->Create(handle, config, [this, handle, version](int64_t id, int64_t w, int64_t h) {
      ResizeReady(handle, {id, w, h, version});
    });
    reply->Success();
  }

  Registrar* registrar_;
  flutter::MethodChannel<Value> channel_;
  std::unique_ptr<VideoOutputManager> manager_;
  HWND window_ = nullptr;
  static constexpr UINT signal_ = WM_APP + 0x37A;
  std::optional<int> delegate_;
  uint64_t serial_ = 0;
  std::unordered_map<int64_t, uint64_t> active_;
  std::mutex mutex_;
  std::unordered_map<int64_t, Extent> pending_;
  std::vector<std::shared_ptr<Result>> completed_;
  bool closing_ = false;
  bool scheduled_ = false;
};
}  // namespace

void MediaKitVideoPlugin::RegisterWithRegistrar(Registrar* registrar) {
  registrar->AddPlugin(std::make_unique<Bridge>(registrar));
}
}  // namespace media_kit_video
