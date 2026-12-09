#ifndef RUNNER_STARTUP_SURFACE_RECOVERY_H_
#define RUNNER_STARTUP_SURFACE_RECOVERY_H_

#include <windows.h>

#include <functional>

// Coordinates bounded Windows startup surface recovery across the native
// Flutter embedder, Dart first-frame rasterization, and first-content signals.
//
// When a top-level HWND undergoes rapid style/geometry changes (e.g.
// TitleBarStyle.hidden + move to a secondary monitor + maximize + show) while
// splash is off, Flutter's ANGLE/D3D swapchain can wedge with firstFrame=- or
// strand the first content frame.
//
// Recovery uses a timer-separated two-phase child resize (width - 1 -> 50ms ->
// live width) followed by SWP_FRAMECHANGED + RedrawWindow + DwmFlush +
// ForceRedraw so FlutterWindowsView processes a real surface resize rather than
// coalescing two back-to-back SetWindowPos calls into a no-op.
class StartupSurfaceRecovery {
 public:
  static constexpr UINT_PTR kCheckTimerId = 0x504C;
  static constexpr UINT_PTR kRestoreTimerId = 0x504D;
  static constexpr UINT kInitialContentCheckDelayMs = 150;
  static constexpr UINT kInitialLayoutCheckDelayMs = 300;
  static constexpr UINT kRetryIntervalMs = 650;
  static constexpr UINT kRestoreDelayMs = 50;
  static constexpr int kMaxAttempts = 6;
  static constexpr ULONGLONG kDeadlineMs = 30000;

  struct Callbacks {
    std::function<ULONGLONG()> now_ms;
    std::function<bool()> is_visible;
    std::function<bool(int* width, int* height)> get_client_size;
    std::function<void(int width, int height)> resize_child;
    std::function<void()> refresh_parent_frame;
    std::function<void()> force_redraw;
    std::function<void()> arm_next_frame;
    std::function<void()> show_window;
    std::function<void(UINT_PTR timer_id, UINT delay_ms)> set_timer;
    std::function<void(UINT_PTR timer_id)> kill_timer;
  };

  explicit StartupSurfaceRecovery(Callbacks callbacks);
  ~StartupSurfaceRecovery() = default;

  StartupSurfaceRecovery(const StartupSurfaceRecovery&) = delete;
  StartupSurfaceRecovery& operator=(const StartupSurfaceRecovery&) = delete;

  // Dart finished configuring native window style/position/maximize/show.
  void OnLayoutReady();

  // Dart invoked runApp() and mounted the root widget tree.
  void OnAppMounted(bool splash_enabled);

  // Dart's WidgetsBinding.instance.waitUntilFirstFrameRasterized completed.
  void OnFirstFrameRasterized();

  // Dart's first home tab content became available.
  void OnContentReady();

  // Native engine SetNextFrameCallback posted a presented frame notification.
  void OnNativeFrame();

  // Periodic recovery check timer (kCheckTimerId).
  void OnCheckTimer();

  // Phase-2 restore timer (kRestoreTimerId), 50ms after Phase-1 resize.
  void OnRestoreTimer();

  // Stops all timers and ignores further events during window teardown.
  void Dispose();

  bool layout_ready() const { return layout_ready_; }
  bool app_mounted() const { return app_mounted_; }
  bool content_ready() const { return content_ready_; }
  bool first_frame_rasterized() const { return first_frame_rasterized_; }
  bool post_content_frame_seen() const { return post_content_frame_seen_; }
  bool restore_pending() const { return restore_pending_; }
  int attempts() const { return attempts_; }
  bool NeedsNudge() const;

 private:
  void EnsureDeadline();
  bool IsPastDeadline() const;
  void ScheduleCheck(UINT delay_ms);
  void StopCheckTimer();

  Callbacks callbacks_;
  bool disposed_ = false;
  bool layout_ready_ = false;
  bool app_mounted_ = false;
  bool splash_enabled_ = false;
  bool content_ready_ = false;
  bool startup_frame_seen_ = false;
  bool post_layout_frame_seen_ = false;
  bool post_content_frame_seen_ = false;
  bool first_frame_rasterized_ = false;
  bool check_timer_active_ = false;
  bool restore_pending_ = false;
  int attempts_ = 0;
  ULONGLONG deadline_ms_ = 0;
};

#endif  // RUNNER_STARTUP_SURFACE_RECOVERY_H_
