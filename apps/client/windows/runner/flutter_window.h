#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "win32_window.h"
#include <imm.h>

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Close decisions belong to this HWND. Posting the final destroy after
  // the method result avoids invalidating a reply on its own call stack.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> desktop_;
  void PlaybackKeys(bool active);
  HIMC editor_context_ = nullptr;
  bool playback_keys_ = false;
  void Present(unsigned phase);
  void RefreshVisible(HWND hwnd);
  ULONGLONG present_until_ = 0;
  ULONGLONG next_present_ = 0;
  unsigned phase_ = 0;
  unsigned attempts_ = 0;
  bool setup_pending_ = false;
  bool owns_close_ = false;
  bool start_maximized_ = false;
  bool closing_ = false;
  bool ending_ = false;
  bool confirmed_ = false;
  bool finish_requested_ = false;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
