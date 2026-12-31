import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:live_store/src/database.dart';
import 'package:live_store/src/settings/setting.dart';
import 'package:live_store/src/settings/settings.dart';

/// Settings values: read synchronously from memory (loaded when the store
/// opens, so the UI never builds before them; 3.x REG: first launch after an
/// upgrade built the UI before the settings service), written through to the
/// database.
final class SettingsStore {
  new _(this._db, this._values);

  /// Loads every stored value from [db], taking the retired `preferH264`
  /// switch into [Settings.preferredVideoCodec] once when the new key is
  /// absent (true → `h264`, false → `auto`).
  static Future<SettingsStore> load(StoreDatabase db) async {
    final values = await _read(db);
    await _adoptVideoCodec(db, values);
    return SettingsStore._(db, values);
  }

  /// The storage key of the retired H.264-only switch.
  static const String retiredVideoCodecKey = 'preferH264';

  /// Moves the retired switch to its choice once. A stored new key always
  /// wins (even an invalid one, which reads as its default); nothing is
  /// written when there is no old key, so every later start is a no-op.
  static Future<void> _adoptVideoCodec(StoreDatabase db, Map<String, Object?> values) async {
    if (values.containsKey(Settings.preferredVideoCodec.key)) return;
    final legacy = values[retiredVideoCodecKey];
    if (legacy == null) return;
    final codec = Settings.preferredVideoCodec.decode(legacy);
    if (codec == null) return;
    Object? adopted;
    var readable = true;
    await db.write({StoreTables.settings}, () async {
      // Another connection may have written a new choice since _read.
      await db.run('INSERT OR IGNORE INTO settings (key, value) VALUES (?, ?)', [
        Settings.preferredVideoCodec.key,
        jsonEncode(codec),
      ]);
      final row = (await db.rows('SELECT value FROM settings WHERE key = ?', [
        Settings.preferredVideoCodec.key,
      ])).single;
      try {
        adopted = jsonDecode(row.read<String>('value'));
      } on FormatException {
        readable = false; // Keep a damaged row as it was; read the default.
      }
      await db.run('DELETE FROM settings WHERE key = ?', [retiredVideoCodecKey]);
    });
    if (readable) {
      values[Settings.preferredVideoCodec.key] = adopted;
    } else {
      values.remove(Settings.preferredVideoCodec.key);
    }
    values.remove(retiredVideoCodecKey);
  }

  static Future<Map<String, Object?>> _read(StoreDatabase db) async {
    final values = <String, Object?>{};
    for (final row in await db.rows('SELECT key, value FROM settings')) {
      try {
        values[row.read<String>('key')] = jsonDecode(row.read<String>('value'));
      } on FormatException {
        // A damaged value reads as the default.
      }
    }
    return values;
  }

  final StoreDatabase _db;
  final Map<String, Object?> _values;
  final StreamController<Setting<Object>> _changes = StreamController.broadcast();

  // Writes of this store, so [reload] never overwrites a newer value of its
  // own with what it read before that write.
  int _generation = 0;
  int _writing = 0;
  Future<void> _lastWrite = Future.value();

  /// Independent reset nonce, without wall-clock assumptions or user data.
  static String playbackPreferenceEpoch() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<T> _databaseValue<T extends Object>(Setting<T> setting) async {
    final rows = await _db.rows('SELECT value FROM settings WHERE key = ?', [setting.key]);
    if (rows.isEmpty) return setting.defaultValue;
    try {
      return setting.read(jsonDecode(rows.single.read<String>('value')));
    } on FormatException {
      return setting.defaultValue;
    }
  }

  Future<Map<String, Object?>> _newPlaybackEpoch() async => {
    ...await _databaseValue(Settings.roomPlaybackPreferenceEpochs),
    'global': playbackPreferenceEpoch(),
  };

  void _publish(Map<Setting<Object>, Object> values) {
    for (final entry in values.entries) {
      final changed = jsonEncode(_values[entry.key.key]) != jsonEncode(entry.value);
      _values[entry.key.key] = entry.value;
      if (changed) _changes.add(entry.key);
    }
  }

  /// Narrow transactional room-choice mutation. The callback sees current DB
  /// values, so another desktop window's room edit or reset cannot be lost.
  Future<void> updatePlaybackPreferences(
    Map<Setting<Object>, Object> Function(Map<String, Object?> values, Map<String, Object?> epochs, bool enabled)
    update,
  ) => _tracked(() async {
    final observed = <Setting<Object>, Object>{};
    await _db.write({StoreTables.settings}, () async {
      // The native drift transaction already starts with BEGIN IMMEDIATE.
      final values = await _databaseValue(Settings.roomPlaybackPreferences);
      final epochs = await _databaseValue(Settings.roomPlaybackPreferenceEpochs);
      final enabled = await _databaseValue(Settings.rememberRoomPlaybackSelection);
      observed.addAll({
        Settings.roomPlaybackPreferences: values,
        Settings.roomPlaybackPreferenceEpochs: epochs,
        Settings.rememberRoomPlaybackSelection: enabled,
      });
      final changes = update(values, epochs, enabled);
      for (final entry in changes.entries) {
        if (entry.key != Settings.roomPlaybackPreferences && entry.key != Settings.roomPlaybackPreferenceEpochs) {
          throw ArgumentError('Only playback choices and reset epochs may change');
        }
        final value = _encode(entry.key, entry.value);
        await _db.run('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [entry.key.key, jsonEncode(value)]);
        observed[entry.key] = value;
      }
    });
    _publish(observed);
  });

  Future<void> _tracked(Future<void> Function() write) async {
    _generation++;
    _writing++;
    final future = write();
    _lastWrite = future.then((_) {}, onError: (Object _) {});
    try {
      await future;
    } finally {
      _writing--;
    }
  }

  /// Reads every value again (another process sharing the database wrote
  /// some: a second desktop window, docs/A-界面设计/A16-桌面界面/A16.1-桌面窗口 c14) and reports
  /// the ones that changed through [changes].
  Future<void> reload() async {
    for (var attempt = 0; attempt < 5; attempt++) {
      final generation = _generation;
      final values = await _read(_db);
      if (_writing > 0 || generation != _generation) {
        // A write of ours overlapped the read: read again after it.
        await _lastWrite;
        continue;
      }
      final changed = <String>{};
      for (final key in {..._values.keys, ...values.keys}) {
        if (jsonEncode(_values[key]) != jsonEncode(values[key]) ||
            _values.containsKey(key) != values.containsKey(key)) {
          changed.add(key);
        }
      }
      _values
        ..clear()
        ..addAll(values);
      for (final setting in Settings.all) {
        if (changed.contains(setting.key)) _changes.add(setting);
      }
      return;
    }
  }

  /// The current value of [setting]: the stored one when valid, else its
  /// default.
  T get<T extends Object>(Setting<T> setting) => setting.read(_values[setting.key]);

  /// Whether a value is stored for [setting] (not just the default).
  bool isSet(Setting<Object> setting) => _values.containsKey(setting.key);

  /// Stores [value], repaired by the setting's rules (clamped, or the default
  /// for an unknown choice).
  Future<void> set<T extends Object>(Setting<T> setting, T value) => setAll({setting: value});

  /// Stores several values in one transaction (3.x `HivePrefUtil.setPrefs`).
  Future<void> setAll(Map<Setting<Object>, Object> values) => _tracked(() async {
    final encoded = <Setting<Object>, Object>{
      for (final entry in values.entries) entry.key: _encode(entry.key, entry.value),
    };
    await _db.write({StoreTables.settings}, () async {
      if (encoded.containsKey(Settings.rememberRoomPlaybackSelection)) {
        encoded[Settings.roomPlaybackPreferenceEpochs] = await _newPlaybackEpoch();
      }
      for (final entry in encoded.entries) {
        await _db.run('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [
          entry.key.key,
          jsonEncode(entry.value),
        ]);
      }
    });
    _publish(encoded);
  });

  /// Back to the default.
  Future<void> reset(Setting<Object> setting) => _tracked(() async {
    Map<String, Object?>? epoch;
    await _db.write({StoreTables.settings}, () async {
      await _db.run('DELETE FROM settings WHERE key = ?', [setting.key]);
      if (setting == Settings.rememberRoomPlaybackSelection || setting == Settings.roomPlaybackPreferences) {
        epoch = await _newPlaybackEpoch();
        await _db.run('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [
          Settings.roomPlaybackPreferenceEpochs.key,
          jsonEncode(epoch),
        ]);
      }
    });
    if (epoch != null) _publish({Settings.roomPlaybackPreferenceEpochs: epoch!});
    if (_values.remove(setting.key) != null) _changes.add(setting);
  });

  /// Resets registered user keys in the cache or the current DB transaction.
  /// Unknown legacy rows and internal data stay. Backup restores can set
  /// [preserveLocal] to keep device-only choices such as the watch journal.
  Future<void> resetAll({bool preserveLocal = false}) => _tracked(() async {
    late final Map<String, Object?> epoch;
    final resettable = Settings.all.where(
      (setting) => setting.scope == SettingScope.synced || !preserveLocal && setting.scope == SettingScope.local,
    );
    final user = <Setting<Object>>{
      for (final setting in resettable)
        if (_values.containsKey(setting.key)) setting,
    };
    await _db.write({StoreTables.settings}, () async {
      final stored = {for (final row in await _db.rows('SELECT key FROM settings')) row.read<String>('key')};
      user.addAll([
        for (final setting in resettable)
          if (stored.contains(setting.key)) setting,
      ]);
      for (final setting in user) {
        await _db.run('DELETE FROM settings WHERE key = ?', [setting.key]);
      }
      epoch = await _newPlaybackEpoch();
      await _db.run('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [
        Settings.roomPlaybackPreferenceEpochs.key,
        jsonEncode(epoch),
      ]);
    });
    _publish({Settings.roomPlaybackPreferenceEpochs: epoch});
    for (final setting in user) {
      _values.remove(setting.key);
      _changes.add(setting);
    }
  });

  /// Settings whose value changed.
  Stream<Setting<Object>> get changes => _changes.stream;

  /// The value of [setting] now and after every change.
  Stream<T> watch<T extends Object>(Setting<T> setting) => Stream.multi((controller) {
    controller.add(get(setting));
    final subscription = changes
        .where((changed) => changed.key == setting.key)
        .listen((_) => controller.add(get(setting)));
    controller.onCancel = subscription.cancel;
  });

  Object _encode(Setting<Object> setting, Object value) {
    final repaired = setting.read(value);
    return setting.encode(repaired);
  }

  /// Closes [changes].
  Future<void> close() => _changes.close();
}
