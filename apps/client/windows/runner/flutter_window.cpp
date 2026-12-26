#include "flutter_window.h"
#include "install_session.h"

#include <optional>
#include <cstdint>
#include <utility>
#include <dwmapi.h>
#include <wtsapi32.h>

namespace {
constexpr UINT kFinishClose = WM_APP + 0x271;
constexpr UINT kPresentedFrame = WM_APP + 0x272;
constexpr UINT_PTR kCloseTimeout = 0x65a9;
constexpr UINT_PTR kPresentTimer = 0x65aa;
constexpr UINT_PTR kRestoreSurface = 0x65ab;
using Value = flutter::EncodableValue;

// Only an active, unlocked Windows session can retain speech while
// another window has focus. No account name or other session is queried.
std::optional<bool> SessionLocked() {
  LPWSTR buffer = nullptr;
  DWORD bytes = 0;
  if (!::WTSQuerySessionInformationW(WTS_CURRENT_SERVER_HANDLE, WTS_CURRENT_SESSION,
                                     WTSSessionInfoEx, &buffer, &bytes)) {
    return std::nullopt;
  }
  std::optional<bool> locked;
  if (buffer && bytes >= sizeof(WTSINFOEXW)) {
    const auto* info = reinterpret_cast<const WTSINFOEXW*>(buffer);
    if (info->Level == 1) {
      const auto& session = info->Data.WTSInfoExLevel1;
      locked = session.SessionState != WTSActive ||
               session.SessionFlags != WTS_SESSIONSTATE_UNLOCK;
    }
  }
  ::WTSFreeMemory(buffer);
  return locked;
}

// The notification area uses a system metric, independent of the HWND's
// current monitor or Flutter's view scale. Match the tray library's HICON.
Value TrayMetrics() {
  const int edge = ::GetSystemMetrics(SM_CXSMICON);
  const int height = ::GetSystemMetrics(SM_CYSMICON);
  HIGHCONTRASTW contrast{};
  contrast.cbSize = sizeof(contrast);
  bool dark = false;
  COLORREF foreground = RGB(0, 0, 0);
  if (::SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0) &&
      (contrast.dwFlags & HCF_HIGHCONTRASTON) != 0) {
    foreground = ::GetSysColor(COLOR_WINDOWTEXT);
    dark = 299 * GetRValue(foreground) + 587 * GetGValue(foreground) +
        114 * GetBValue(foreground) >= 128000;
  } else {
    DWORD light = 1;
    DWORD bytes = sizeof(light);
    if (::RegGetValueW(HKEY_CURRENT_USER,
          L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
          L"SystemUsesLightTheme", RRF_RT_REG_DWORD, nullptr, &light, &bytes) == ERROR_SUCCESS) {
      dark = light == 0;
    }
    if (dark) foreground = RGB(255, 255, 255);
  }
  return Value(flutter::EncodableMap{
      {Value("edge"), Value(edge)}, {Value("height"), Value(height)},
      {Value("foreground"), Value(static_cast<int>(foreground))},
      {Value("dark"), Value(dark)}});
}
}

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             const InstallSession& session)
    : session_(session), project_(project) {}

FlutterWindow::~FlutterWindow() {
  // Keep the derived teardown path available even on failed startup.
  Destroy();
}

void FlutterWindow::FlushTrayRefresh() {
  if (!tray_refresh_pending_ || !desktop_ || !owns_close_ || closing_ ||
      ending_ || confirmed_ || finish_reply_) return;
  tray_refresh_pending_ = false;
  // Recheck the entry as well as its DPI and colours. Explorer can
  // restart while the user is deciding whether to stop a recording.
  desktop_->InvokeMethod("taskbarCreated", nullptr);
}

void FlutterWindow::QueueFinish() {
  // A Restart Manager query may be cancelled. Defer an independently
  // approved exit until the query ends, posting it at most once.
  if (!finish_reply_ || finish_queued_ || ending_) return;
  const HWND hwnd = GetHandle();
  if (hwnd && ::PostMessageW(hwnd, kFinishClose, 0, 0)) {
    finish_queued_ = true;
    return;
  }
  closing_ = confirmed_;
  auto reply = std::move(finish_reply_);
  reply->Error("post", "Close was not queued");
  FlushTrayRefresh();
}

// A splash frame can arrive after the home tree was submitted. Only credit
// a callback to the phase for which it was armed. Never access the runner
// or manipulate HWNDs from an engine callback.
void FlutterWindow::AwaitFrame() {
  if (waiting_frame_ || !frame_host_ || !flutter_controller_) return;
  waiting_frame_ = true;
  const std::weak_ptr<HWND> host = frame_host_;
  flutter_controller_->engine()->SetNextFrameCallback([host, phase = phase_]() {
    if (const auto target = host.lock()) {
      ::PostMessageW(*target, kPresentedFrame,
                     reinterpret_cast<WPARAM>(target.get()), static_cast<LPARAM>(phase));
    }
  });
}

bool FlutterWindow::AwaitingPresentation() const {
  return !first_raster_ || !revealed_ || presented_ < phase_;
}

void FlutterWindow::RevealOnce(HWND hwnd) {
  if (revealed_ || closing_ || ending_ || destroying_) return;
  if (!::IsWindowVisible(hwnd) && !::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, start_maximized_ ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL);
  }
  if (::IsWindowVisible(hwnd) || ::IsIconic(hwnd)) revealed_ = true;
}

void FlutterWindow::Present(unsigned phase) {
  const auto now = ::GetTickCount64();
  if (!frame_host_ || phase <= phase_) return;
  if (!present_until_) present_until_ = now + 30000;
  if (now >= present_until_) return;
  phase_ = phase;
  attempts_ = 0;
  next_present_ = now;
  // Layout precedes runApp. A submitted content frame (including a launch
  // error page) is stronger evidence that we can expose a stalled window.
  reveal_after_ = now + (phase == 1u ? 1500 : 300);
  AwaitFrame();
  if (!::SetTimer(GetHandle(), kPresentTimer, 150, nullptr)) RevealOnce(GetHandle());
  if (phase > 1u && flutter_controller_) flutter_controller_->ForceRedraw();
}

void FlutterWindow::RefreshVisible(HWND hwnd) {
  const auto now = ::GetTickCount64();
  if (!AwaitingPresentation() || now >= present_until_ ||
      !flutter_controller_ || attempts_ >= 6) {
    ::KillTimer(hwnd, kPresentTimer);
    return;
  }
  if (restoring_ || now < next_present_ || closing_ || ending_) return;
  if (!revealed_ && now >= reveal_after_) RevealOnce(hwnd);
  if (!flutter_controller_ || !::IsWindowVisible(hwnd) || ::IsIconic(hwnd)) return;
  const auto view = flutter_controller_->view()->GetNativeWindow();
  RECT bounds{};
  if (!view || !::IsWindowVisible(view) || !::GetClientRect(hwnd, &bounds) ||
      bounds.right < 2 || bounds.bottom < 2) return;
  ++attempts_;
  next_present_ = now + 650;
  AwaitFrame();
  // ANGLE can coalesce two synchronous resizes into one unchanged surface.
  // Only shrink when a separate restoration turn has already been armed.
  if (::SetTimer(hwnd, kRestoreSurface, 50, nullptr)) {
    restoring_ = true;
    ::SetWindowPos(view, nullptr, 0, 0, bounds.right - 1, bounds.bottom,
                   SWP_NOACTIVATE | SWP_NOZORDER);
  }
  if (flutter_controller_) flutter_controller_->ForceRedraw();
}

void FlutterWindow::RestoreSurface(HWND hwnd) {
  ::KillTimer(hwnd, kRestoreSurface);
  if (!restoring_ || !flutter_controller_) return;
  restoring_ = false;
  // Always finish a pending resize, even after the last frame signal or
  // timeout. A DPI change or maximize may have replaced the old bounds.
  RECT bounds{};
  const auto view = flutter_controller_->view()->GetNativeWindow();
  if (!view || !::GetClientRect(hwnd, &bounds) || bounds.right < 1 ||
      bounds.bottom < 1) return;
  ::SetWindowPos(view, nullptr, 0, 0, bounds.right, bounds.bottom,
                 SWP_NOACTIVATE | SWP_NOZORDER);
  if (!flutter_controller_ || closing_ || ending_ || !::IsWindowVisible(hwnd) ||
      ::IsIconic(hwnd)) return;
  ::SetWindowPos(hwnd, nullptr, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE |
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  ::RedrawWindow(hwnd, nullptr, nullptr, RDW_FRAME | RDW_INVALIDATE | RDW_ALLCHILDREN);
  ::DwmFlush();
  if (flutter_controller_) flutter_controller_->ForceRedraw();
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
  destroying_ = false;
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
  frame_host_ = std::make_shared<HWND>(GetHandle());
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  desktop_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "astra/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  desktop_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& name = call.method_name();
    HWND hwnd = GetHandle();
    if (name == "watchSession") {
      if (!session_window_ && hwnd &&
          ::WTSRegisterSessionNotification(hwnd, NOTIFY_FOR_THIS_SESSION)) {
        session_window_ = hwnd;
      }
      const auto locked = session_window_ ? SessionLocked() : std::nullopt;
      if (locked.has_value()) {
        result->Success(Value(*locked));
      } else {
        result->Success();
      }
    } else if (name == "trayMetrics") {
      result->Success(TrayMetrics());
    } else if (name == "accent") {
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
    } else if (name == "firstRasterized") {
      first_raster_ = true;
      if (!AwaitingPresentation()) ::KillTimer(hwnd, kPresentTimer);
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
      Present(1u);
      result->Success(Value(sized));
      if (setup_pending_) {
        setup_pending_ = false;
        ::PostMessageW(hwnd, InstallSession::kExit, 0, 0);
      }
    } else if (name == "resume") {
      if (!confirmed_ && !finish_reply_) closing_ = false;
      result->Success();
      FlushTrayRefresh();
    } else if (name == "finish") {
      if (finish_reply_) {
        result->Error("closing", "Close already queued");
        return;
      }
      closing_ = true;
      finish_reply_ = std::move(result);
      QueueFinish();
    } else {
      result->NotImplemented();
    }
  });

  // Listen before layout so even a startup error page can show. Do not
  // request a frame on the temporary, pre-layout surface.
  AwaitFrame();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (destroying_) return;
  destroying_ = true;
  if (session_window_) {
    ::WTSUnRegisterSessionNotification(session_window_);
    session_window_ = nullptr;
  }
  // WM_DESTROY commits the close. Reply while the Flutter messenger is still
  // attached; a refused DestroyWindow retains the request for rollback.
  if (auto reply = std::move(finish_reply_)) reply->Success();
  PlaybackKeys(false);
  present_until_ = 0;
  if (frame_host_) {
    ::KillTimer(*frame_host_, kPresentTimer);
    ::KillTimer(*frame_host_, kRestoreSurface);
    frame_host_.reset();
  }
  waiting_frame_ = false;
  restoring_ = false;
  if (desktop_) {
    desktop_->SetMethodCallHandler(nullptr);
    desktop_.reset();
  }
  // Destroying the Flutter child can synchronously notify the parent.
  // Keep these messages away from a partially dismantled view.
  flutter_controller_.reset();

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (destroying_) return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
  if (message == WM_WTSSESSION_CHANGE && session_window_ == hwnd && desktop_) {
    const bool blocked = wparam == WTS_SESSION_LOCK || wparam == WTS_SESSION_LOGOFF ||
                         wparam == WTS_CONSOLE_DISCONNECT || wparam == WTS_REMOTE_DISCONNECT;
    const bool locked = blocked || SessionLocked().value_or(true);
    desktop_->InvokeMethod("sessionLocked", std::make_unique<Value>(locked));
    return 0;
  }
  if ((message == WM_SHOWWINDOW && wparam) || (message == WM_SIZE && wparam == SIZE_MINIMIZED)) {
    revealed_ = true;
  }
  if (message == kPresentedFrame) {
    if (!frame_host_ || reinterpret_cast<WPARAM>(frame_host_.get()) != wparam) return 0;
    waiting_frame_ = false;
    presented_ = static_cast<unsigned>(lparam);
    RevealOnce(hwnd);
    if (!AwaitingPresentation()) {
      ::KillTimer(hwnd, kPresentTimer);
    } else if (presented_ < phase_ && flutter_controller_ && !closing_ && !ending_) {
      AwaitFrame();
      flutter_controller_->ForceRedraw();
    }
    return 0;
  }
  if (message == WM_TIMER && wparam == kRestoreSurface) {
    RestoreSurface(hwnd);
    return 0;
  }
  // A recreated taskbar has lost the notification entry, even when the DPI
  // and theme are unchanged. Let plugins see the broadcast as usual as well.
  static const UINT taskbar_created = ::RegisterWindowMessageW(L"TaskbarCreated");
  const bool recreated = taskbar_created != 0 && message == taskbar_created;
  if (desktop_ && owns_close_ &&
      (recreated || message == WM_DPICHANGED || message == WM_DISPLAYCHANGE ||
       message == WM_SYSCOLORCHANGE || message == WM_SETTINGCHANGE ||
       message == WM_THEMECHANGED)) {
    if (closing_ || ending_ || confirmed_) {
      tray_refresh_pending_ = true;
    } else {
      desktop_->InvokeMethod(recreated ? "taskbarCreated" : "trayEnvironmentChanged", nullptr);
    }
  }
  if (message == InstallSession::kExit) {
    if (!session_.ExitRequested()) return 0;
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
    if (message == kFinishClose) finish_queued_ = false;
    if (closing_ && (finish_reply_ || confirmed_) && !ending_) {
      ::KillTimer(hwnd, kCloseTimeout);
      // PostMessage only accepted the request. Keep Dart's rollback path
      // alive until we know whether the window actually went away.
      if (!::DestroyWindow(hwnd) && ::IsWindow(hwnd) && !destroying_) {
        auto reply = std::move(finish_reply_);
        closing_ = false;
        confirmed_ = false;
        if (reply) reply->Error("close_failed", "Window was not destroyed");
        FlushTrayRefresh();
      }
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
        // A cancelled session query does not answer an earlier WM_CLOSE.
        // Keep a pending recording prompt in charge of resume/finish and
        // defer any Explorer refresh until that decision is delivered.
        if (confirmed_) {
          ::KillTimer(hwnd, kCloseTimeout);
          confirmed_ = false;
          closing_ = finish_reply_ != nullptr;
        }
        FlushTrayRefresh();
      } else if (!confirmed_) {
        confirmed_ = true;
        closing_ = true;
        ::SetTimer(hwnd, kCloseTimeout, 4500, nullptr);
        desktop_->InvokeMethod("sessionEnd", nullptr);
      }
      QueueFinish();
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
