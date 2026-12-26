import 'dart:async';

import 'package:live_translate/src/contracts/subtitle_contracts.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Pure-Dart bridge exposing VOD / external SRT & WebVTT subtitle tracks and cues
/// through the unified [SubtitleTrackSource] contract.
final class VodSubtitleTrackBridge implements SubtitleTrackSource {
  /// Creates a VOD subtitle bridge starting at [_epoch].
  new({this._epoch = const TranslationEpoch()});

  final Map<String, SubtitleTrackInfo> _tracks = {};
  final Map<String, List<SubtitleCueEvent>> _cuesByTrack = {};
  final StreamController<SubtitleCueEvent> _cueController = StreamController<SubtitleCueEvent>.broadcast();
  final StreamController<List<SubtitleTrackInfo>> _trackController =
      StreamController<List<SubtitleTrackInfo>>.broadcast();

  TranslationEpoch _epoch;
  String? _selectedTrackId;
  bool _nativeSubtitleVisible = true;
  bool _closed = false;

  /// Whether native player subtitle drawing is currently visible.
  bool get nativeSubtitleVisible => _nativeSubtitleVisible;

  /// Currently selected track identifier, if any.
  String? get selectedTrackId => _selectedTrackId;

  /// Active generation epoch stamped onto emitted cues.
  TranslationEpoch get epoch => _epoch;

  /// Updates the active [TranslationEpoch].
  // ignore: use_setters_to_change_properties
  void updateEpoch(TranslationEpoch epoch) => _epoch = epoch;

  @override
  void updateSubtitleEpoch(TranslationEpoch epoch) => updateEpoch(epoch);

  /// Registers a VOD or external subtitle [track] along with its parsed [cues].
  void registerTrack(SubtitleTrackInfo track, List<SubtitleCueEvent> cues, {bool select = false}) {
    if (_closed) return;
    final sorted = List<SubtitleCueEvent>.of(cues)..sort((a, b) => a.startUs.us.compareTo(b.startUs.us));
    _tracks[track.id] = track;
    _cuesByTrack[track.id] = List.unmodifiable(sorted);
    if (select || _selectedTrackId == null) _selectedTrackId = track.id;
    _emitTrackSnapshot();
  }

  /// Emits cues active at [positionUs] for the currently selected track.
  List<SubtitleCueEvent> emitActiveCuesAt(MediaTimeUs positionUs) {
    if (_closed) return const [];
    final trackId = _selectedTrackId;
    if (trackId == null) return const [];
    final active = cuesAt(positionUs, trackId: trackId);
    for (final cue in active) {
      if (!_cueController.isClosed) {
        _cueController.add(
          SubtitleCueEvent(
            trackId: cue.trackId,
            text: cue.text,
            startUs: cue.startUs,
            endUs: cue.endUs,
            epoch: _epoch,
            isRollup: cue.isRollup,
            isFinal: cue.isFinal,
            isFromVod: true,
            language: cue.language,
          ),
        );
      }
    }
    return active;
  }

  /// Pushes a single cue directly into the cue stream.
  void emitCue(SubtitleCueEvent cue) {
    if (_closed || _cueController.isClosed) return;
    _cueController.add(cue);
  }

  /// Returns all cues for [trackId] overlapping [positionUs].
  List<SubtitleCueEvent> cuesAt(MediaTimeUs positionUs, {String? trackId}) {
    final targetId = trackId ?? _selectedTrackId;
    if (targetId == null) return const [];
    final list = _cuesByTrack[targetId];
    if (list == null || list.isEmpty) return const [];
    return [
      for (final cue in list)
        if (cue.startUs.us <= positionUs.us && (cue.endUs == null || positionUs.us < cue.endUs!.us)) cue,
    ];
  }

  /// Returns all cues for [trackId] intersecting `[fromUs, toUs]`.
  List<SubtitleCueEvent> cuesInRange(MediaTimeUs fromUs, MediaTimeUs toUs, {String? trackId}) {
    final targetId = trackId ?? _selectedTrackId;
    if (targetId == null) return const [];
    final list = _cuesByTrack[targetId];
    if (list == null || list.isEmpty) return const [];
    return [
      for (final cue in list)
        if (cue.startUs.us <= toUs.us && (cue.endUs == null || cue.endUs!.us >= fromUs.us)) cue,
    ];
  }

  /// Returns all registered cues for [trackId].
  List<SubtitleCueEvent> cuesForTrack(String trackId) => _cuesByTrack[trackId] ?? const [];

  @override
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() async => _snapshotTracks();

  @override
  Future<bool> selectSubtitleTrack(String? trackId) async {
    if (_closed) return false;
    if (trackId == null || trackId.isEmpty || trackId == 'no') {
      _selectedTrackId = null;
      _emitTrackSnapshot();
      return true;
    }
    if (trackId == 'auto') {
      _selectedTrackId = _tracks.isEmpty ? null : _tracks.keys.first;
      _emitTrackSnapshot();
      return _selectedTrackId != null;
    }
    if (!_tracks.containsKey(trackId)) return false;
    _selectedTrackId = trackId;
    _emitTrackSnapshot();
    return true;
  }

  @override
  Future<bool> setNativeSubtitleVisible(bool visible) async {
    if (_closed) return false;
    _nativeSubtitleVisible = visible;
    return true;
  }

  @override
  Stream<SubtitleCueEvent> get subtitleCues => _closed ? const Stream<SubtitleCueEvent>.empty() : _cueController.stream;

  @override
  Stream<List<SubtitleTrackInfo>> get subtitleTracks =>
      _closed ? const Stream<List<SubtitleTrackInfo>>.empty() : _trackController.stream;

  List<SubtitleTrackInfo> _snapshotTracks() => [
    for (final track in _tracks.values) track.copyWith(isSelected: track.id == _selectedTrackId),
  ];

  void _emitTrackSnapshot() {
    if (_closed || _trackController.isClosed) return;
    _trackController.add(_snapshotTracks());
  }

  /// Closes this bridge and releases tracks and controllers.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _tracks.clear();
    _cuesByTrack.clear();
    await _cueController.close();
    await _trackController.close();
  }

  /// Parses standard SRT or WebVTT text into [SubtitleCueEvent] entries.
  static List<SubtitleCueEvent> parseSrtOrVtt(
    String content, {
    required String trackId,
    String language = '',
    TranslationEpoch epoch = const TranslationEpoch(),
    bool isFromVod = true,
  }) {
    final normalized = content.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final blocks = normalized.split(RegExp(r'\n{2,}'));
    final cues = <SubtitleCueEvent>[];
    final timingLine = RegExp(
      r'^\s*(\d{1,2}:)?(\d{2}):(\d{2})[.,](\d{3})\s*-->\s*(\d{1,2}:)?(\d{2}):(\d{2})[.,](\d{3})',
    );

    for (final rawBlock in blocks) {
      final lines = rawBlock.split('\n').map((l) => l.trimRight()).where((l) => l.isNotEmpty).toList();
      if (lines.isEmpty) continue;
      if (lines.first.startsWith('WEBVTT') || lines.first.startsWith('NOTE') || lines.first.startsWith('STYLE')) {
        continue;
      }

      var timingIndex = -1;
      RegExpMatch? match;
      for (var i = 0; i < lines.length && i < 3; i++) {
        final candidate = timingLine.firstMatch(lines[i]);
        if (candidate != null) {
          timingIndex = i;
          match = candidate;
          break;
        }
      }
      if (match == null || timingIndex < 0) continue;

      final startUs = _parseTimestampUs(match.group(1), match.group(2)!, match.group(3)!, match.group(4)!);
      final endUs = _parseTimestampUs(match.group(5), match.group(6)!, match.group(7)!, match.group(8)!);
      if (endUs <= startUs) continue;

      final text = lines.skip(timingIndex + 1).join('\n').replaceAll(RegExp('<[^>]+>'), '').trim();
      if (text.isEmpty) continue;

      cues.add(
        SubtitleCueEvent(
          trackId: trackId,
          text: text,
          startUs: MediaTimeUs(startUs),
          endUs: MediaTimeUs(endUs),
          epoch: epoch,
          isFromVod: isFromVod,
          language: language,
        ),
      );
    }
    return cues;
  }

  static int _parseTimestampUs(String? hoursRaw, String minutesRaw, String secondsRaw, String millisRaw) {
    final hours = hoursRaw == null ? 0 : int.parse(hoursRaw.substring(0, hoursRaw.length - 1));
    final minutes = int.parse(minutesRaw);
    final seconds = int.parse(secondsRaw);
    final millis = int.parse(millisRaw);
    return ((((hours * 60) + minutes) * 60 + seconds) * 1000 + millis) * 1000;
  }
}

/// Deduplicates identical consecutive libmpv `sub-text` emissions while tracking
/// track and timestamp changes cleanly.
final class SubtitleCueEmitterFilter {
  String _lastText = '';
  int _lastStartUs = -1;
  int? _lastEndUs;
  String _lastTrackId = '';

  /// Resets deduplication state.
  void reset() {
    _lastText = '';
    _lastStartUs = -1;
    _lastEndUs = null;
    _lastTrackId = '';
  }

  /// Returns `true` if this cue carries a meaningful update and should be emitted.
  bool shouldEmit({required String trackId, required String text, required int startUs, int? endUs}) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      reset();
      return false;
    }
    if (trimmed == _lastText && trackId == _lastTrackId && startUs == _lastStartUs && endUs == _lastEndUs) {
      return false;
    }
    _lastText = trimmed;
    _lastTrackId = trackId;
    _lastStartUs = startUs;
    _lastEndUs = endUs;
    return true;
  }
}
