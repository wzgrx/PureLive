#pragma once

#include <windows.h>
#include <string>

// Every process using the same installed executable holds a reference to
// "running" until it exits. Unrelated editions and portable copies use a
// different file identity. The helper has no process termination rights.
class InstallSession {
 public:
  InstallSession();
  InstallSession(const InstallSession&) = delete;
  InstallSession& operator=(const InstallSession&) = delete;
  ~InstallSession();

  bool Join();
  int RequestExit();
  bool ExitRequested() const;
  bool ReadMessage(MSG* message, HWND window);
  static constexpr UINT kExit = WM_APP + 0x353;

 private:
  std::wstring key_;
  HANDLE running_ = nullptr;
  HANDLE request_ = nullptr;
  HANDLE gate_ = nullptr;
  bool delivered_ = false;
};
