#pragma once

#ifdef _DEBUG
#include <windows.h>

#include <string>

// media_kit 1.2.6 keeps hot-restart state in a file keyed only by PID.
// Windows reuses PIDs. Reset it once in wWinMain, never on a Dart restart.
class DebugMediaSession final {
 public:
  DebugMediaSession() {
    std::wstring directory(32768, L'\0');
    const DWORD size = ::GetTempPathW(static_cast<DWORD>(directory.size()),
                                      directory.data());
    if (!size || size >= directory.size()) return;
    directory.resize(size);
    marker_ = directory + L"com.alexmercerind.media_kit.NativeReferenceHolder." +
              std::to_wstring(::GetCurrentProcessId());
    ready_ = RemoveMarker();
  }

  DebugMediaSession(const DebugMediaSession&) = delete;
  DebugMediaSession& operator=(const DebugMediaSession&) = delete;

  ~DebugMediaSession() {
    if (ready_) RemoveMarker();
  }

  bool ready() const { return ready_; }

 private:
  bool RemoveMarker() const {
    return ::DeleteFileW(marker_.c_str()) ||
           ::GetLastError() == ERROR_FILE_NOT_FOUND;
  }

  std::wstring marker_;
  bool ready_ = false;
};
#endif
