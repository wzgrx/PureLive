part of 'astra_speech.dart';

typedef _Status = Pointer<ort.OrtStatus>;
typedef _Options = Pointer<ort.OrtSessionOptions>;
typedef _Session = Pointer<ort.OrtSession>;
typedef _Value = Pointer<ort.OrtValue>;
typedef _Shape = Pointer<ort.OrtTensorTypeAndShapeInfo>;
typedef _Memory = Pointer<ort.OrtMemoryInfo>;
typedef _Environment = Pointer<ort.OrtEnv>;
typedef _Allocator = Pointer<ort.OrtAllocator>;
typedef _Name = Pointer<Char>;

/// Per-isolate, CPU only. Use the same typed API fields for both loaders.
/// The application supplies verified file paths. Never log model inputs,
/// output text, filesystem paths or native failure strings.
final class _MarianOrt {
  final ort.OrtApi api = loadOrtApi().ref;
  _Environment _env = nullptr;
  _Memory memory = nullptr;
  _Session encoder = nullptr;
  _Session decoder = nullptr;
  late final Set<String> encoderNames, decoderNames;

  void check(_Status status) {
    if (status == nullptr) return;
    final code = api.GetErrorCode.asFunction<int Function(_Status)>()(status);
    api.ReleaseStatus.asFunction<void Function(_Status)>()(status);
    throw StateError('ONNX status $code');
  }

  void load(Map<String, String> paths) {
    using<void>((a) {
      final env = a<Pointer<ort.OrtEnv>>();
      check(api.CreateEnv.asFunction<_Status Function(int, _Name, Pointer<_Environment>)>()(
        3, 'PureLive'.toNativeUtf8(allocator: a).cast(), env,
      ));
      _env = env.value;
      final mem = a<Pointer<ort.OrtMemoryInfo>>();
      check(api.CreateCpuMemoryInfo.asFunction<_Status Function(int, int, Pointer<_Memory>)>()(
        0, 0, mem,
      ));
      memory = mem.value;
      final out = a<Pointer<ort.OrtSessionOptions>>();
      check(api.CreateSessionOptions.asFunction<_Status Function(Pointer<_Options>)>()(out));
      final opt = out.value;
      try {
        check(api.SetIntraOpNumThreads.asFunction<_Status Function(_Options, int)>()(opt, 1));
        check(api.SetInterOpNumThreads.asFunction<_Status Function(_Options, int)>()(opt, 1));
        check(api.DisableCpuMemArena.asFunction<_Status Function(_Options)>()(opt));
        check(api.DisableMemPattern.asFunction<_Status Function(_Options)>()(opt));
        _Session open(String path) {
          // ORTCHAR_T is UTF-16 on Windows and UTF-8 on POSIX.
          final _Name file = Platform.isWindows
              ? path.toNativeUtf16(allocator: a).cast()
              : path.toNativeUtf8(allocator: a).cast();
          final session = a<Pointer<ort.OrtSession>>();
          check(api.CreateSession.asFunction<_Status Function(
            _Environment, _Name, _Options, Pointer<_Session>,
          )>()(_env, file, opt, session));
          return session.value;
        }
        encoder = open(paths['encoder_model_int8.onnx']!);
        decoder = open(paths['decoder_model_int8.onnx']!);
        encoderNames = _inputs(encoder);
        decoderNames = _inputs(decoder);
        if (!encoderNames.contains('input_ids') ||
            !{'input_ids', 'attention_mask'}.containsAll(encoderNames) ||
            !decoderNames.contains('encoder_hidden_states') ||
            decoderNames.contains('input_ids') == decoderNames.contains('decoder_input_ids') ||
            !{'input_ids', 'decoder_input_ids', 'encoder_hidden_states',
              'encoder_attention_mask', 'decoder_attention_mask'}.containsAll(decoderNames)) {
          throw const FormatException('Expected split Marian graphs without past state');
        }
      } finally {
        api.ReleaseSessionOptions.asFunction<void Function(_Options)>()(opt);
      }
    });
  }

  Set<String> _inputs(_Session session) => using((a) {
    final count = a<Size>();
    check(api.SessionGetInputCount.asFunction<_Status Function(_Session, Pointer<Size>)>()(
      session, count,
    ));
    if (count.value < 1 || count.value > 4) throw const FormatException('Unexpected inputs');
    final allocator = a<Pointer<ort.OrtAllocator>>();
    check(api.GetAllocatorWithDefaultOptions.asFunction<_Status Function(Pointer<_Allocator>)>()(
      allocator,
    ));
    final names = <String>{};
    final name = a<Pointer<Char>>();
    for (var i = 0; i < count.value; i++) {
      check(api.SessionGetInputName.asFunction<_Status Function(
          _Session, int, _Allocator, Pointer<_Name>)>()(session, i, allocator.value, name));
      try {
        names.add(name.value.cast<Utf8>().toDartString());
      } finally {
        check(api.AllocatorFree.asFunction<_Status Function(_Allocator, Pointer<Void>)>()(
          allocator.value, name.value.cast(),
        ));
      }
    }
    return names;
  });

  void close() {
    final release = api.ReleaseSession.asFunction<void Function(_Session)>();
    if (decoder != nullptr) release(decoder);
    if (encoder != nullptr) release(encoder);
    if (memory != nullptr) api.ReleaseMemoryInfo.asFunction<void Function(_Memory)>()(memory);
    if (_env != nullptr) api.ReleaseEnv.asFunction<void Function(_Environment)>()(_env);
    decoder = encoder = nullptr;
    memory = nullptr;
    _env = nullptr;
  }
}


/// Tensor storage must outlive Run. Release OrtValues before their backing buffers.
final class _Frame {
  _Frame(this.runtime);
  final _MarianOrt runtime;
  ort.OrtApi get api => runtime.api;
  final arena = Arena();
  final _values = <_Value>[];

  _Value ints(List<int> ids) {
    final data = arena<Int64>(ids.length);
    data.asTypedList(ids.length).setAll(0, ids);
    final shape = arena<Int64>(2);
    shape[0] = 1;
    shape[1] = ids.length;
    final out = arena<Pointer<ort.OrtValue>>();
    runtime.check(api.CreateTensorWithDataAsOrtValue.asFunction<_Status Function(
      _Memory, Pointer<Void>, int, Pointer<Int64>, int, int, Pointer<_Value>,
    )>()(runtime.memory, data.cast(), ids.length * 8, shape, 2, 7, out));
    _values.add(out.value);
    return out.value;
  }

  _Value run(_Session session, Map<String, _Value> inputs, String output) {
    final names = arena<Pointer<Char>>(inputs.length);
    final values = arena<Pointer<ort.OrtValue>>(inputs.length);
    var i = 0;
    for (final entry in inputs.entries) {
      names[i] = entry.key.toNativeUtf8(allocator: arena).cast();
      values[i++] = entry.value;
    }
    final requested = arena<Pointer<Char>>();
    requested.value = output.toNativeUtf8(allocator: arena).cast();
    final out = arena<Pointer<ort.OrtValue>>();
    final status = api.Run.asFunction<_Status Function(
      _Session, Pointer<ort.OrtRunOptions>, Pointer<_Name>, Pointer<_Value>,
      int, Pointer<_Name>, int, Pointer<_Value>,
    )>()(session, nullptr, names, values, inputs.length, requested, 1, out);
    if (out.value != nullptr) _values.add(out.value);
    runtime.check(status);
    if (out.value == nullptr) throw StateError('Missing graph output');
    return out.value;
  }

  int bestToken(_Value logits, int size, int step, int pad) {
    final shape = arena<Pointer<ort.OrtTensorTypeAndShapeInfo>>();
    runtime.check(api.GetTensorTypeAndShape.asFunction<_Status Function(
      _Value, Pointer<_Shape>)>()(logits, shape));
    try {
      final type = arena<UnsignedInt>();
      final rank = arena<Size>();
      runtime.check(api.GetTensorElementType.asFunction<_Status Function(
        _Shape, Pointer<UnsignedInt>)>()(shape.value, type));
      runtime.check(api.GetDimensionsCount.asFunction<_Status Function(
        _Shape, Pointer<Size>)>()(shape.value, rank));
      if (type.value != 1 || rank.value != 3) {
        throw const FormatException('Expected float32 rank 3 logits');
      }
      final dims = arena<Int64>(3);
      runtime.check(api.GetDimensions.asFunction<_Status Function(
        _Shape, Pointer<Int64>, int)>()(shape.value, dims, 3));
      if (dims[0] != 1 || (dims[1] != step && dims[1] != 1) || dims[2] != size) {
        throw const FormatException('Mismatched decoder dimensions');
      }
      final data = arena<Pointer<Void>>();
      runtime.check(api.GetTensorMutableData.asFunction<_Status Function(
        _Value, Pointer<Pointer<Void>>)>()(logits, data));
      if (data.value == nullptr) throw StateError('Missing logits');
      final row = (data.value.cast<Float>() + (dims[1] - 1) * size).asTypedList(size);
      var score = double.negativeInfinity;
      var best = -1;
      for (var i = 0; i < size; ++i) {
        if (i != pad && row[i].isFinite && row[i] > score) {
          score = row[i];
          best = i;
        }
      }
      if (best < 0) throw StateError('Invalid logits');
      return best;
    } finally {
      api.ReleaseTensorTypeAndShapeInfo.asFunction<void Function(_Shape)>()(shape.value);
    }
  }

  void close() {
    final release = api.ReleaseValue.asFunction<void Function(_Value)>();
    for (final value in _values.reversed) {
      release(value);
    }
    arena.releaseAll();
  }
}
