#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "win32_window.h"
#include <imm.h>

class InstallSession;

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  FlutterWindow(const flutter::DartProject& project, const InstallSession& session);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Destroy outside the platform call stack. OnDestroy acknowledges success
  // before releasing the engine. A failed close can still restore the UI.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> desktop_;
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> finish_reply_;
  void QueueFinish();
  void PlaybackKeys(bool active);
  HIMC editor_context_ = nullptr;
  bool playback_keys_ = false;
  void Present(unsigned phase);
  void AwaitFrame();
  void RevealOnce(HWND hwnd);
  bool AwaitingPresentation() const;
  void RefreshVisible(HWND hwnd);
  void RestoreSurface(HWND hwnd);
  void FlushTrayRefresh();
  std::shared_ptr<HWND> frame_host_;
  ULONGLONG present_until_ = 0;
  ULONGLONG next_present_ = 0;
  ULONGLONG reveal_after_ = 0;
  unsigned phase_ = 0;
  unsigned presented_ = 0;
  unsigned attempts_ = 0;
  bool waiting_frame_ = false;
  bool first_raster_ = false;
  bool revealed_ = false;
  bool restoring_ = false;
  HWND session_window_ = nullptr;
  bool destroying_ = false;
  const InstallSession& session_;
  bool setup_pending_ = false;
  bool owns_close_ = false;
  bool start_maximized_ = false;
  bool closing_ = false;
  bool ending_ = false;
  bool confirmed_ = false;
  bool finish_queued_ = false;
  bool tray_refresh_pending_ = false;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
