import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

typedef _Text = Pointer<Utf8>;
typedef _Handle = Pointer<Void>;
typedef _Load = _Handle Function(_Text, Uint32, _Text, Size);
typedef _LoadDart = _Handle Function(_Text, int, _Text, int);
typedef _Decode = Int32 Function(
  _Handle,
  _Text,
  Pointer<Float>,
  Size,
  Uint32,
  _Text,
  Float,
  Uint8,
  _Text,
  Size,
  _Text,
  Size,
);
typedef _DecodeDart = int Function(
  _Handle,
  _Text,
  Pointer<Float>,
  int,
  int,
  _Text,
  double,
  int,
  _Text,
  int,
  _Text,
  int,
);
typedef _Predict = Int32 Function(_Handle, Pointer<Float>, Size, _Text, Uint8, _Text, Size, _Text, Size);
typedef _PredictDart = int Function(_Handle, Pointer<Float>, int, _Text, int, _Text, int, _Text, int);

/// Checked ABI v1 bindings for the optional PureLive TinyASR runtime.
final class PureLiveTinyAsrLibrary {
  new _(this._lib);

  /// Resolves explicit paths first, then packaged and local development builds.
  factory open({String? overridePath}) {
    final name = switch (Platform.operatingSystem) {
      'windows' => 'purelive_tinyasr.dll',
      'macos' || 'ios' => 'libpurelive_tinyasr.dylib',
      _ => 'libpurelive_tinyasr.so',
    };
    final errors = <String>[];
    for (final path in {
      ?overridePath,
      ?Platform.environment['PURELIVE_TINYASR_LIB'],
      name,
      p.join(p.dirname(Platform.resolvedExecutable), name),
      p.join(p.dirname(Platform.resolvedExecutable), 'lib', name),
      if (Platform.isMacOS || Platform.isIOS) ...[
        p.join(p.dirname(Platform.resolvedExecutable), '..', 'Frameworks', name),
        p.join(p.dirname(Platform.resolvedExecutable), 'Frameworks', name),
      ],
      'native/purelive_tinyasr/build/$name',
      '../../native/purelive_tinyasr/build/$name',
    }) {
      if (path.isEmpty) continue;
      final DynamicLibrary lib;
      try {
        lib = DynamicLibrary.open(path);
        // DynamicLibrary.open reports missing libraries as ArgumentError.
        // ignore: avoid_catching_errors
      } on ArgumentError catch (error) {
        errors.add('$path ($error)');
        continue;
      }
      final api = PureLiveTinyAsrLibrary._(lib);
      if (!lib.providesSymbol('pl_tinyasr_abi_version')) {
        lib.close();
        throw StateError('Missing TinyASR ABI at $path');
      }
      if (api.abiVersion != 1) {
        lib.close();
        throw StateError('TinyASR ABI ${api.abiVersion} at $path, expected 1');
      }
      return api;
    }
    throw StateError('Could not open TinyASR: $errors');
  }

  final DynamicLibrary _lib;

  /// Native interface version.
  late final int abiVersion = _lib.lookupFunction<Uint32 Function(), int Function()>('pl_tinyasr_abi_version')();

  /// Model engine version.
  late final int engineVersion = _lib.lookupFunction<Uint32 Function(), int Function()>('pl_tinyasr_engine_version')();

  late final _LoadDart _load = _lib.lookupFunction<_Load, _LoadDart>('pl_tinyasr_model_load');
  late final void Function(_Handle) _free = _lib.lookupFunction<Void Function(_Handle), void Function(_Handle)>(
    'pl_tinyasr_model_free',
  );
  late final int Function(_Handle) _count = _lib.lookupFunction<Size Function(_Handle), int Function(_Handle)>(
    'pl_tinyasr_model_lang_count',
  );
  late final int Function(_Handle, int, _Text, int) _code = _lib
      .lookupFunction<Int32 Function(_Handle, Size, _Text, Size), int Function(_Handle, int, _Text, int)>(
        'pl_tinyasr_model_lang_code',
      );
  late final _DecodeDart _decode = _lib.lookupFunction<_Decode, _DecodeDart>('pl_tinyasr_decode_segment');
  late final _LoadDart _loadLid = _lib.lookupFunction<_Load, _LoadDart>('pl_tinylid_load_file');
  late final void Function(_Handle) _freeLid = _lib.lookupFunction<Void Function(_Handle), void Function(_Handle)>(
    'pl_tinylid_free',
  );
  late final _PredictDart _predict = _lib.lookupFunction<_Predict, _PredictDart>('pl_tinylid_predict_speech');
}

const _errSize = 2048;
const _outSize = 65536;

abstract base class _Model {
  new(this._api, this._free, _LoadDart load, String path, int threads) {
    _pointer = using((arena) {
      final err = arena<Uint8>(_errSize).cast<Utf8>();
      final handle = load(path.toNativeUtf8(allocator: arena), threads, err, _errSize);
      if (handle == nullptr) throw StateError('Loading $path: ${err.toDartString()}');
      return handle;
    });
  }

  final PureLiveTinyAsrLibrary _api;
  final void Function(_Handle) _free;
  late _Handle _pointer;

  _Handle get _handle {
    if (_pointer == nullptr) throw StateError('Model already disposed');
    return _pointer;
  }

  String _infer(Float32List samples, int Function(Arena, Pointer<Float>, int, _Text, _Text) invoke) {
    return using((arena) {
      final n = samples.length.clamp(0, 480000);
      final pcm = arena<Float>(n + 1);
      pcm.asTypedList(n).setRange(0, n, samples);
      final out = arena<Uint8>(_outSize).cast<Utf8>();
      final err = arena<Uint8>(_errSize).cast<Utf8>();
      final size = invoke(arena, pcm, n, out, err);
      if (size < 0) throw StateError('Inference failed ($size): ${err.toDartString()}');
      return out.toDartString(length: size);
    });
  }

  /// Releases the model once, including after a failed inference.
  void dispose() {
    if (_pointer == nullptr) return;
    try {
      _free(_pointer);
    } finally {
      _pointer = nullptr;
    }
  }
}

/// Owned TinyASR model. Call dispose after the last decode.
final class TinyAsrNativeModel extends _Model {
  /// Loads a TZF file.
  new load(PureLiveTinyAsrLibrary api, String path, {int threads = 1})
    : super(api, api._free, api._load, path, threads);

  /// Language codes supported by this file.
  List<String> get languages => using((arena) {
    final out = arena<Uint8>(256).cast<Utf8>();
    return List.generate(_api._count(_handle), (index) {
      final length = _api._code(_handle, index, out, 256);
      if (length < 0) throw StateError('Reading TinyASR language $index failed');
      return out.toDartString(length: length);
    });
  });

  /// Decodes a mono 16 kHz segment in one supported language.
  String decodeSegment(
    Float32List pcm, {
    required String language,
    int beam = 4,
    List<String> hotwords = const [],
    double contextScore = 0,
    bool finalPunct = true,
  }) => _infer(pcm, (arena, audio, n, out, err) {
    final phrases = hotwords.isEmpty ? nullptr : hotwords.join('\n').toNativeUtf8(allocator: arena);
    return _api._decode(
      _handle,
      language.toNativeUtf8(allocator: arena),
      audio,
      n,
      beam,
      phrases,
      contextScore,
      finalPunct ? 1 : 0,
      out,
      _outSize,
      err,
      _errSize,
    );
  });
}

/// Most likely language and ranked alternatives.
final class TinyLidPrediction {
  /// Creates a prediction from speech probabilities.
  const new({required this.lang, required this.probability, this.top = const []});

  /// Winning language or "other".
  final String lang;

  /// Probability of the winning language.
  final double probability;

  /// Ranked languages, including the winner.
  final List<({String lang, double probability})> top;
}

/// Owned TinyLID model for speech already extracted by Silero.
final class TinyLidNativeModel extends _Model {
  /// Loads the language identification weights.
  new load(PureLiveTinyAsrLibrary api, String path, {int threads = 1})
    : super(api, api._freeLid, api._loadLid, path, threads);

  /// Scores speech against the optional language shortlist.
  TinyLidPrediction predictSpeech(Float32List speechPcm, {List<String> candidates = const [], bool exactMode = false}) {
    final result = _infer(speechPcm, (arena, audio, n, out, err) {
      final csv = candidates.isEmpty ? nullptr : candidates.join(',').toNativeUtf8(allocator: arena);
      return _api._predict(_handle, audio, n, csv, exactMode ? 1 : 0, out, _outSize, err, _errSize);
    });
    final json = jsonDecode(result) as Map<String, dynamic>;
    return TinyLidPrediction(
      lang: json['lang'] as String,
      probability: (json['prob'] as num).toDouble(),
      top: [
        for (final item in (json['top'] as List<dynamic>).cast<Map<String, dynamic>>())
          (lang: item['lang'] as String, probability: (item['prob'] as num).toDouble()),
      ],
    );
  }
}
