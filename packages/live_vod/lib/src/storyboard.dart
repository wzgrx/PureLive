import 'package:meta/meta.dart';

/// One server-provided thumbnail cell, never a cover or a decoded video frame.
@immutable
final class VodStoryboardFrame {
  /// A cell in [image] at an actual offered [position].
  const new({
    required this.image,
    required this.position,
    required this.column,
    required this.row,
    required this.columns,
    required this.rows,
    required this.width,
    required this.height,
    this.headers = const {},
  });

  /// The original public sprite URL.
  final String image;

  /// Actual snapshot clock, which need not equal the requested seek target.
  final Duration position;

  /// Zero-based horizontal cell.
  final int column;

  /// Zero-based vertical cell.
  final int row;

  /// Cells across this sprite.
  final int columns;

  /// Cells down this sprite.
  final int rows;

  /// Original cell width in pixels.
  final int width;

  /// Original cell height in pixels.
  final int height;

  /// Public request context only, with no account cookie or authorization.
  final Map<String, String> headers;
}

/// A bounded timeline and geometry of actual platform-generated sprite sheets.
///
/// No media decoder or playback session is created. Metadata is transient and
/// belongs to a single recording part; callers must fence identity changes.
@immutable
final class VodStoryboard {
  /// Validates supplied geometry and retains bounded immutable index snapshots.
  new({
    required List<Duration> positions,
    required List<String> images,
    required this.columns,
    required this.rows,
    required this.width,
    required this.height,
    Map<String, String> headers = const {},
  }) : positions = _boundedSnapshot(positions, 20000),
       images = _boundedSnapshot(images, 128),
       headers = _publicHeaders(headers) {
    if (columns < 1 ||
        columns > 50 ||
        rows < 1 ||
        rows > 50 ||
        width < 1 ||
        width > 1024 ||
        height < 1 ||
        height > 1024 ||
        columns * width > 8192 ||
        rows * height > 8192 ||
        columns * width * rows * height > 16 * 1024 * 1024 ||
        images.isEmpty ||
        images.length > 128 ||
        positions.isEmpty ||
        positions.length > 20000 ||
        positions.length > images.length * columns * rows) {
      throw const FormatException('Invalid storyboard bounds');
    }
    Duration? previous;
    for (final position in positions) {
      if (position.isNegative || position > const Duration(days: 7) || previous != null && position < previous) {
        throw const FormatException('Invalid storyboard clock');
      }
      previous = position;
    }
    for (final image in images) {
      final uri = Uri.tryParse(image);
      if (image.length > 4096 ||
          uri == null ||
          !const ['https', 'http'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment) {
        throw const FormatException('Invalid storyboard image');
      }
    }
    for (final entry in headers.entries) {
      if (!const ['user-agent', 'referer', 'origin', 'accept'].contains(entry.key.toLowerCase()) ||
          entry.value.length > 2048 ||
          entry.value.contains(RegExp(r'[\r\n]'))) {
        throw const FormatException('Non-public storyboard image context');
      }
    }
  }

  /// Nondecreasing actual snapshot clocks, in part-relative time.
  final List<Duration> positions;

  /// Public sprite sheets in chronological order.
  final List<String> images;

  /// Number of columns in each sheet.
  final int columns;

  /// Number of rows in each sheet.
  final int rows;

  /// Original width of one cell.
  final int width;

  /// Original height of one cell.
  final int height;

  /// Read-only public image headers; never login credentials.
  final Map<String, String> headers;

  /// The last official snapshot not later than [target].
  ///
  /// A target before the first snapshot has no image; no future frame is
  /// substituted and no cover is invented when indexing is unavailable.
  VodStoryboardFrame? frameAt(Duration target) {
    if (target < positions.first) return null;
    var low = 0;
    var high = positions.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (positions[middle] <= target) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    final index = low - 1;
    final perImage = columns * rows;
    final within = index % perImage;
    return VodStoryboardFrame(
      image: images[index ~/ perImage],
      position: positions[index],
      column: within % columns,
      row: within ~/ columns,
      columns: columns,
      rows: rows,
      width: width,
      height: height,
      headers: headers,
    );
  }
}

List<T> _boundedSnapshot<T>(List<T> values, int limit) {
  if (values.isEmpty || values.length > limit) throw const FormatException('Invalid storyboard index bounds');
  return List.unmodifiable(values);
}

Map<String, String> _publicHeaders(Map<String, String> values) {
  if (values.length > 8) throw const FormatException('Excessive storyboard image context');
  for (final entry in values.entries) {
    if (!const ['user-agent', 'referer', 'origin', 'accept'].contains(entry.key.toLowerCase()) ||
        entry.value.length > 2048 ||
        entry.value.contains(RegExp(r'[\r\n]'))) {
      throw const FormatException('Non-public storyboard image context');
    }
  }
  return Map.unmodifiable(values);
}
