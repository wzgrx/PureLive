import 'dart:async';
import 'dart:io';

import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/desktop_companion_server.dart';
import 'package:pure_live/platform/offline_sherpa_speech.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';

/// Manages the lifecycle of PureLive's built-in desktop Companion v1 server so
/// mobile, tablet, and TV clients on the same LAN can offload ASR and MT.
final class DesktopCompanionHostController {
  /// Creates a desktop companion server lifecycle controller.
  new({
    required this.offline,
    required this.onChanged,
    required this.resolveOfflineText,
    required this.releaseOfflineText,
    required this.resolveCloudText,
    required this.resolveCloudSpeech,
  });

  /// Offline model coordinator used to discover local Hy-MT3 and ASR bundles.
  final TranslationOfflineController offline;

  /// Notifies the owning host to refresh listeners.
  final void Function() onChanged;

  /// Ensures and returns the embedded desktop offline translator if available.
  final Future<TextTranslator?> Function() resolveOfflineText;

  /// Releases any transient embedded offline translator lease when stopping.
  final Future<void> Function() releaseOfflineText;

  /// Builds the currently configured cloud text translator as fallback backend.
  final Future<TextTranslator?> Function() resolveCloudText;

  /// Builds the currently configured cloud speech provider as fallback backend.
  final Future<SpeechProvider?> Function() resolveCloudSpeech;

  DesktopCompanionServer? _server;
  bool _busy = false;
  bool _disposed = false;
  int _generation = 0;
  Future<void> _op = Future.value();
  bool _lanAccessible = false;
  String _displayUrl = '';
  String? _statusMessage;
  bool _statusIsError = false;
  bool _acquiredOfflineText = false;

  /// Whether the built-in desktop Companion server is currently running.
  bool get isRunning => _server?.isRunning ?? false;

  /// Whether a start or stop transition is in progress.
  bool get isBusy => _busy;

  /// Whether the server is bound to `0.0.0.0` for LAN access rather than loopback only.
  bool get lanAccessible => _lanAccessible;

  /// Bound HTTP address reported by the OS socket.
  Uri? get boundUri => _server?.baseUri;

  /// User-facing connectable URL (uses detected LAN IPv4 when bound to `0.0.0.0`).
  String get displayUrl => _displayUrl;

  /// Current active 6-digit single-use pairing code (empty if expired or stopped).
  String get pairingCode => _server?.currentPairingCode ?? '';

  /// Count of currently upgraded speech WebSocket clients.
  int get activeClientCount => _server?.activeClientCount ?? 0;

  /// Human-readable server status or last error message.
  String? get statusMessage => _statusMessage;

  /// Whether [statusMessage] represents an error.
  bool get statusIsError => _statusIsError;

  /// Updates whether future starts listen on LAN interfaces (`0.0.0.0`).
  void setLanAccessible({required bool enabled}) {
    if (_disposed || _lanAccessible == enabled) return;
    _lanAccessible = enabled;
    onChanged();
  }

  /// Starts the built-in Companion v1 server on [port] (default `18765`).
  Future<Uri?> start({bool? lanAccessible, int port = 18765}) {
    if (_disposed || _busy || isRunning) return Future.syncValue(boundUri);
    final generation = ++_generation;
    _busy = true;
    final pending = _op.then((_) => _start(generation, lanAccessible, port));
    _op = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }

  Future<Uri?> _start(int generation, bool? lanAccessible, int port) async {
    bool stale() => generation != _generation;
    if (stale()) return null;
    if (lanAccessible != null) _lanAccessible = lanAccessible;
    _statusMessage = '正在启动桌面 Companion 主机…';
    _statusIsError = false;
    onChanged();
    try {
      await offline.refresh();
      if (stale()) return null;
      var text = await resolveOfflineText();
      _acquiredOfflineText = text != null;
      if (stale()) return null;
      text ??= await resolveCloudText();
      if (stale()) return null;
      SpeechProvider? speech;
      final asrCandidates = offline.resolveReadyAsrCandidates('auto');
      if (asrCandidates.isNotEmpty) {
        final vadPath = offline.sileroVadPath ?? await offline.ensureBundledSileroVadPath();
        if (stale()) return null;
        speech = SherpaOnnxOfflineSpeechProvider(
          bundle: asrCandidates.first,
          fallbackBundles: asrCandidates.skip(1).toList(growable: false),
          sileroVadPath: vadPath,
          punctModelPath: offline.resolveInstalledPunctuationPath(),
          tinyLidModelPath: offline.resolveInstalledTinyLidPath(),
          bundleFingerprint: offline.bundleFingerprint(asrCandidates.first.modelId),
          modeOverride: TranslationMode.companion,
        );
      } else {
        speech = await resolveCloudSpeech();
      }
      if (stale()) return null;
      final advertised = <String>[?offline.resolveInstalledHyMtModelId(), for (final b in asrCandidates) b.modelId];
      final accelerator = offline.detectedGpuHint.isNotEmpty ? offline.detectedGpuHint : 'cpu';
      final server = DesktopCompanionServer(
        textTranslator: text,
        speechProvider: speech,
        accelerator: accelerator,
        advertisedModels: advertised,
      );
      final bindAddr = _lanAccessible ? InternetAddress.anyIPv4 : InternetAddress.loopbackIPv4;
      _server = server;
      final uri = await server.start(address: bindAddr, port: port, allowInsecureLan: _lanAccessible);
      if (stale()) return null;
      final displayUrl = await _resolveDisplayUrl(uri, lan: _lanAccessible);
      if (stale()) return null;
      _displayUrl = displayUrl;
      _statusMessage = '已启动 · $_displayUrl（配对码 5 分钟有效 · 已暴露 ${advertised.length} 个模型）';
      _statusIsError = false;
      return uri;
    } on Object catch (error) {
      if (stale()) return null;
      await _cleanup();
      if (stale()) return null;
      _statusMessage = '启动失败：${TranslationSyncIsolation.redactDiagnostic(error.toString())}';
      _statusIsError = true;
      return null;
    } finally {
      if (!stale()) {
        _busy = false;
        onChanged();
      }
    }
  }

  /// Generates a fresh 6-digit single-use pairing code on the running server.
  String rotatePairingCode() {
    final server = _server;
    if (server == null || !server.isRunning) return '';
    final code = server.rotatePairingCode();
    _statusMessage = '已刷新 6 位一次性配对码（5 分钟有效）';
    _statusIsError = false;
    onChanged();
    return code;
  }

  /// Stops the server, revokes active tokens, and releases local model leases.
  Future<void> stop() {
    final generation = ++_generation;
    _busy = true;
    final pending = _cleanup(pending: _op).whenComplete(() {
      if (_generation != generation) return;
      _busy = false;
      _statusMessage = '桌面 Companion 主机已停止';
      _statusIsError = false;
      if (!_disposed) onChanged();
    });
    _op = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }

  Future<void> _cleanup({Future<void>? pending}) async {
    final server = _server;
    _server = null;
    _displayUrl = '';
    try {
      await Future.wait([?pending, ?server?.stop()]);
    } finally {
      if (_acquiredOfflineText) {
        _acquiredOfflineText = false;
        await releaseOfflineText();
      }
    }
  }

  /// Releases all sockets and model leases without notifying after host teardown.
  Future<void> dispose() {
    _disposed = true;
    return stop();
  }

  static Future<String> _resolveDisplayUrl(Uri bound, {required bool lan}) async {
    if (!lan) return 'http://127.0.0.1:${bound.port}';
    try {
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.address.startsWith('169.254.')) {
            return 'http://${addr.address}:${bound.port}';
          }
        }
      }
    } on Object {
      // Fall back to loopback display if interface inspection is restricted.
    }
    return 'http://127.0.0.1:${bound.port}';
  }
}
