#include "flutter_window.h"

#include <cstdint>
#include "uninstall_shutdown.h"

#include <algorithm>
#include <cmath>
#include <optional>
#include <set>

#include <flutter/standard_method_codec.h>
#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kStartupFrame = WM_APP + 0x251;
constexpr UINT_PTR kStartupRecoveryTimer = 0x504C;
constexpr int kStartupRecoveryAttempts = 5;
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {
  // Some Dart-side exit paths end the message loop before Windows has sent
  // WM_DESTROY. Calling Destroy only from Win32Window's base destructor is too
  // late: C++ has already destroyed flutter_controller_, while its child HWND
  // can still synchronously notify the live parent window. Tear down through
  // the derived virtual OnDestroy while every guard member is still alive.
  Destroy();
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }
  flutter_controller_destroying_ = false;

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  normal_close_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "pure_live/window_close",
          &flutter::StandardMethodCodec::GetInstance());
  normal_close_barrier_ = std::make_unique<NormalCloseBarrier>(
      GetHandle(), [this](NormalCloseBarrier::Token token) {
        if (flutter_controller_destroying_ || !normal_close_channel_) return;
        flutter::EncodableMap args;
        args[flutter::EncodableValue("generation")] = flutter::EncodableValue(token.generation);
        args[flutter::EncodableValue("ticket")] = flutter::EncodableValue(token.ticket);
        normal_close_channel_->InvokeMethod("closeRequested",
            std::make_unique<flutter::EncodableValue>(args));
      }, [this]() { return DestroyWindow(GetHandle()) != FALSE; });
  normal_close_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (!normal_close_barrier_ || flutter_controller_destroying_) {
      result->Error("closed", "The owned desktop window is no longer available");
      return;
    }
    const auto owner = normal_close_barrier_->generation();
    if (call.method_name() == "getOwner") {
      flutter::EncodableMap value;
      value[flutter::EncodableValue("generation")] = flutter::EncodableValue(owner);
      result->Success(flutter::EncodableValue(value));
      return;
    }
    const auto* args = call.arguments() ? std::get_if<flutter::EncodableMap>(call.arguments()) : nullptr;
    auto number = [args](const char* key) -> int64_t {
      if (!args) return 0;
      const auto it = args->find(flutter::EncodableValue(key));
      if (it == args->end()) return 0;
      if (const auto* n = std::get_if<int64_t>(&it->second)) return *n;
      if (const auto* n = std::get_if<int32_t>(&it->second)) return *n;
      return 0;
    };
    const auto generation = number("generation");
    if (call.method_name() == "ready") {
      result->Success(flutter::EncodableValue(normal_close_barrier_->Ready(generation)));
    } else if (call.method_name() == "reserveApprovedExit") {
      const auto token = normal_close_barrier_->Reserve(generation);
      if (!token.ticket) { result->Error("retired", "The desktop window owner is not ready"); return; }
      flutter::EncodableMap value;
      value[flutter::EncodableValue("generation")] = flutter::EncodableValue(token.generation);
      value[flutter::EncodableValue("ticket")] = flutter::EncodableValue(token.ticket);
      result->Success(flutter::EncodableValue(value));
    } else if (call.method_name() == "release") {
      result->Success(flutter::EncodableValue(normal_close_barrier_->Release({generation, number("ticket")})));
    } else if (call.method_name() == "approve") {
      // Keep the reply independent of this/controller lifetime. Success tears
      // down its messenger; only a failed native destroy may send an error.
      auto reply = std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(std::move(result));
      const bool queued = normal_close_barrier_->Approve(
          {generation, number("ticket")}, [reply](DWORD error) {
            reply->Error("close_failed", "The owned desktop window could not close",
                         flutter::EncodableValue(static_cast<int64_t>(error)));
          });
      if (!queued) reply->Success(flutter::EncodableValue(false));
    } else {
      result->NotImplemented();
    }
  });

  display_mode_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "pure_live/display_mode",
          &flutter::StandardMethodCodec::GetInstance());
  display_mode_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() == "getDisplayModeInfo" ||
            call.method_name() == "setHighRefreshRate") {
          const DisplayModeSnapshot snapshot = ReadDisplayMode();
          RememberDisplayMode(snapshot);
          result->Success(EncodeDisplayMode(snapshot));
          return;
        }
        result->NotImplemented();
      });

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  playback_keyboard_ = std::make_unique<PlaybackKeyboard>(
      flutter_controller_->view()->GetNativeWindow());
  playback_keyboard_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "pure_live/playback_keyboard", &flutter::StandardMethodCodec::GetInstance());
  playback_keyboard_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "setPlaybackKeyboardMode") {
      const auto* enabled = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      if (!enabled || !playback_keyboard_) {
        result->Error("invalid", "Expected a playback keyboard mode");
        return;
      }
      playback_keyboard_->SetEnabled(*enabled);
      result->Success();
      return;
    }
    if (call.method_name() == "getPlaybackKeyboardState" && playback_keyboard_) {
      result->Success(flutter::EncodableValue(flutter::EncodableMap{
          {flutter::EncodableValue("enabled"), flutter::EncodableValue(playback_keyboard_->enabled())},
          {flutter::EncodableValue("hasImeContext"), flutter::EncodableValue(playback_keyboard_->has_context())}}));
      return;
    }
    result->NotImplemented();
  });


  startup_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "pure_live/window_startup",
          &flutter::StandardMethodCodec::GetInstance());
  startup_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "getWindowHandle") {
      result->Success(flutter::EncodableValue(
          static_cast<int64_t>(reinterpret_cast<intptr_t>(GetHandle()))));
      return;
    }
    if (call.method_name() == "uninstallReady") {
      uninstall_ready_ = true;
      result->Success();
      DispatchUninstallShutdown();
      return;
    }
    if (call.method_name() != "layoutReady" && call.method_name() != "contentReady") {
      result->NotImplemented();
      return;
    }
    bool& ready = call.method_name() == "layoutReady"
        ? startup_layout_ready_ : startup_content_ready_;
    if (ready) {
      result->Success();
      return;
    }
    ready = true;
    startup_recovery_attempts_ = 0;
    startup_recovery_started_ = false;
    StartStartupRecovery();
    result->Success();
  });
  startup_callback_ = std::make_shared<StartupCallback>();
  startup_callback_->window = GetHandle();
  const std::weak_ptr<StartupCallback> callback = startup_callback_;
  flutter_controller_->engine()->SetNextFrameCallback([callback]() {
    if (auto state = callback.lock(); state && state->window) {
      PostMessage(state->window, kStartupFrame, 0, 0);
    }
  });
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  // FlutterViewController destruction synchronously destroys its child HWND,
  // which sends WM_PARENTNOTIFY back to this top-level window. At that point
  // the wrapper still exists but its internal view is null, so forwarding the
  // re-entrant message would crash in FlutterWindowsView::GetEngine().
  flutter_controller_destroying_ = true;
  KillTimer(GetHandle(), kStartupRecoveryTimer);
  if (startup_callback_) startup_callback_->window = nullptr;
  startup_callback_.reset();
  if (normal_close_barrier_) normal_close_barrier_->Invalidate();
  normal_close_channel_.reset();
  // Keep the invalidated policy alive until the active WndProc returns.
  startup_channel_.reset();
  playback_keyboard_channel_.reset();
  playback_keyboard_.reset();
  display_mode_channel_.reset();
  flutter_controller_.reset();

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Restart Manager must bypass the normal hide-to-tray close policy.
  // A query alone never closes the app; cancellation must leave it running.
  if (message == WM_QUERYENDSESSION && (lparam & ENDSESSION_CLOSEAPP)) {
    return TRUE;
  }
  if (message == WM_ENDSESSION && (lparam & ENDSESSION_CLOSEAPP)) {
    if (wparam) {
      uninstall_requested_ = true;
      DispatchUninstallShutdown();
    }
    return 0;
  }
  if (message == UninstallShutdownMessage()) {
    uninstall_requested_ = true;
    DispatchUninstallShutdown();
    return 0;
  }
  if (normal_close_barrier_ &&
      normal_close_barrier_->Handle(hwnd, message, wparam, lparam)) return 0;
  if (message == kStartupFrame) {
    if (flutter_controller_destroying_) return 0;
    startup_frame_seen_ = true;
    // The Dart shell owns normal show/focus/maximize. A preparation failure
    // still needs to show its error page before the shell has been started.
    if (!startup_layout_ready_) Show();
    StartStartupRecovery();
    RecoverStartupSurface();
    return 0;
  }
  if (message == WM_TIMER && wparam == kStartupRecoveryTimer) {
    RecoverStartupSurface();
    return 0;
  }
  if (message == WM_MOVE || message == WM_DISPLAYCHANGE ||
      message == WM_DPICHANGED) {
    NotifyDisplayModeChanged(message == WM_DISPLAYCHANGE);
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_ && !flutter_controller_destroying_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_ && !flutter_controller_destroying_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::DispatchUninstallShutdown() {
  if (!uninstall_ready_ || !uninstall_requested_ || uninstall_sent_ ||
      flutter_controller_destroying_ || !startup_channel_) return;
  uninstall_sent_ = true;
  startup_channel_->InvokeMethod("shutdownForUninstall", nullptr);
}

void FlutterWindow::StartStartupRecovery() {
  if (startup_recovery_started_ || flutter_controller_destroying_) return;
  // Layout/content notifications share an absolute cutoff; repeated messages
  // cannot extend startup repair indefinitely or alter normal window geometry.
  if (startup_recovery_deadline_ == 0) {
    startup_recovery_deadline_ = GetTickCount64() + 30000;
  }
  if (GetTickCount64() >= startup_recovery_deadline_) return;
  startup_recovery_started_ = true;
  SetTimer(GetHandle(), kStartupRecoveryTimer, 1000, nullptr);
}

void FlutterWindow::RecoverStartupSurface() {
  if (!flutter_controller_ || flutter_controller_destroying_) return;
  // Bounded startup recovery only; later resizes belong to the normal runner.
  if (startup_recovery_attempts_ >= kStartupRecoveryAttempts ||
      GetTickCount64() >= startup_recovery_deadline_) {
    KillTimer(GetHandle(), kStartupRecoveryTimer);
    return;
  }
  const HWND parent = GetHandle();
  if (!IsWindowVisible(parent) || IsIconic(parent)) return;
  RECT bounds{};
  if (!GetClientRect(parent, &bounds)) return;
  const int width = bounds.right - bounds.left;
  const int height = bounds.bottom - bounds.top;
  if (width < 2 || height < 2) return;
  if (++startup_recovery_attempts_ == kStartupRecoveryAttempts) {
    KillTimer(parent, kStartupRecoveryTimer);
  }
  const HWND child = flutter_controller_->view()->GetNativeWindow();
  // ForceRedraw alone cannot repair an in-flight surface resize. Reissue a
  // real child-size transition, then restore the exact current client bounds.
  // The top-level size, monitor, DPI, activation and maximized state stay owned
  // by window_manager. Inspired by rustdesk/rustdesk PR #15717's child refresh.
  constexpr UINT flags = SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOOWNERZORDER;
  SetWindowPos(child, nullptr, 0, 0, width - 1, height, flags);
  SetWindowPos(child, nullptr, 0, 0, width, height, flags);
  flutter_controller_->ForceRedraw();
  // The first native frame can still be the loading skeleton. Keep one
  // scheduled resync after it so a pending initial surface resize cannot
  // strand the first content frame. Recovery remains bounded to startup.
  if (startup_frame_seen_ && startup_recovery_attempts_ >= 2) {
    startup_recovery_attempts_ = kStartupRecoveryAttempts;
    KillTimer(parent, kStartupRecoveryTimer);
  }
}

FlutterWindow::DisplayModeSnapshot FlutterWindow::ReadDisplayMode() const {
  DisplayModeSnapshot snapshot;
  const HWND window = const_cast<FlutterWindow*>(this)->GetHandle();
  if (!window) {
    return snapshot;
  }

  const HMONITOR monitor =
      MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST);
  MONITORINFOEXW monitor_info{};
  monitor_info.cbSize = sizeof(monitor_info);
  if (!GetMonitorInfoW(monitor, &monitor_info)) {
    return snapshot;
  }
  snapshot.device_name = monitor_info.szDevice;

  DEVMODEW current{};
  current.dmSize = sizeof(current);
  if (!EnumDisplaySettingsExW(monitor_info.szDevice, ENUM_CURRENT_SETTINGS,
                              &current, 0)) {
    return snapshot;
  }

  snapshot.width = static_cast<int>(current.dmPelsWidth);
  snapshot.height = static_cast<int>(current.dmPelsHeight);
  if (current.dmDisplayFrequency > 1 && current.dmDisplayFrequency < 1000) {
    snapshot.current_refresh_rate =
        static_cast<double>(current.dmDisplayFrequency);
  }

  std::set<DWORD> rates;
  DEVMODEW mode{};
  for (DWORD mode_index = 0;; ++mode_index) {
    mode = {};
    mode.dmSize = sizeof(mode);
    if (!EnumDisplaySettingsExW(monitor_info.szDevice, mode_index, &mode,
                                0)) {
      break;
    }
    if (mode.dmPelsWidth != current.dmPelsWidth ||
        mode.dmPelsHeight != current.dmPelsHeight ||
        (mode.dmDisplayFlags & DM_INTERLACED) != 0 ||
        mode.dmDisplayFrequency <= 1 || mode.dmDisplayFrequency >= 1000) {
      continue;
    }
    rates.insert(mode.dmDisplayFrequency);
  }
  if (snapshot.current_refresh_rate > 0) {
    rates.insert(static_cast<DWORD>(std::lround(snapshot.current_refresh_rate)));
  }
  for (const DWORD rate : rates) {
    snapshot.supported_refresh_rates.push_back(static_cast<double>(rate));
  }
  snapshot.max_refresh_rate = snapshot.supported_refresh_rates.empty()
                                  ? snapshot.current_refresh_rate
                                  : snapshot.supported_refresh_rates.back();
  return snapshot;
}

flutter::EncodableValue FlutterWindow::EncodeDisplayMode(
    const DisplayModeSnapshot& snapshot) const {
  flutter::EncodableList rates;
  rates.reserve(snapshot.supported_refresh_rates.size());
  for (const double rate : snapshot.supported_refresh_rates) {
    rates.emplace_back(rate);
  }

  flutter::EncodableMap map;
  map[flutter::EncodableValue("enabled")] = flutter::EncodableValue(true);
  map[flutter::EncodableValue("currentRefreshRate")] =
      flutter::EncodableValue(snapshot.current_refresh_rate);
  map[flutter::EncodableValue("maxRefreshRate")] =
      flutter::EncodableValue(snapshot.max_refresh_rate);
  map[flutter::EncodableValue("preferredRefreshRate")] =
      flutter::EncodableValue(snapshot.current_refresh_rate);
  map[flutter::EncodableValue("requestedRefreshRate")] =
      flutter::EncodableValue(snapshot.current_refresh_rate);
  map[flutter::EncodableValue("supportedRefreshRates")] =
      flutter::EncodableValue(std::move(rates));
  map[flutter::EncodableValue("width")] =
      flutter::EncodableValue(snapshot.width);
  map[flutter::EncodableValue("height")] =
      flutter::EncodableValue(snapshot.height);
  return flutter::EncodableValue(std::move(map));
}

void FlutterWindow::NotifyDisplayModeChanged(bool force) {
  if (!display_mode_channel_) {
    return;
  }

  // WM_MOVE can be emitted many times per second while dragging a window.
  // Check the inexpensive monitor identity first and enumerate display modes
  // only after the window really crosses to another monitor. Display-mode
  // changes arrive through WM_DISPLAYCHANGE with force=true.
  if (!force && !last_display_device_.empty()) {
    const HWND window = GetHandle();
    const HMONITOR monitor =
        MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST);
    MONITORINFOEXW monitor_info{};
    monitor_info.cbSize = sizeof(monitor_info);
    if (GetMonitorInfoW(monitor, &monitor_info) &&
        last_display_device_ == monitor_info.szDevice) {
      return;
    }
  }

  const DisplayModeSnapshot snapshot = ReadDisplayMode();
  const bool changed =
      snapshot.device_name != last_display_device_ ||
      snapshot.width != last_display_width_ ||
      snapshot.height != last_display_height_ ||
      std::abs(snapshot.current_refresh_rate - last_display_refresh_rate_) >
          0.1;
  if (!force && !changed) {
    return;
  }
  RememberDisplayMode(snapshot);
  display_mode_channel_->InvokeMethod(
      "displayModeChanged",
      std::make_unique<flutter::EncodableValue>(EncodeDisplayMode(snapshot)));
}

void FlutterWindow::RememberDisplayMode(
    const DisplayModeSnapshot& snapshot) {
  last_display_device_ = snapshot.device_name;
  last_display_width_ = snapshot.width;
  last_display_height_ = snapshot.height;
  last_display_refresh_rate_ = snapshot.current_refresh_rate;
}
