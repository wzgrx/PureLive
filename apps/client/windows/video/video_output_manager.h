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

enum class ViewFit { Contain, Cover, Width, Height };
struct VideoViewport {
  int64_t width;
  int64_t height;
  ViewFit fit;
};

struct VideoOutputConfiguration {
  std::optional<VideoViewport> viewport;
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
  void Dispose(int64_t handle, std::function<void()> complete);
  bool Current(int64_t handle, int64_t id);
  void SetViewport(int64_t handle, std::optional<VideoViewport> viewport);
  void SetSize(int64_t handle, std::optional<int64_t> width,
               std::optional<int64_t> height);

 private:
  std::mutex current_mutex_;
  std::unordered_map<int64_t, int64_t> ids_;
  flutter::PluginRegistrarWindows* owner_;
  std::unique_ptr<ThreadPool> worker_;
  std::unordered_map<int64_t, std::shared_ptr<AstraVideo>> videos_;
};
