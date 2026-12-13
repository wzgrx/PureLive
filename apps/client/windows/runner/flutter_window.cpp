#include "flutter_window.h"
#include "install_session.h"

#include <optional>
#include <cstdint>
#include <dwmapi.h>

namespace {
constexpr UINT kFinishClose = WM_APP + 0x271;
constexpr UINT_PTR kCloseTimeout = 0x65a9;
constexpr UINT_PTR kPresentTimer = 0x65aa;
using Value = flutter::EncodableValue;
}

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

// The first frame may contain a launch screen. Content and refreshed data
// have separate, bounded opportunities to invalidate a stale swap chain.
void FlutterWindow::Present(unsigned phase) {
  const auto now = ::GetTickCount64();
  if (phase <= phase_ || now >= present_until_) return;
  phase_ = phase;
  attempts_ = 0;
  next_present_ = now;
  ::SetTimer(GetHandle(), kPresentTimer, 130, nullptr);
}

void FlutterWindow::RefreshVisible(HWND hwnd) {
  const auto now = ::GetTickCount64();
  if (now >= present_until_ || !flutter_controller_ || attempts_ >= 3) {
    ::KillTimer(hwnd, kPresentTimer);
    return;
  }
  if (now < next_present_ || closing_ || ending_ ||
      !::IsWindowVisible(hwnd) || ::IsIconic(hwnd)) return;
  const auto view = flutter_controller_->view()->GetNativeWindow();
  RECT bounds{};
  if (!view || !::IsWindowVisible(view) || !::GetClientRect(view, &bounds) ||
      bounds.right <= bounds.left || bounds.bottom <= bounds.top) return;
  ++attempts_;
  next_present_ = now + 160 * attempts_ * attempts_;
  ::InvalidateRect(view, nullptr, FALSE);
  flutter_controller_->ForceRedraw();
}

void FlutterWindow::PlaybackKeys(bool active) {
  if (!flutter_controller_ || active == playback_keys_) return;
  const HWND view = flutter_controller_->view()->GetNativeWindow();
  if (!::IsWindow(view)) return;
  if (active) {
    editor_context_ = ::ImmAssociateContext(view, nullptr);
  } else {
    ::ImmAssociateContext(view, editor_context_);
    editor_context_ = nullptr;
  }
  playback_keys_ = active;
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  present_until_ = ::GetTickCount64() + 20000;
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  desktop_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "astra/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  desktop_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& name = call.method_name();
    HWND hwnd = GetHandle();
    if (name == "accent") {
      DWORD color = 0;
      BOOL opaque = FALSE;
      if (SUCCEEDED(::DwmGetColorizationColor(&color, &opaque))) {
        result->Success(Value(static_cast<int64_t>(color | 0xff000000u)));
      } else {
        result->Success();
      }
    } else if (name == "host") {
      result->Success(Value(static_cast<int64_t>(reinterpret_cast<intptr_t>(hwnd))));
    } else if (name == "playbackKeys") {
      const bool* active = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      if (!active) {
        result->Error("argument", "Expected playback mode");
        return;
      }
      PlaybackKeys(*active);
      result->Success();
    } else if (name == "homeFrame" || name == "firstData") {
      Present(name == "homeFrame" ? 2u : 3u);
      result->Success();
    } else if (name == "ready") {
      owns_close_ = true;
      const auto* maximize = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      start_maximized_ = maximize && *maximize;
      const auto child = flutter_controller_->view()->GetNativeWindow();
      RECT area{};
      const bool sized = ::GetClientRect(hwnd, &area) && area.right > 0 &&
          area.bottom > 0 && ::SetWindowPos(child, nullptr, 0, 0, area.right,
              area.bottom, SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOREDRAW);
      if (start_maximized_ && ::IsWindowVisible(hwnd) && !::IsIconic(hwnd)) {
        ::ShowWindow(hwnd, SW_SHOWMAXIMIZED);
      }
      result->Success(Value(sized));
      if (setup_pending_) {
        setup_pending_ = false;
        ::PostMessageW(hwnd, InstallSession::kExit, 0, 0);
      }
    } else if (name == "resume") {
      if (!confirmed_) closing_ = false;
      result->Success();
    } else if (name == "finish") {
      closing_ = true;
      finish_requested_ = true;
      if (::PostMessage(hwnd, kFinishClose, 0, 0)) {
        result->Success();
      } else {
        closing_ = false;
        finish_requested_ = false;
        result->Error("post", "Close was not queued");
      }
    } else {
      result->NotImplemented();
    }
  });

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    if (start_maximized_) {
      ::ShowWindow(GetHandle(), SW_SHOWMAXIMIZED);
    } else {
      Show();
    }
    Present(1u);
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  PlaybackKeys(false);
  present_until_ = 0;
  if (GetHandle()) ::KillTimer(GetHandle(), kPresentTimer);
  if (desktop_) {
    desktop_->SetMethodCallHandler(nullptr);
    desktop_.reset();
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == InstallSession::kExit) {
    if (!owns_close_) {
      setup_pending_ = true;
    } else if (desktop_ && !closing_ && !ending_) {
      desktop_->InvokeMethod("setupExit", nullptr);
    }
    return 0;
  }
  if (message == WM_TIMER && wparam == kPresentTimer) {
    RefreshVisible(hwnd);
    return 0;
  }
  if (message == kFinishClose || (message == WM_TIMER &&
      wparam == kCloseTimeout && confirmed_)) {
    if (closing_ && (finish_requested_ || confirmed_) && !ending_) {
      ::KillTimer(hwnd, kCloseTimeout);
      if (!::DestroyWindow(hwnd)) closing_ = false;
    }
    return 0;
  }
  if (desktop_ && owns_close_) {
    // Restart Manager can first ask, then cancel. The query must not hide
    // the window, stop playback or dismantle an in-progress recording.
    if (message == WM_QUERYENDSESSION) {
      ending_ = true;
      return TRUE;
    }
    if (message == WM_ENDSESSION) {
      ending_ = false;
      if (wparam == FALSE) {
        if (confirmed_) ::KillTimer(hwnd, kCloseTimeout);
        confirmed_ = false;
        closing_ = finish_requested_;
        if (finish_requested_) ::PostMessage(hwnd, kFinishClose, 0, 0);
      } else if (!confirmed_) {
        confirmed_ = true;
        closing_ = true;
        ::SetTimer(hwnd, kCloseTimeout, 4500, nullptr);
        desktop_->InvokeMethod("sessionEnd", nullptr);
      }
      return 0;
    }
    if (message == WM_CLOSE) {
      if (!closing_ && !ending_) {
        closing_ = true;
        desktop_->InvokeMethod("close", nullptr);
      }
      return 0;
    }
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
