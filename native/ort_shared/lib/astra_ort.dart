import 'dart:ffi';
import 'dart:io';

import 'package:onnxruntime_core/native.dart' as ort;

/// Share the runtime from Sherpa. Use the stable C API prefix available
/// in v17 without calling helpers bound to a newer native asset.
Pointer<ort.OrtApi> loadOrtApi() {
  final DynamicLibrary library;
  if (Platform.isAndroid || Platform.isLinux) {
    library = DynamicLibrary.open('libonnxruntime.so');
  } else if (Platform.isWindows) {
    final dll = File(Platform.resolvedExecutable).parent.uri.resolve('onnxruntime.dll');
    library = DynamicLibrary.open(dll.toFilePath());
  } else {
    throw UnsupportedError('Expected the Apple AI runtime override');
  }
  final base = ort.OrtBindings(library).OrtGetApiBase();
  if (base == nullptr) throw StateError('Missing ONNX API base');
  final api = base.ref.GetApi.asFunction<Pointer<ort.OrtApi> Function(int)>()(17);
  if (api == nullptr) throw UnsupportedError('ONNX Runtime 1.17 or newer required');
  return api;
}
