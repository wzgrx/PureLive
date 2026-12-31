import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
