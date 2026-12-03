import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_player/live_player.dart';
import 'package:pure_live/i18n/i18n.dart';

/// The existing native save dialog writes PNG bytes and returns null on cancel.
typedef VideoFrameSaver = Future<Uri?> Function(Uint8List bytes, {required String fileName});

/// Injectable save boundary; normal applications use the real platform picker.
final videoFrameSaverProvider = Provider<VideoFrameSaver>((ref) => saveVideoFrameWithPicker);

/// Uses the same complete-URI/cancel-safe FilePicker contract as journal export.
Future<Uri?> saveVideoFrameWithPicker(Uint8List bytes, {required String fileName}) => FilePicker.saveFile(
  fileName: fileName,
  bytes: bytes,
  mimeType: 'image/png',
  dialogTitle: i18n('video_frame_capture'),
);

/// Outcomes carry no source URLs, account metadata or raw native exceptions.
enum VideoFrameExportStatus {
  /// The native save dialog wrote the selected destination.
  saved,

  /// The user canceled, or the original room no longer owns the request.
  cancelled,

  /// No current supported native frame could be obtained.
  unavailable,

  /// Capture or file writing failed without exposing native exception text.
  failed,

  /// An earlier capture/save still owns the single user-command slot.
  busy,
}

/// The explicit user-selected output, only for a successful real save operation.
final class VideoFrameExportResult {
  /// Creates a result; only saved results carry a destination.
  const new(this.status, [this.destination]);

  /// What actually completed.
  final VideoFrameExportStatus status;

  /// Full file/content URI returned by the native picker.
  final Uri? destination;
}

/// One controller-owned command remains single-flight across menu reopenings.
final class VideoFrameExportAction {
  bool _running = false;

  /// Captures the original video and asks the user once where to save it.
  Future<VideoFrameExportResult> run({
    required PlaybackSession session,
    required VideoFrameSaver save,
    required bool Function() current,
    DateTime? now,
  }) async {
    if (_running) return const VideoFrameExportResult(VideoFrameExportStatus.busy);
    if (!current()) return const VideoFrameExportResult(VideoFrameExportStatus.cancelled);
    _running = true;
    try {
      final frame = await session.captureVideoFrame();
      if (!current()) return const VideoFrameExportResult(VideoFrameExportStatus.cancelled);
      if (frame == null) return const VideoFrameExportResult(VideoFrameExportStatus.unavailable);
      final stamp = (now ?? DateTime.now()).toUtc().microsecondsSinceEpoch;
      final uri = await save(frame.pngBytes, fileName: 'purelive-frame-$stamp.png');
      return uri == null
          ? const VideoFrameExportResult(VideoFrameExportStatus.cancelled)
          : VideoFrameExportResult(VideoFrameExportStatus.saved, uri);
    } on Object {
      return const VideoFrameExportResult(VideoFrameExportStatus.failed);
    } finally {
      _running = false;
    }
  }
}
