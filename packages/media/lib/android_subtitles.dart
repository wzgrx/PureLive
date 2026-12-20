part of 'android_decoder.dart';

/// Tracks are selected by Media3. A texture has no native subtitle view, so
/// hiding the native renderer never means disabling text decoding.
mixin _AndroidSubtitles implements SubtitleTrackSource {
  int? get outputId;
  Future<void> get rendered;

  TranslationEpoch _subtitleEpoch = const TranslationEpoch();
  SubtitleTrackInfo? _selectedSubtitle;
  int _textRevision = 0;
  int? _watching;
  bool _textClosed = false;
  (String, String, int)? _lastCue;

  late final _tracks = StreamController<List<SubtitleTrackInfo>>.broadcast(
    onListen: _syncSubtitleWatch,
    onCancel: _syncSubtitleWatch,
  );
  late final _cues = StreamController<SubtitleCueEvent>.broadcast(
    onListen: _syncSubtitleWatch,
    onCancel: _syncSubtitleWatch,
  );

  @override
  Stream<List<SubtitleTrackInfo>> get subtitleTracks => _tracks.stream;
  @override
  Stream<SubtitleCueEvent> get subtitleCues => _cues.stream;

  static SubtitleTrackInfo? _track(Object? value) {
    if (value case {
      'track': final String id,
      'language': final String language,
      'codec': final String mime,
    }) {
      return SubtitleTrackInfo(
        id: id, language: language, codec: mime, isSelected: true,
      );
    }
    return null;
  }

  List<SubtitleTrackInfo> _snapshot() =>
      [if (_selectedSubtitle case final selected?) selected];

  @override
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() async {
    if (_textClosed) return const [];
    final generation = _textRevision;
    try {
      // A texture can be allocated before Media3 has selected its first track.
      await rendered.timeout(const Duration(seconds: 4));
      final id = outputId;
      if (id == null || _textClosed) return const [];
      final raw = await AndroidDecoder._port.invokeMethod<Object?>(
        'subtitleSnapshot', {'id': id},
      ).timeout(const Duration(seconds: 2));
      if (!_textClosed && id == outputId && generation == _textRevision) {
        _selectedSubtitle = _track(raw);
      }
    } catch (_) {
      // Audio remains available if no text track can be selected.
      if (generation == _textRevision) _selectedSubtitle = null;
    }
    return _snapshot();
  }

  @override
  Future<bool> selectSubtitleTrack(String? trackId) async =>
      !_textClosed && trackId != null && trackId == _selectedSubtitle?.id;

  @override
  Future<bool> setNativeSubtitleVisible(bool visible) async =>
      !_textClosed && (visible || _selectedSubtitle != null);

  @override
  void updateSubtitleEpoch(TranslationEpoch epoch) {
    if (_subtitleEpoch == epoch || _textClosed) return;
    _subtitleEpoch = epoch;
    _lastCue = null;
    _syncSubtitleWatch();
  }

  void _syncSubtitleWatch() {
    final token = ++_textRevision;
    final id = outputId;
    final old = _watching;
    _watching = null;
    _lastCue = null;
    if (old != null && id != null) {
      AndroidDecoder._port.invokeMethod<void>('subtitleWatch', {
        'id': id, 'token': old, 'enabled': false,
      }).ignore();
    }
    if (_textClosed || (!_tracks.hasListener && !_cues.hasListener)) return;
    unawaited(_subscribe(token));
  }

  Future<void> _subscribe(int token) async {
    try {
      await rendered;
      final id = outputId;
      if (_textClosed || token != _textRevision || id == null) return;
      _watching = token;
      await AndroidDecoder._port.invokeMethod<void>('subtitleWatch', {
        'id': id, 'token': token, 'enabled': true,
      });
    } catch (_) {
      if (token != _textRevision || _textClosed) return;
      _watching = null;
      _selectedSubtitle = null;
      _tracks.add(const []);
    }
  }

  void _receiveSubtitle(Map<dynamic, dynamic> data) {
    if (_textClosed || _watching == null || data['token'] != _watching) return;
    final selected = _track(data['selection']);
    if (selected?.id != _selectedSubtitle?.id) {
      _selectedSubtitle = selected;
      _lastCue = null;
      _tracks.add(_snapshot());
    }
    final text = data['text'];
    final pts = data['pts'];
    if (selected == null || text is! String || pts is! int || pts < 0) return;
    final key = (selected.id, text, pts);
    if (key == _lastCue || (text.isEmpty && _lastCue == null)) return;
    _lastCue = text.isEmpty ? null : key;
    _cues.add(SubtitleCueEvent(
      trackId: selected.id,
      text: text,
      startUs: MediaTimeUs(pts),
      epoch: _subtitleEpoch,
      language: selected.language,
      clearsScreen: text.isEmpty,
    ));
  }

  void _closeSubtitles() {
    _textClosed = true;
    _syncSubtitleWatch();
    unawaited(_tracks.close());
    unawaited(_cues.close());
  }
}
