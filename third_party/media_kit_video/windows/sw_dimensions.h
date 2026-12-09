#ifndef SW_DIMENSIONS_H_
#define SW_DIMENSIONS_H_

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <utility>

namespace media_kit_windows {

// Clamps source video dimensions into [1..max_width] x [1..max_height] while
// preserving aspect ratio without integer-division truncation to zero (which
// previously collapsed portrait or ultrawide streams to 0px in S/W mode).
inline std::pair<int64_t, int64_t> ClampSoftwareVideoDimensions(
    int64_t width,
    int64_t height,
    int64_t max_width = 1920,
    int64_t max_height = 1080) {
  if (width < 1 || height < 1 || max_width < 1 || max_height < 1) {
    return {0, 0};
  }
  if (width <= max_width && height <= max_height) {
    return {width, height};
  }
  const double scale_w =
      static_cast<double>(max_width) / static_cast<double>(width);
  const double scale_h =
      static_cast<double>(max_height) / static_cast<double>(height);
  const double scale = (std::min)(scale_w, scale_h);
  const int64_t clamped_w = std::clamp<int64_t>(
      static_cast<int64_t>(std::llround(static_cast<double>(width) * scale)), 1,
      max_width);
  const int64_t clamped_h = std::clamp<int64_t>(
      static_cast<int64_t>(std::llround(static_cast<double>(height) * scale)),
      1, max_height);
  return {clamped_w, clamped_h};
}

}  // namespace media_kit_windows

#endif  // SW_DIMENSIONS_H_
