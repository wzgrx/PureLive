#pragma once

#include <flutter/plugin_registrar_windows.h>

// Entry point used by the media_kit_video C registrar.
namespace media_kit_video {
class MediaKitVideoPlugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);
};
}  // namespace media_kit_video
