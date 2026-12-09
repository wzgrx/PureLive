#include "normal_close_barrier.h"
#include <atomic>
#include <utility>
namespace { std::atomic<int64_t> next_generation{0}; }
NormalCloseBarrier::NormalCloseBarrier(HWND window, Requested requested, Destroy destroy)
    : window_(window), thread_(GetCurrentThreadId()),
      generation_(++next_generation), requested_(std::move(requested)),
      destroy_(std::move(destroy)) {}
NormalCloseBarrier::~NormalCloseBarrier() { Invalidate(); }
UINT NormalCloseBarrier::ApprovedMessage() {
  static const UINT value = RegisterWindowMessageW(L"PureLive.NormalClose.Approved.v1");
  return value;
}
bool NormalCloseBarrier::OnThread() const { return thread_ == GetCurrentThreadId(); }
bool NormalCloseBarrier::Current(Token token) const {
  return OnThread() && window_ && IsWindow(window_) && ready_ &&
      token.generation == generation_ && token.ticket > 0 && token.ticket == pending_;
}
bool NormalCloseBarrier::Ready(int64_t generation) {
  if (!OnThread() || !window_ || !IsWindow(window_) || generation != generation_) return false;
  ready_ = true; return true;
}
NormalCloseBarrier::Token NormalCloseBarrier::Reserve(int64_t generation) {
  if (!OnThread() || !window_ || !IsWindow(window_) || !ready_ || generation != generation_) return {};
  if (pending_ == 0) pending_ = ++sequence_;
  return {generation_, pending_};
}
bool NormalCloseBarrier::Release(Token token) {
  if (!Current(token) || queued_) return false;
  pending_ = 0; return true;
}
bool NormalCloseBarrier::Approve(Token token, Failed failed) {
  if (!Current(token) || queued_) return false;
  queued_ = true; failed_ = std::move(failed);
  if (!PostMessageW(window_, ApprovedMessage(),
                    static_cast<WPARAM>(generation_), static_cast<LPARAM>(pending_))) {
    queued_ = false;
    auto callback = std::move(failed_);
    if (callback) callback(GetLastError());
  }
  return true;
}
bool NormalCloseBarrier::Handle(HWND window, UINT message, WPARAM wp, LPARAM lp) {
  if (!OnThread() || !window_ || window != window_) return false;
  if (message == WM_NCDESTROY || message == WM_DESTROY) { Invalidate(); return false; }
  if (message == ApprovedMessage()) {
    Token token{static_cast<int64_t>(wp), static_cast<int64_t>(lp)};
    if (!queued_ || !Current(token)) return true;
    // Take callbacks out of the object before DestroyWindow can invalidate it.
    auto destroy = destroy_;
    auto failed = std::move(failed_);
    const HWND target = window_;
    queued_ = false; pending_ = 0;
    const bool destroyed = destroy && destroy();
    if (!destroyed && IsWindow(target) && failed) failed(GetLastError());
    return true;
  }
  if (ready_ && (message == WM_CLOSE ||
      (message == WM_SYSCOMMAND && (wp & 0xfff0) == SC_CLOSE))) {
    if (pending_ == 0) {
      const auto token = Reserve(generation_);
      if (token.ticket && requested_) requested_(token);
    }
    return true;
  }
  return false;
}
void NormalCloseBarrier::Invalidate() {
  window_ = nullptr; ready_ = false; pending_ = 0; queued_ = false;
  failed_ = {}; requested_ = {}; destroy_ = {};
}
