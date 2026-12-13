#pragma once

#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <mutex>
#include <cstdint>
#include <functional>
#include <memory>
#include <optional>
#include <unordered_map>

class ThreadPool;
class AstraVideo;

struct VideoOutputConfiguration {
  std::optional<int64_t> width;
  std::optional<int64_t> height;
  bool enable_hardware_acceleration = true;
};

// Matches the platform channel interface of media_kit_video 2.0.1.
class VideoOutputManager {
 public:
  using Changed = std::function<void(int64_t, int64_t, int64_t)>;
  explicit VideoOutputManager(flutter::PluginRegistrarWindows* registrar);
  ~VideoOutputManager();
  void Create(int64_t handle, VideoOutputConfiguration config, Changed update);
  void Dispose(int64_t handle);
  bool Current(int64_t handle, int64_t id);
  void SetSize(int64_t handle, std::optional<int64_t> width,
               std::optional<int64_t> height);

 private:
  std::mutex current_mutex_;
  std::unordered_map<int64_t, int64_t> ids_;
  flutter::TextureRegistrar* registrar_;
  std::unique_ptr<ThreadPool> worker_;
  std::unordered_map<int64_t, std::shared_ptr<AstraVideo>> videos_;
};
