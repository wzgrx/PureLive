import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/src/settings/settings.dart';
import 'package:live_store/src/settings/settings_store.dart';

/// Explicit room choices. Digests identify options without retaining requests.
final class RoomPlaybackPreference {
  /// Creates an optional quality and line preference.
  const new({this.quality, this.line});

  /// Digest of a platform's stable quality selection identifier.
  final String? quality;

  /// Digest of a line's renewal-stable identity and format/codec.
  final String? line;

  /// The matching offered quality, or null when it no longer exists.
  int? qualityIndex(List<LivePlayQuality> offered) {
    if (quality == null) return null;
    final index = offered.indexWhere((item) => RoomPlaybackPreferences.qualityKey(item) == quality);
    return index < 0 ? null : index;
  }

  /// Whether an offered line still has the explicitly selected identity.
  bool matchesLine(LivePlayLine candidate) => line != null && RoomPlaybackPreferences.lineKey(candidate) == line;
}

/// Bounded preferences over the existing settings store, without another DB.
/// Writes serialize read-modify-write so simultaneous cells cannot lose edits.
final class RoomPlaybackPreferences {
  /// Uses the application's loaded settings and existing backup/reset rules.
  new(this.settings);

  /// Existing typed settings owner.
  final SettingsStore settings;
  Future<void> _pending = Future.value();

  /// Maximum explicitly configured room identities.
  static const maxRooms = 10000;

  /// Pending durable writes, including fire-and-forget playback observations.
  Future<void> get drained => _pending;

  /// Opaque identity; IPTV identifiers can themselves contain private URLs.
  static String roomKey(LiveRoom room) => _digest(room.identityKey);

  /// Uses the documented selection id, never the request-bearing data field.
  static String qualityKey(LivePlayQuality quality) {
    try {
      return _digest(jsonEncode(_canonical(quality.selectionId)));
    } on FormatException {
      return _digest(jsonEncode(['label', quality.quality]));
    }
  }

  static Object? _canonical(Object? value) {
    if (value == null || value is String || value is num || value is bool) return value;
    if (value is List) return [for (final item in value) _canonical(item)];
    if (value is Map && value.keys.every((key) => key is String)) {
      final keys = value.keys.cast<String>().toList()..sort();
      return {for (final key in keys) key: _canonical(value[key])};
    }
    throw const FormatException('Unsupported selection identifier');
  }

  /// No positional or URL fallback: changed line identities safely use auto.
  static String? lineKey(LivePlayLine line) {
    final id = line.lineId;
    if (id == null || id.isEmpty) return null;
    return _digest(
      jsonEncode([
        id,
        line.format?.name,
        VideoCodecs.normalize(line.codec),
        VideoCodecs.normalize(line.requestedCodec),
      ]),
    );
  }

  static String _digest(String value) => sha256.convert(utf8.encode(value)).toString();

  /// Stored override, including dormant choices while global-only is enabled.
  RoomPlaybackPreference stored(LiveRoom room) {
    final raw = settings.get(Settings.roomPlaybackPreferences)[roomKey(room)];
    if (raw is! Map) return const RoomPlaybackPreference();
    String? digest(Object? value) => value is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(value) ? value : null;
    return RoomPlaybackPreference(quality: digest(raw['quality']), line: digest(raw['line']));
  }

  /// Effective override; absence leaves the current global defaults intact.
  RoomPlaybackPreference of(LiveRoom room) =>
      settings.get(Settings.rememberRoomPlaybackSelection) ? stored(room) : const RoomPlaybackPreference();

  /// Captures reset intent when a manual open starts, before actual playing.
  RoomPlaybackPreferenceToken capture(LiveRoom room, {required bool quality}) {
    final epochs = settings.get(Settings.roomPlaybackPreferenceEpochs);
    final key = roomKey(room);
    final field = quality ? 'quality' : 'line';
    return RoomPlaybackPreferenceToken._(key, field, epochs['global'], _fieldEpoch(epochs, key, field));
  }

  static Object? _fieldEpoch(Map<String, Object?> epochs, String key, String field) {
    final rooms = epochs['rooms'];
    final room = rooms is Map ? rooms[key] : null;
    return room is Map ? room[field] : null;
  }

  static Map<String, Object?> _bump(Map<String, Object?> epochs, String key, Iterable<String> fields) {
    final oldRooms = epochs['rooms'];
    final rooms = <String, Object?>{
      if (oldRooms is Map)
        for (final entry in oldRooms.entries)
          if (entry.key is String) entry.key as String: entry.value,
    };
    final result = Map<String, Object?>.of(epochs);
    if (!rooms.containsKey(key) && rooms.length >= maxRooms) {
      rooms.clear();
      result['global'] = SettingsStore.playbackPreferenceEpoch();
    }
    final old = rooms[key];
    rooms[key] = {
      if (old is Map)
        for (final name in ['quality', 'line'])
          if (old[name] is String) name: old[name],
      for (final field in fields) field: SettingsStore.playbackPreferenceEpoch(),
    };
    return {...result, 'rooms': rooms};
  }

  Future<void> _edit(
    LiveRoom room,
    String field,
    String? value, {
    bool remember = true,
    RoomPlaybackPreferenceToken? token,
  }) => _enqueue(
    () => settings.updatePlaybackPreferences((raw, epochs, enabled) {
      final key = roomKey(room);
      if (remember && (!enabled || token == null || !token._matches(key, field, epochs))) return {};
      final values = Map<String, Object?>.of(raw);
      final old = values[key];
      final entry = <String, Object?>{
        if (old is Map)
          for (final name in ['quality', 'line'])
            if (old[name] case final String digest when RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) name: digest,
      };
      if (value == null) {
        entry.remove(field);
      } else {
        entry[field] = value;
      }
      if (entry.isEmpty) {
        values.remove(key);
      } else {
        if (!values.containsKey(key) && values.length >= maxRooms) return {};
        values[key] = entry;
      }
      return {
        Settings.roomPlaybackPreferences: values,
        if (!remember) Settings.roomPlaybackPreferenceEpochs: _bump(epochs, key, [field]),
      };
    }),
  );

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  /// Records a successful explicit quality choice, never an automatic fallback.
  Future<void> rememberQuality(LiveRoom room, LivePlayQuality quality, {RoomPlaybackPreferenceToken? token}) =>
      _edit(room, 'quality', qualityKey(quality), token: token ?? capture(room, quality: true));

  /// Records a successful explicit line choice; unnamed lines clear inheritance.
  Future<void> rememberLine(LiveRoom room, LivePlayLine line, {RoomPlaybackPreferenceToken? token}) =>
      _edit(room, 'line', lineKey(line), token: token ?? capture(room, quality: false));

  /// Clears only the quality, keeping an independent explicit line choice.
  Future<void> resetQuality(LiveRoom room) => _edit(room, 'quality', null, remember: false);

  /// Clears only the line, keeping an independent explicit quality choice.
  Future<void> resetLine(LiveRoom room) => _edit(room, 'line', null, remember: false);

  /// Restores only this room's quality and line to the global defaults.
  Future<void> reset(LiveRoom room) => _enqueue(
    () => settings.updatePlaybackPreferences(
      (raw, epochs, _) => {
        Settings.roomPlaybackPreferences: Map<String, Object?>.of(raw)..remove(roomKey(room)),
        Settings.roomPlaybackPreferenceEpochs: _bump(epochs, roomKey(room), ['quality', 'line']),
      },
    ),
  );

  /// Clears explicit choices without changing global defaults or other data.
  Future<void> clear() => _enqueue(() => settings.reset(Settings.roomPlaybackPreferences));
}

/// Immutable reset intent used only for an in-flight manual playback choice.
final class RoomPlaybackPreferenceToken {
  const new _(this._key, this._field, this._global, this._epoch);
  final String _key;
  final String _field;
  final Object? _global;
  final Object? _epoch;

  bool _matches(String key, String field, Map<String, Object?> epochs) =>
      key == _key &&
      field == _field &&
      epochs['global'] == _global &&
      RoomPlaybackPreferences._fieldEpoch(epochs, key, field) == _epoch;
}
