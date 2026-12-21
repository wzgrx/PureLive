#include "install_session.h"
#include <vector>

InstallSession::InstallSession() {
  std::vector<wchar_t> path(32768);
  const DWORD size = ::GetModuleFileNameW(nullptr, path.data(), 32768);
  if (size == 0 || size >= 32768) return;
  HANDLE exe = ::CreateFileW(path.data(), FILE_READ_ATTRIBUTES,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
      nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (exe == INVALID_HANDLE_VALUE) return;
  BY_HANDLE_FILE_INFORMATION info{};
  const bool read = ::GetFileInformationByHandle(exe, &info) != FALSE;
  ::CloseHandle(exe);
  if (!read || (info.nFileIndexHigh == 0 && info.nFileIndexLow == 0)) return;
  key_ = L"Local\\PureLive.Astra." + std::to_wstring(info.dwVolumeSerialNumber)
       + L"." + std::to_wstring(info.nFileIndexHigh)
       + L"." + std::to_wstring(info.nFileIndexLow);
  gate_ = ::CreateMutexW(nullptr, FALSE, (key_ + L".setup").c_str());
  request_ = ::CreateEventW(nullptr, TRUE, FALSE, (key_ + L".request").c_str());
}

InstallSession::~InstallSession() {
  if (gate_) ::CloseHandle(gate_);
  if (request_) ::CloseHandle(request_);
  if (running_) ::CloseHandle(running_);
}

bool InstallSession::Join() {
  // Lack of file IDs on a removable filesystem is not a launch failure.
  // An installer in that case will decline to proceed.
  if (!request_) return true;
  running_ = ::CreateEventW(nullptr, TRUE, FALSE, (key_ + L".running").c_str());
  if (!running_) return false;
  return !ExitRequested();
}

// Every client keeps the broadcast event alive. The helper alone keeps
// the lease alive. A second client cleaning up an abandoned broadcast must
// never be mistaken for the installer.
bool InstallSession::ExitRequested() const {
  if (!request_ || !gate_ || ::WaitForSingleObject(request_, 0) != WAIT_OBJECT_0) return false;
  HANDLE lease = ::OpenEventW(SYNCHRONIZE, FALSE, (key_ + L".lease").c_str());
  if (lease) {
    ::CloseHandle(lease);
    return ::WaitForSingleObject(request_, 0) == WAIT_OBJECT_0;
  }
  // Serialize cleanup with the next helper, without blocking the UI thread.
  const DWORD state = ::WaitForSingleObject(gate_, 0);
  if (state == WAIT_OBJECT_0 || state == WAIT_ABANDONED) {
    ::ResetEvent(request_);
    ::ReleaseMutex(gate_);
  }
  return false;
}

int InstallSession::RequestExit() {
  if (!request_ || !gate_) return 1;
  const DWORD state = ::WaitForSingleObject(gate_, 0);
  if (state != WAIT_OBJECT_0 && state != WAIT_ABANDONED) return 1;
  int result = 1;
  HANDLE lease = ::CreateEventW(nullptr, TRUE, FALSE, (key_ + L".lease").c_str());
  if (lease && ::SetEvent(request_)) {
    const auto until = ::GetTickCount64() + 30000;
    const auto running = key_ + L".running";
    while (::GetTickCount64() < until) {
      HANDLE probe = ::OpenEventW(SYNCHRONIZE, FALSE, running.c_str());
      if (!probe) {
        if (::GetLastError() == ERROR_FILE_NOT_FOUND) result = 42;
        break;
      }
      ::CloseHandle(probe);
      ::Sleep(125);
    }
    ::ResetEvent(request_);
  }
  if (lease) ::CloseHandle(lease);
  ::ReleaseMutex(gate_);
  return result;
}

bool InstallSession::ReadMessage(MSG* message, HWND window) {
  if (!request_ || !gate_) return ::GetMessageW(message, nullptr, 0, 0) > 0;
  for (;;) {
    if (delivered_ && ::WaitForSingleObject(request_, 0) == WAIT_TIMEOUT) {
      delivered_ = false;
    }
    const DWORD count = delivered_ ? 0 : 1;
    const DWORD state = ::MsgWaitForMultipleObjectsEx(count, &request_,
        delivered_ ? 250 : INFINITE, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
    if (state == WAIT_FAILED) return false;
    if (state == WAIT_TIMEOUT && delivered_) {
      delivered_ = ExitRequested();
      continue;
    }
    if (!delivered_ && state == WAIT_OBJECT_0) {
      delivered_ = true;
      if (ExitRequested()) ::PostMessageW(window, kExit, 0, 0);
      continue;
    }
    if (::PeekMessageW(message, nullptr, 0, 0, PM_REMOVE)) {
      return message->message != WM_QUIT;
    }
  }
}
