#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <cstdio>

#include "debug_media_session.h"
#include "flutter_window.h"
#include "utils.h"
#include "install_session.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  InstallSession session;
  auto arguments = GetCommandLineArguments();
  if (arguments.size() == 1 && arguments.front() == "--close-astra-for-setup") {
    return session.RequestExit();
  }
  if (!session.Join()) return EXIT_FAILURE;
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

#ifdef _DEBUG
  DebugMediaSession media;
  if (!media.ready()) {
    std::fputs("Astra: failed to reset media_kit debug state in TEMP.\n", stderr);
    return EXIT_FAILURE;
  }
#endif

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(arguments));

  FlutterWindow window(project, session);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"PureLive Astra", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (session.ReadMessage(&msg, window.GetHandle())) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
