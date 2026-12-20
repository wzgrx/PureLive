import 'dart:ffi';
import 'dart:io';

import 'package:onnxruntime_core/native.dart' as ort;

/// The Apple speech framework does not promise an exported ONNX C API.
/// Only the Apple AI build includes a dedicated runtime native asset.
Pointer<ort.OrtApi> loadOrtApi() {
  if (!Platform.isIOS && !Platform.isMacOS) {
    throw UnsupportedError('Expected an Apple AI build');
  }
  return ort.ortApi();
}
