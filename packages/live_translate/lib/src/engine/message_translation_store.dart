import 'dart:async';
import 'dart:collection';

import 'package:live_translate/src/contracts/runtime_models.dart';
import 'package:meta/meta.dart';

/// Read-only sidecar store mapping `(roomKey, presentationId)` -> [MessageTranslation].
///
/// Original host danmaku / SuperChat instances are never mutated.
final class MessageTranslationStore {
  /// Creates a bounded sidecar translation store.
  new({this.maxEntriesPerRoom = 2000});

  /// Maximum entries retained per room before LRU eviction.
  final int maxEntriesPerRoom;
  final Map<String, LinkedHashMap<String, MessageTranslation>> _byRoom = {};
  final StreamController<MessageTranslation> _updates = StreamController<MessageTranslation>.broadcast();

  /// Broadcast stream emitting every newly stored sidecar translation.
  Stream<MessageTranslation> get updates => _updates.stream;

  /// Looks up the sidecar translation for `(roomKey, presentationId)`.
  MessageTranslation? lookup(String roomKey, String presentationId) => _byRoom[roomKey]?[presentationId];

  /// Returns an unmodifiable snapshot of all sidecar translations for [roomKey].
  Map<String, MessageTranslation> snapshotForRoom(String roomKey) => Map.unmodifiable(_byRoom[roomKey] ?? const {});

  /// Stores [item] under `(item.roomKey, item.presentationId)` with LRU eviction.
  void put(MessageTranslation item) {
    final map = _byRoom.putIfAbsent(item.roomKey, LinkedHashMap<String, MessageTranslation>.new)
      ..remove(item.presentationId);
    map[item.presentationId] = item;
    while (map.length > maxEntriesPerRoom) {
      map.remove(map.keys.first);
    }
    if (!_updates.isClosed) {
      _updates.add(item);
    }
  }

  /// Migrates stored translations when a room's canonical identity key resolves
  /// after initial entry (e.g. YouTube video ID -> channel ID, Bilibili short ID).
  void migrateRoom(String fromRoomKey, String toRoomKey) {
    if (fromRoomKey.isEmpty || toRoomKey.isEmpty || fromRoomKey == toRoomKey) return;
    final moved = _byRoom.remove(fromRoomKey);
    if (moved == null || moved.isEmpty) return;
    final dest = _byRoom.putIfAbsent(toRoomKey, LinkedHashMap<String, MessageTranslation>.new);
    for (final entry in moved.entries) {
      final item = entry.value;
      dest.putIfAbsent(
        entry.key,
        () => MessageTranslation(
          presentationId: item.presentationId,
          roomKey: toRoomKey,
          translatedText: item.translatedText,
          targetLanguage: item.targetLanguage,
          sourceText: item.sourceText,
          phase: item.phase,
          isSuperChat: item.isSuperChat,
          cacheKey: item.cacheKey,
        ),
      );
    }
    while (dest.length > maxEntriesPerRoom) {
      dest.remove(dest.keys.first);
    }
  }

  /// Clears stored translations for [roomKey].
  void clearRoom(String roomKey) => _byRoom.remove(roomKey);

  /// Clears stored translations across all rooms.
  void clearAll() => _byRoom.clear();

  /// Releases all stored translations and closes [updates].
  Future<void> dispose() async {
    _byRoom.clear();
    await _updates.close();
  }
}

/// Immutable configuration identity for message batch compatibility and cache keying.
@immutable
final class MessageTranslationConfig {
  /// Creates a configuration identity.
  const new({
    required this.providerId,
    required this.endpointIdentity,
    required this.model,
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.roomKey,
    required this.glossaryRevision,
    required this.glossaryFingerprint,
  });

  /// Text translator provider identifier.
  final String providerId;

  /// Object identity hash distinguishing swapped endpoints with the same ID.
  final int endpointIdentity;

  /// Active model identifier.
  final String model;

  /// Source language hint.
  final String sourceLanguage;

  /// Target language tag.
  final String targetLanguage;

  /// Room key.
  final String roomKey;

  /// Monotonic glossary revision.
  final int glossaryRevision;

  /// Deterministic resolved glossary fingerprint.
  final String glossaryFingerprint;

  @override
  bool operator ==(Object other) =>
      other is MessageTranslationConfig &&
      other.providerId == providerId &&
      other.endpointIdentity == endpointIdentity &&
      other.model == model &&
      other.sourceLanguage == sourceLanguage &&
      other.targetLanguage == targetLanguage &&
      other.roomKey == roomKey &&
      other.glossaryRevision == glossaryRevision &&
      other.glossaryFingerprint == glossaryFingerprint;

  @override
  int get hashCode => Object.hash(
    providerId,
    endpointIdentity,
    model,
    sourceLanguage,
    targetLanguage,
    roomKey,
    glossaryRevision,
    glossaryFingerprint,
  );
}
