#include "startup_surface_recovery.h"

#include <utility>

StartupSurfaceRecovery::StartupSurfaceRecovery(Callbacks callbacks)
    : callbacks_(std::move(callbacks)) {}

bool StartupSurfaceRecovery::NeedsNudge() const {
  if (!first_frame_rasterized_) {
    return true;
  }
  if (content_ready_ && !post_content_frame_seen_) {
    return true;
  }
  return false;
}

void StartupSurfaceRecovery::OnLayoutReady() {
  if (disposed_ || layout_ready_) return;
  layout_ready_ = true;
  post_layout_frame_seen_ = false;
  EnsureDeadline();
  if (callbacks_.arm_next_frame) callbacks_.arm_next_frame();
  if (NeedsNudge()) {
    attempts_ = 0;
    ScheduleCheck(kInitialLayoutCheckDelayMs);
  }
}

void StartupSurfaceRecovery::OnAppMounted(bool splash_enabled) {
  if (disposed_ || app_mounted_) return;
  app_mounted_ = true;
  splash_enabled_ = splash_enabled;
  EnsureDeadline();
  if (callbacks_.arm_next_frame) callbacks_.arm_next_frame();
  if (callbacks_.force_redraw) callbacks_.force_redraw();
  if (NeedsNudge()) {
    ScheduleCheck(splash_enabled_ ? kInitialLayoutCheckDelayMs
                                  : kInitialContentCheckDelayMs);
  }
}

void StartupSurfaceRecovery::OnFirstFrameRasterized() {
  if (disposed_ || first_frame_rasterized_) return;
  first_frame_rasterized_ = true;
  // Never cancel kRestoreTimerId here: if Phase-1 already shrank the child by
  // 1px, Phase-2 must still restore the exact live client dimensions.
  if (!NeedsNudge()) {
    StopCheckTimer();
  }
}

void StartupSurfaceRecovery::OnContentReady() {
  if (disposed_ || content_ready_) return;
  content_ready_ = true;
  post_content_frame_seen_ = false;
  EnsureDeadline();
  // Re-arm SetNextFrameCallback so recovery observes a frame painted *after*
  // content arrived rather than a stale pre-content or skeleton frame.
  if (callbacks_.arm_next_frame) callbacks_.arm_next_frame();
  if (callbacks_.force_redraw) callbacks_.force_redraw();
  attempts_ = 0;
  ScheduleCheck(kInitialContentCheckDelayMs);
}

void StartupSurfaceRecovery::OnNativeFrame() {
  if (disposed_) return;
  startup_frame_seen_ = true;
  if (layout_ready_) {
    post_layout_frame_seen_ = true;
  }
  if (content_ready_) {
    post_content_frame_seen_ = true;
  }
  // The Dart shell owns normal show/focus/maximize. A preparation failure
  // still needs to show its error page before the shell has been started.
  if (!layout_ready_ && callbacks_.show_window) {
    callbacks_.show_window();
  }
  if (!NeedsNudge()) {
    StopCheckTimer();
  } else if (!check_timer_active_ && !restore_pending_) {
    EnsureDeadline();
    ScheduleCheck(kInitialLayoutCheckDelayMs);
  }
}

void StartupSurfaceRecovery::OnCheckTimer() {
  if (disposed_) return;
  if (restore_pending_) return;
  if (!NeedsNudge()) {
    StopCheckTimer();
    return;
  }
  EnsureDeadline();
  if (attempts_ >= kMaxAttempts || IsPastDeadline()) {
    StopCheckTimer();
    return;
  }
  if (callbacks_.is_visible && !callbacks_.is_visible()) {
    return;
  }
  int width = 0;
  int height = 0;
  if (!callbacks_.get_client_size || !callbacks_.get_client_size(&width, &height)) {
    return;
  }
  if (width < 2 || height < 2) {
    return;
  }

  // Phase 1: issue a real 1px child resize and force a redraw so
  // FlutterWindowsView commits a distinct surface size instead of coalescing a
  // synchronous width-1/width pair into a no-op.
  ++attempts_;
  restore_pending_ = true;
  if (callbacks_.resize_child) callbacks_.resize_child(width - 1, height);
  if (callbacks_.force_redraw) callbacks_.force_redraw();
  if (callbacks_.set_timer) {
    callbacks_.set_timer(kRestoreTimerId, kRestoreDelayMs);
  }
  // Keep retry cadence bounded for subsequent attempts if still stalled.
  if (attempts_ < kMaxAttempts && !IsPastDeadline()) {
    ScheduleCheck(kRetryIntervalMs);
  } else {
    StopCheckTimer();
  }
}

void StartupSurfaceRecovery::OnRestoreTimer() {
  if (callbacks_.kill_timer) callbacks_.kill_timer(kRestoreTimerId);
  if (disposed_ || !restore_pending_) return;
  restore_pending_ = false;

  // Phase 2: always restore the exact live client bounds (even if
  // firstFrameRasterized or the deadline arrived during the 50ms window), then
  // flush parent non-client hit-testing/frame state and DWM composition.
  int width = 0;
  int height = 0;
  if (callbacks_.get_client_size && callbacks_.get_client_size(&width, &height) &&
      width >= 1 && height >= 1) {
    if (callbacks_.resize_child) callbacks_.resize_child(width, height);
  }
  if (callbacks_.refresh_parent_frame) callbacks_.refresh_parent_frame();
  if (callbacks_.arm_next_frame && NeedsNudge()) callbacks_.arm_next_frame();
  if (callbacks_.force_redraw) callbacks_.force_redraw();

  if (!NeedsNudge() || attempts_ >= kMaxAttempts || IsPastDeadline()) {
    StopCheckTimer();
  }
}

void StartupSurfaceRecovery::Dispose() {
  if (disposed_) return;
  disposed_ = true;
  restore_pending_ = false;
  check_timer_active_ = false;
  if (callbacks_.kill_timer) {
    callbacks_.kill_timer(kCheckTimerId);
    callbacks_.kill_timer(kRestoreTimerId);
  }
}

void StartupSurfaceRecovery::EnsureDeadline() {
  if (deadline_ms_ != 0) return;
  const ULONGLONG now = callbacks_.now_ms ? callbacks_.now_ms() : 0;
  deadline_ms_ = now + kDeadlineMs;
}

bool StartupSurfaceRecovery::IsPastDeadline() const {
  if (deadline_ms_ == 0) return false;
  const ULONGLONG now = callbacks_.now_ms ? callbacks_.now_ms() : 0;
  return now >= deadline_ms_;
}

void StartupSurfaceRecovery::ScheduleCheck(UINT delay_ms) {
  if (disposed_ || IsPastDeadline() || attempts_ >= kMaxAttempts) {
    StopCheckTimer();
    return;
  }
  check_timer_active_ = true;
  if (callbacks_.set_timer) {
    callbacks_.set_timer(kCheckTimerId, delay_ms);
  }
}

void StartupSurfaceRecovery::StopCheckTimer() {
  if (!check_timer_active_) return;
  check_timer_active_ = false;
  if (callbacks_.kill_timer) {
    callbacks_.kill_timer(kCheckTimerId);
  }
}
