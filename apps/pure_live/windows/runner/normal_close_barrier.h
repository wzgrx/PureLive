#ifndef RUNNER_NORMAL_CLOSE_BARRIER_H_
#define RUNNER_NORMAL_CLOSE_BARRIER_H_
#include <windows.h>
#include <cstdint>
#include <functional>

// One app-owned HWND's normal close handoff. System-required termination is
// deliberately not vetoed here. Every operation runs on the HWND UI thread.
class NormalCloseBarrier {
 public:
  struct Token { int64_t generation = 0; int64_t ticket = 0; };
  using Requested = std::function<void(Token)>;
  using Destroy = std::function<bool()>;
  using Failed = std::function<void(DWORD)>;
  NormalCloseBarrier(HWND window, Requested requested, Destroy destroy);
  ~NormalCloseBarrier();
  int64_t generation() const { return generation_; }
  bool Ready(int64_t generation);
  Token Reserve(int64_t generation);
  bool Release(Token token);
  bool Approve(Token token, Failed failed);
  bool Handle(HWND window, UINT message, WPARAM wp, LPARAM lp);
  void Invalidate();
  static UINT ApprovedMessage();
 private:
  bool Current(Token token) const;
  bool OnThread() const;
  HWND window_;
  DWORD thread_;
  int64_t generation_;
  int64_t sequence_ = 0;
  int64_t pending_ = 0;
  bool ready_ = false;
  bool queued_ = false;
  Requested requested_;
  Destroy destroy_;
  Failed failed_;
};
#endif
