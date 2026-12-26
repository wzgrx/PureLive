import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:media_kit/media_kit.dart';

/// Lazy, epoch-fenced [SubtitleTrackSource] adapter over a `media_kit` [Player].
///
/// Strictly binds zero listeners to [Player.stream] while translation is idle.
/// Hiding native subtitles uses mpv's `sub-visibility=no` so text cues keep
/// streaming into the overlay without double-rendering.
final class MpvSubtitleBridge implements SubtitleTrackSource {
  /// Creates a subtitle bridge for a `media_kit` [Player].
  new({
    required this._player,
    required this._isDisposed,
    required this._currentOpenGeneration,
    required this._setProperty,
    required this._readProperty,
  }) {
    _cueController = StreamController<SubtitleCueEvent>.broadcast(onListen: _ensureBound, onCancel: _unbindIfIdle);
    _trackController = StreamController<List<SubtitleTrackInfo>>.broadcast(
      onListen: _ensureBound,
      onCancel: _unbindIfIdle,
    );
  }

  final Player _player;
  final bool Function() _isDisposed;
  final int Function() _currentOpenGeneration;
  final Future<void> Function(String name, String value) _setProperty;
  final Future<String> Function(String name) _readProperty;

  late final StreamController<SubtitleCueEvent> _cueController;
  late final StreamController<List<SubtitleTrackInfo>> _trackController;
  final SubtitleCueEmitterFilter _filter = SubtitleCueEmitterFilter();

  // Cancelled in `_unbindIfIdle` and `dispose`.
  // ignore: cancel_subscriptions
  StreamSubscription<List<String>>? _subtitleSub;
  // Cancelled in `_unbindIfIdle` and `dispose`.
  // ignore: cancel_subscriptions
  StreamSubscription<Tracks>? _tracksSub;
  TranslationEpoch _epoch = const TranslationEpoch();
  bool _closed = false;

  /// Whether underlying `media_kit` subtitle streams currently have active listeners.
  bool get hasActiveListeners => _subtitleSub != null || _tracksSub != null;

  /// Resets cue deduplication when a new media open starts or stops.
  void onMediaChanged() => _filter.reset();

  @override
  void updateSubtitleEpoch(TranslationEpoch epoch) {
    _epoch = epoch;
    _filter.reset();
  }

  @override
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() async {
    if (_closed || _isDisposed()) return const [];
    return _convertTracks(_player.state.tracks.subtitle, _player.state.track.subtitle.id);
  }

  @override
  Future<bool> selectSubtitleTrack(String? trackId) async {
    if (_closed || _isDisposed()) return false;
    try {
      if (trackId == null || trackId.isEmpty || trackId == 'no') {
        await _player.setSubtitleTrack(SubtitleTrack.no());
        _filter.reset();
        return true;
      }
      if (trackId == 'auto') {
        await _player.setSubtitleTrack(SubtitleTrack.auto());
        _filter.reset();
        return true;
      }
      final match = _player.state.tracks.subtitle.where((t) => t.id == trackId).firstOrNull;
      await _player.setSubtitleTrack(match ?? SubtitleTrack(trackId, null, null));
      _filter.reset();
      return true;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> setNativeSubtitleVisible(bool visible) async {
    if (_closed || _isDisposed()) return false;
    try {
      await _setProperty('sub-visibility', visible ? 'yes' : 'no');
      return true;
    } on Object {
      return false;
    }
  }

  @override
  Stream<SubtitleCueEvent> get subtitleCues => _closed ? const Stream<SubtitleCueEvent>.empty() : _cueController.stream;

  @override
  Stream<List<SubtitleTrackInfo>> get subtitleTracks =>
      _closed ? const Stream<List<SubtitleTrackInfo>>.empty() : _trackController.stream;

  void _ensureBound() {
    if (_closed || _isDisposed()) return;
    if (_subtitleSub == null && _cueController.hasListener) {
      _subtitleSub = _player.stream.subtitle.listen((lines) {
        unawaited(_handleSubtitleLines(lines));
      });
    }
    if (_tracksSub == null && _trackController.hasListener) {
      _tracksSub = _player.stream.tracks.listen((tracks) {
        if (_closed || _isDisposed() || !_trackController.hasListener) return;
        _trackController.add(_convertTracks(tracks.subtitle, _player.state.track.subtitle.id));
      });
    }
  }

  void _unbindIfIdle() {
    if (!_cueController.hasListener && _subtitleSub != null) {
      final sub = _subtitleSub;
      _subtitleSub = null;
      unawaited(sub?.cancel());
    }
    if (!_trackController.hasListener && _tracksSub != null) {
      final sub = _tracksSub;
      _tracksSub = null;
      unawaited(sub?.cancel());
    }
  }

  Future<void> _handleSubtitleLines(List<String> lines) async {
    if (_closed || _isDisposed() || !_cueController.hasListener) return;
    final text = lines.map((l) => l.trim()).where((l) => l.isNotEmpty).join('\n').trim();
    if (text.isEmpty) {
      _filter.reset();
      return;
    }

    final openGen = _currentOpenGeneration();
    final epoch = _epoch;
    final selected = _player.state.track.subtitle;
    final trackId = selected.id.isEmpty ? 'auto' : selected.id;
    final fallbackStartUs = _player.state.position.inMicroseconds;

    int? startUs;
    int? endUs;
    try {
      final rawStart = await _readProperty('sub-start');
      final rawEnd = await _readProperty('sub-end');
      startUs = _parseSecondsToUs(rawStart);
      endUs = _parseSecondsToUs(rawEnd);
    } on Object {
      // Property reads may fail transiently during seeks or teardown.
    }

    if (_closed || _isDisposed() || !_cueController.hasListener) return;
    if (_currentOpenGeneration() != openGen || _epoch != epoch) return;

    final resolvedStartUs = startUs ?? fallbackStartUs;
    final resolvedEndUs = (endUs != null && endUs > resolvedStartUs) ? endUs : null;
    if (!_filter.shouldEmit(trackId: trackId, text: text, startUs: resolvedStartUs, endUs: resolvedEndUs)) {
      return;
    }

    _cueController.add(
      SubtitleCueEvent(
        trackId: trackId,
        text: text,
        startUs: MediaTimeUs(resolvedStartUs),
        endUs: resolvedEndUs == null ? null : MediaTimeUs(resolvedEndUs),
        epoch: epoch,
        language: selected.language ?? '',
      ),
    );
  }

  static List<SubtitleTrackInfo> _convertTracks(List<SubtitleTrack> tracks, String selectedId) => [
    for (final t in tracks)
      if (t.id != 'auto' && t.id != 'no')
        SubtitleTrackInfo(
          id: t.id,
          language: t.language ?? '',
          title: t.title ?? '',
          codec: t.codec ?? '',
          isExternal: t.uri || t.data,
          isImageBased: (t.image ?? false) || _isBitmapSubtitleCodec(t.codec),
          isSelected: t.id == selectedId,
          uri: t.uri ? Uri.tryParse(t.id) : null,
        ),
  ];

  static bool _isBitmapSubtitleCodec(String? codec) {
    if (codec == null || codec.isEmpty) return false;
    final lower = codec.toLowerCase();
    return lower.contains('pgs') ||
        lower.contains('dvd_subtitle') ||
        lower.contains('dvb_subtitle') ||
        lower.contains('vobsub') ||
        lower.contains('xsub') ||
        lower.contains('bitmap');
  }

  static int? _parseSecondsToUs(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final seconds = double.tryParse(trimmed);
    if (seconds == null || !seconds.isFinite || seconds < 0) return null;
    return (seconds * 1000000).round();
  }

  /// Releases subscriptions and closes broadcast streams.
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    final sub = _subtitleSub;
    final tracks = _tracksSub;
    _subtitleSub = null;
    _tracksSub = null;
    await sub?.cancel();
    await tracks?.cancel();
    await _cueController.close();
    await _trackController.close();
  }
}
