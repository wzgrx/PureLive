#include "startup_surface_recovery.h"

#include <iostream>
#include <map>
#include <utility>
#include <vector>

namespace {

struct Harness {
  ULONGLONG now = 1000;
  bool visible = true;
  int width = 1280;
  int height = 720;
  int force_redraws = 0;
  int parent_refreshes = 0;
  int next_frame_arms = 0;
  int show_calls = 0;
  std::vector<std::pair<int, int>> child_resizes;
  std::map<UINT_PTR, UINT> active_timers;
  StartupSurfaceRecovery recovery;

  Harness()
      : recovery(StartupSurfaceRecovery::Callbacks{
            [this]() { return now; },
            [this]() { return visible; },
            [this](int* w, int* h) {
              *w = width;
              *h = height;
              return true;
            },
            [this](int w, int h) { child_resizes.emplace_back(w, h); },
            [this]() { ++parent_refreshes; },
            [this]() { ++force_redraws; },
            [this]() { ++next_frame_arms; },
            [this]() { ++show_calls; },
            [this](UINT_PTR id, UINT delay) { active_timers[id] = delay; },
            [this](UINT_PTR id) { active_timers.erase(id); },
        }) {}
};

bool Check(bool condition, const char* message) {
  if (!condition) {
    std::cerr << "FAILED: " << message << std::endl;
  }
  return condition;
}

bool TestHealthyStartupHasZeroResizeJiggle() {
  Harness h;
  h.recovery.OnLayoutReady();
  if (!Check(h.active_timers[StartupSurfaceRecovery::kCheckTimerId] ==
                 StartupSurfaceRecovery::kInitialLayoutCheckDelayMs,
             "layoutReady arms 300ms check")) {
    return false;
  }
  h.recovery.OnAppMounted(false);
  if (!Check(h.active_timers[StartupSurfaceRecovery::kCheckTimerId] ==
                 StartupSurfaceRecovery::kInitialContentCheckDelayMs,
             "splash=off appMounted arms 150ms check")) {
    return false;
  }
  h.recovery.OnFirstFrameRasterized();
  if (!Check(h.active_timers.empty(),
             "firstFrameRasterized stops check before contentReady")) {
    return false;
  }
  h.recovery.OnContentReady();
  if (!Check(h.active_timers[StartupSurfaceRecovery::kCheckTimerId] ==
                 StartupSurfaceRecovery::kInitialContentCheckDelayMs,
             "contentReady arms 150ms check for post-content frame")) {
    return false;
  }
  h.recovery.OnNativeFrame();
  return Check(h.child_resizes.empty(), "healthy start never resizes child") &&
         Check(h.parent_refreshes == 0, "healthy start never refreshes frame") &&
         Check(h.active_timers.empty(), "post-content frame stops all timers") &&
         Check(h.recovery.attempts() == 0, "healthy start uses zero attempts");
}

bool TestStaleNativeFrameDoesNotStopRecoveryWhenFirstFrameMissing() {
  Harness h;
  h.recovery.OnLayoutReady();
  h.recovery.OnAppMounted(false);
  // Simulate a stale pre-content native frame while Dart firstFrame=-.
  h.recovery.OnNativeFrame();
  h.recovery.OnContentReady();
  h.recovery.OnNativeFrame();

  // Recovery must STILL run because firstFrameRasterized never arrived.
  if (!Check(h.recovery.NeedsNudge(),
             "recovery remains needed when firstFrameRasterized is false")) {
    return false;
  }

  for (int cycle = 0; cycle < 3; ++cycle) {
    h.now += 150;
    h.recovery.OnCheckTimer();
    if (!Check(h.recovery.restore_pending(),
               "phase-1 marks restore_pending")) {
      return false;
    }
    if (!Check(h.active_timers[StartupSurfaceRecovery::kRestoreTimerId] ==
                   StartupSurfaceRecovery::kRestoreDelayMs,
               "phase-1 arms 50ms restore timer")) {
      return false;
    }
    if (!Check(h.child_resizes.back() == std::make_pair(1279, 720),
               "phase-1 shrinks child by 1px")) {
      return false;
    }
    // Separate message turn 50ms later restores live bounds + frame refresh.
    h.now += 50;
    h.recovery.OnRestoreTimer();
    if (!Check(!h.recovery.restore_pending(),
               "phase-2 clears restore_pending")) {
      return false;
    }
    if (!Check(h.child_resizes.back() == std::make_pair(1280, 720),
               "phase-2 restores exact live client size")) {
      return false;
    }
  }

  if (!Check(h.recovery.attempts() == 3,
             "recovery continues beyond 2 attempts when firstFrame=-") ||
      !Check(h.parent_refreshes == 3,
             "each phase-2 refreshes parent non-client/DWM frame")) {
    return false;
  }

  // Once Dart confirms firstFrameRasterized, recovery stops cleanly.
  h.recovery.OnFirstFrameRasterized();
  return Check(!h.recovery.NeedsNudge(), "settled after firstFrameRasterized") &&
         Check(h.active_timers.empty(), "timers cleared when settled");
}

bool TestRestoreAlwaysCompletesEvenIfSettledOrResizedDuringPhase1() {
  Harness h;
  h.recovery.OnLayoutReady();
  h.recovery.OnAppMounted(false);
  h.recovery.OnContentReady();

  h.now += 150;
  h.recovery.OnCheckTimer();
  if (!Check(h.child_resizes.size() == 1 &&
                 h.child_resizes.back() == std::make_pair(1279, 720),
             "phase-1 issued 1px shrink")) {
    return false;
  }

  // Both Dart first-frame and native frame arrive during the 50ms gap, AND the
  // user maximizes the window to 1920x1080!
  h.width = 1920;
  h.height = 1080;
  h.recovery.OnFirstFrameRasterized();
  h.recovery.OnNativeFrame();
  if (!Check(h.active_timers.count(StartupSurfaceRecovery::kRestoreTimerId) == 1,
             "restore timer is never cancelled while restore_pending")) {
    return false;
  }

  h.now += 50;
  h.recovery.OnRestoreTimer();
  return Check(h.child_resizes.size() == 2 &&
                   h.child_resizes.back() == std::make_pair(1920, 1080),
               "phase-2 restores live 1920x1080 size") &&
         Check(h.active_timers.empty(), "all timers stopped after restore");
}

bool TestErrorPageBeforeLayoutShowsWindow() {
  Harness h;
  h.recovery.OnNativeFrame();
  return Check(h.show_calls == 1,
               "pre-layout native frame still shows launch-failure window");
}

bool TestBoundedByAttemptsAndDeadline() {
  Harness h;
  h.recovery.OnLayoutReady();
  h.recovery.OnAppMounted(false);
  for (int i = 0; i < StartupSurfaceRecovery::kMaxAttempts + 3; ++i) {
    h.now += 650;
    h.recovery.OnCheckTimer();
    h.now += 50;
    h.recovery.OnRestoreTimer();
  }
  if (!Check(h.recovery.attempts() == StartupSurfaceRecovery::kMaxAttempts,
             "attempts are capped at kMaxAttempts")) {
    return false;
  }
  if (!Check(h.active_timers.empty(), "timers stop once attempts exhausted")) {
    return false;
  }

  // Deadline caps even if contentReady resets attempt counter.
  Harness h2;
  h2.recovery.OnLayoutReady();
  h2.now += StartupSurfaceRecovery::kDeadlineMs + 1000;
  h2.recovery.OnContentReady();
  h2.recovery.OnCheckTimer();
  return Check(h2.recovery.attempts() == 0,
               "past absolute deadline refuses new recovery cycles") &&
         Check(h2.active_timers.empty(),
               "past absolute deadline leaves no timers");
}

bool TestHiddenWindowSkipsWithoutConsumingBudget() {
  Harness h;
  h.visible = false;
  h.recovery.OnLayoutReady();
  h.recovery.OnAppMounted(false);
  h.now += 150;
  h.recovery.OnCheckTimer();
  return Check(h.recovery.attempts() == 0,
               "hidden/iconic window consumes zero attempts") &&
         Check(h.child_resizes.empty(), "hidden window is never resized");
}

}  // namespace

int main() {
  const bool ok =
      TestHealthyStartupHasZeroResizeJiggle() &&
      TestStaleNativeFrameDoesNotStopRecoveryWhenFirstFrameMissing() &&
      TestRestoreAlwaysCompletesEvenIfSettledOrResizedDuringPhase1() &&
      TestErrorPageBeforeLayoutShowsWindow() &&
      TestBoundedByAttemptsAndDeadline() &&
      TestHiddenWindowSkipsWithoutConsumingBudget();
  std::cout << "startup_surface_recovery_passed=" << ok << std::endl;
  return ok ? 0 : 1;
}
