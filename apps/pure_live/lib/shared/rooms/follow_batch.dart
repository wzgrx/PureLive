import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/rooms/share_code.dart';

/// Explicit resource limits shared by every bulk-follow entry point.
final class FollowBatchLimits {
  /// Creates resource bounds.
  const new({
    this.maxBytes = 8 * 1024 * 1024,
    this.maxItems = 10000,
    this.parallelism = 4,
    this.timeout = const Duration(seconds: 12),
  });

  /// Maximum encoded and expanded document size.
  final int maxBytes;

  /// Maximum number of source items; excess is reported instead of truncated.
  final int maxItems;

  /// Maximum requested workers, capped at four by the owner.
  final int parallelism;

  /// Maximum time granted to an individual link recognition.
  final Duration timeout;
}

/// Translation keys only: pasted text and private URL queries never become errors.
final class FollowBatchException implements Exception {
  /// Creates a safe import error.
  const new(this.key);

  /// A translation key without source input or credentials.
  final String key;
  @override
  String toString() => 'FollowBatchException($key)';
}

/// Untrusted source fields retained in memory only until preview is dismissed.
final class FollowImportSeed {
  /// Creates an allowlisted input item.
  const new({this.platform = '', this.roomId = '', this.link = '', this.nick = '', this.title = '', this.prefix = ''});

  /// Explicit platform identity, or empty until the user confirms it.
  final String platform;

  /// Unmodified public room ID; never the foreign database row ID.
  final String roomId;

  /// A source room link retained only during recognition.
  final String link;

  /// Public display name from the allowlisted source fields.
  final String nick;

  /// Public title from the allowlisted source fields.
  final String title;

  /// A validated supported-platform prefix for explicit bare IDs.
  final String prefix;
}

/// A per-item outcome shown before the user commits any follow.
enum FollowImportState {
  /// A valid identity not currently followed.
  ready,

  /// The identity is already present locally.
  existing,

  /// An earlier input item has the same canonical identity.
  duplicate,

  /// A room ID requires explicit platform confirmation.
  needsPlatform,

  /// Recognition failed without writing anything.
  failed,
}

/// One source-ordered preview result without persisted input text.
final class FollowImportRow {
  /// Creates a preview result.
  const new(this.index, this.seed, this.state, {this.room});

  /// Stable position in the current input generation.
  final int index;

  /// Original allowlisted fields for this preview item.
  final FollowImportSeed seed;

  /// Current explicit recognition outcome.
  final FollowImportState state;

  /// The canonical room when recognized.
  final LiveRoom? room;

  /// A display label that excludes private URL queries.
  String get label {
    if (room case final value?) return value.nick.isEmpty ? value.roomId : '${value.nick} · ${value.roomId}';
    if (seed.roomId.isNotEmpty) return seed.roomId;
    final uri = Uri.tryParse(seed.link);
    return uri?.host ?? '';
  }
}

/// Decodes only room collections, never settings, accounts, headers or streams.
/// The work is suitable for Isolate.run and does not access a platform or file.
List<FollowImportSeed> parseFollowImport(
  List<int> bytes, {
  String platform = '',
  String prefix = '',
  FollowBatchLimits limits = const FollowBatchLimits(),
}) {
  if (bytes.length > limits.maxBytes) throw const FollowBatchException('follow_batch_too_large');
  var decoded = bytes;
  if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
    final sink = _BoundedFollowBytes(limits.maxBytes);
    gzip.decoder.startChunkedConversion(sink)
      ..add(bytes)
      ..close();
    decoded = sink.bytes.takeBytes();
  }
  final text = utf8.decode(decoded).replaceFirst('\uFEFF', '').trim();
  if (text.isEmpty) return const [];
  final seeds = <FollowImportSeed>[];
  void add(FollowImportSeed row) {
    if (seeds.length >= limits.maxItems) throw const FollowBatchException('follow_batch_too_many');
    seeds.add(row);
  }

  String field(Map<Object?, Object?> map, String key) {
    final value = map[key];
    return value is String
        ? value.trim()
        : value is int
        ? '$value'
        : '';
  }

  Object? document;
  var parsedJson = false;
  if (text.startsWith('{') || text.startsWith('[')) {
    try {
      document = jsonDecode(text);
      parsedJson = true;
    } on FormatException {
      // Bracketed share prose is ordinary text. A successfully parsed unknown
      // JSON container must still be rejected instead of scanning secret fields.
    }
  }
  if (parsedJson) {
    final value = document;
    var rows = value;
    if (value is Map) {
      final version = value['backupVersion'];
      if (version is int && version > BackupService.version) {
        throw const FollowBatchException('follow_batch_invalid_file');
      }
      if (value['followUsers'] is List) {
        rows = value['followUsers'];
      } else if (value['favorite'] is Map) {
        rows = (value['favorite'] as Map)['favoriteRooms'];
      } else {
        rows = value['favoriteRooms'];
      }
      if (rows is String) rows = jsonDecode(rows);
    }
    if (rows is! List) throw const FollowBatchException('follow_batch_invalid_file');
    for (final raw in rows) {
      if (raw is! Map) {
        add(const FollowImportSeed());
        continue;
      }
      final knownPlatform = field(raw, 'platform').isNotEmpty ? field(raw, 'platform') : field(raw, 'siteId');
      add(
        FollowImportSeed(
          platform: knownPlatform.isEmpty ? platform : knownPlatform,
          roomId: field(raw, 'roomId'),
          link: field(raw, 'livePage').isNotEmpty ? field(raw, 'livePage') : field(raw, 'link'),
          nick: field(raw, 'nick').isNotEmpty
              ? field(raw, 'nick')
              : field(raw, 'userName').isNotEmpty
              ? field(raw, 'userName')
              : field(raw, 'nicheng'),
          title: field(raw, 'title').isNotEmpty
              ? field(raw, 'title')
              : field(raw, 'roomTitle').isNotEmpty
              ? field(raw, 'roomTitle')
              : field(raw, 'liveContent'),
        ),
      );
    }
  } else {
    final urls = LinkParser.sharedHttpUrls(text).toList();
    final explicitAddress = RegExp(r'[a-z][a-z0-9+.-]*://|www\.', caseSensitive: false).hasMatch(text);
    if (urls.isNotEmpty && ((platform.isEmpty && prefix.isEmpty) || explicitAddress)) {
      for (final url in urls) {
        add(FollowImportSeed(link: url));
      }
    } else {
      for (final line in text.split(RegExp(r'[\r\n]+'))) {
        final shared = decodeRoomShareCode(line);
        if (shared != null) {
          add(
            FollowImportSeed(platform: shared.platform, roomId: shared.roomId, nick: shared.nick, title: shared.title),
          );
          continue;
        }
        for (final id in line.split(RegExp(r'[\s,，;；]+'))) {
          if (id.isNotEmpty) add(FollowImportSeed(platform: platform, roomId: id, prefix: prefix));
        }
      }
    }
  }
  return seeds;
}

// This isolate closure belongs to a top-level frame containing only sendable
// input. It cannot accidentally capture the controller, transport or cancel token.
Future<List<FollowImportSeed>> _parseFollowOutsideUi(
  List<int> bytes,
  String platform,
  String prefix,
  FollowBatchLimits limits,
) => Isolate.run(() => parseFollowImport(bytes, platform: platform, prefix: prefix, limits: limits));

final class _BoundedFollowBytes extends ByteConversionSinkBase {
  new(this.limit);
  final int limit;
  final BytesBuilder bytes = BytesBuilder(copy: false);
  int count = 0;
  @override
  void add(List<int> chunk) {
    count += chunk.length;
    if (count > limit) throw const FollowBatchException('follow_batch_too_large');
    bytes.add(chunk);
  }

  @override
  void close() {}
}

bool _safeId(String id) =>
    id.isNotEmpty &&
    id.length <= 512 &&
    !RegExp(r'[\s\x00-\x1f/\\?#=&]').hasMatch(id) &&
    !{'0', 'null', 'undefined', 'nan', 'none'}.contains(id.toLowerCase()) &&
    !id.contains('://') &&
    !RegExp('^(?:token|access_token|refresh_token|cookie|authorization|password):', caseSensitive: false).hasMatch(id);
String _shortLabel(String value, int limit) {
  if (RegExp(
    r'(?:[a-z][a-z0-9+.-]*://|(?:cookie|authorization|password|token)\s*[:=])',
    caseSensitive: false,
  ).hasMatch(value)) {
    return '';
  }
  return String.fromCharCodes(value.runes.take(limit));
}

/// The portable allowlist deliberately omits links, requests, tokens and images.
LiveRoom portableFollowRoom(LiveRoom room) {
  if (!_safeId(room.roomId) || !SiteIds.isSupported(room.platform)) {
    throw const FollowBatchException('follow_batch_export_unsupported');
  }
  return LiveRoom(
    platform: room.platform.trim().toLowerCase(),
    roomId: room.roomId.trim(),
    nick: _shortLabel(room.nick, 96),
    title: _shortLabel(room.title, 160),
  );
}

/// Union inside the existing writer transaction: never replace from a stale read.
Future<({int added, int existing, int invalid})> mergeFollowBatch(
  FollowStore store,
  Iterable<LiveRoom> selected,
) async {
  var added = 0;
  var existing = 0;
  final source = selected.toList();
  final incoming = uniqueRooms(
    source
        .where((room) => _safeId(room.roomId) && SiteIds.isSupported(room.platform))
        .map(
          (room) => LiveRoom(
            platform: room.platform.trim().toLowerCase(),
            roomId: room.roomId.trim(),
            userId: room.userId,
            nick: _shortLabel(room.nick, 96),
            title: _shortLabel(room.title, 160),
            avatar: room.avatar,
            cover: room.cover,
          ),
        ),
  );
  await store.mutate((current) {
    final known = current.map((room) => room.identityKey).toSet();
    final result = [...current];
    for (final room in incoming) {
      if (!known.add(room.identityKey)) {
        existing++;
        continue;
      }
      result.add(room);
      added++;
    }
    return result;
  });
  return (
    added: added,
    existing: existing,
    invalid: source.where((room) => !_safeId(room.roomId) || !SiteIds.isSupported(room.platform)).length,
  );
}

/// Native versioned follows-only export; omitted areas stay unchanged on restore.
Map<String, Object?> exportFollowBatch(
  Iterable<LiveRoom> selected, {
  FollowBatchLimits limits = const FollowBatchLimits(),
}) {
  final rooms = <LiveRoom>[];
  for (final room in selected) {
    if (rooms.length >= limits.maxItems) throw const FollowBatchException('follow_batch_too_many');
    rooms.add(portableFollowRoom(room));
  }
  return {
    'backupVersion': BackupService.version,
    'backupScope': 'favorites',
    'settingsIncluded': false,
    'sensitiveDataIncluded': false,
    'favorite': {
      'favoriteRooms': [
        for (final room in uniqueRooms(rooms))
          {'platform': room.platform, 'roomId': room.roomId, 'nick': room.nick, 'title': room.title},
      ],
    },
  };
}

/// Encodes a previously validated portable document outside the UI isolate.
Future<Uint8List> encodePortableFollowDocument(Map<String, Object?> document) =>
    Isolate.run(() => Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(document))));

/// Preview and resolver owner. It never dispatches playback or imports settings.
final class FollowImportController extends ChangeNotifier {
  /// Creates a cancellable recognition and merge owner.
  new({
    required this.store,
    required this.links,
    required this.platforms,
    this.limits = const FollowBatchLimits(),
    Future<RoomLink?> Function(String, CancelToken, Duration)? resolve,
  }) : _resolve = resolve ?? ((text, cancel, timeout) => links.parse(text, cancel: cancel, timeout: timeout));

  /// The durable follows collection; mutation is transaction scoped.
  final FollowStore store;

  /// Existing registered-platform link semantics and cancellation.
  final LinkParser links;

  /// Platform IDs available in this client.
  final Set<String> platforms;

  /// Hard resource bounds for this owner.
  final FollowBatchLimits limits;
  final Future<RoomLink?> Function(String, CancelToken, Duration) _resolve;

  /// Source-ordered recognition results, committed only after confirmation.
  List<FollowImportRow> rows = const [];

  /// Selected ready item indices in this input generation.
  final Set<int> selected = {};
  Set<String> _existing = {};
  final Set<CancelToken> _activeItems = {};
  CancelToken? _cancel;
  int _epoch = 0;
  bool _disposed = false;

  /// Whether the current generation is being recognized.
  bool busy = false;

  /// Whether the atomic merge is in progress.
  bool committing = false;

  /// Completed items in the current recognition pass.
  int done = 0;

  /// A safe page-level error key, without pasted content.
  String? errorKey;

  bool _active(int epoch) => !_disposed && epoch == _epoch;
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  /// Cancels only this uncommitted generation and its active requests.
  void cancel({bool clear = true}) {
    if (committing) return;
    _epoch++;
    _cancel?.cancel();
    for (final item in _activeItems.toList()) {
      item.cancel();
    }
    _activeItems.clear();
    _cancel = null;
    busy = false;
    errorKey = null;
    if (clear) {
      rows = const [];
      selected.clear();
      done = 0;
    }
    _emit();
  }

  /// Locally extracts then recognizes an explicit document with bounded workers.
  Future<void> load(List<int> bytes, {String platform = '', String prefix = ''}) async {
    if (committing || _disposed) return;
    this.cancel();
    final epoch = _epoch;
    final cancel = _cancel = CancelToken();
    busy = true;
    _emit();
    try {
      final normalizedPrefix = _prefix(prefix);
      final seeds = await _parseFollowOutsideUi(bytes, platform, normalizedPrefix, limits);
      if (!_active(epoch)) return;
      final prefixed = seeds.where((seed) => seed.prefix.isNotEmpty && _safeId(seed.roomId)).toList();
      if (prefixed.isNotEmpty &&
          !prefixed.any((seed) => links.containsSupportedLink('${seed.prefix}${Uri.encodeComponent(seed.roomId)}'))) {
        throw const FollowBatchException('follow_batch_invalid_prefix');
      }
      _existing = (await store.all()).map((room) => room.identityKey).toSet();
      if (!_active(epoch)) return;
      final resolved = List<FollowImportRow?>.filled(seeds.length, null);
      rows = [for (var i = 0; i < seeds.length; i++) FollowImportRow(i, seeds[i], FollowImportState.failed)];
      var cursor = 0;
      Future<void> worker() async {
        while (_active(epoch) && !cancel.isCancelled) {
          final index = cursor++;
          if (index >= seeds.length) return;
          final itemCancel = CancelToken();
          _activeItems.add(itemCancel);
          try {
            resolved[index] = await _row(index, seeds[index], itemCancel);
          } on Object {
            resolved[index] = FollowImportRow(index, seeds[index], FollowImportState.failed);
          } finally {
            _activeItems.remove(itemCancel);
            itemCancel.cancel();
            await Future<void>.value();
          }
          if (!_active(epoch)) return;
          done++;
          _emit();
        }
      }

      final count = limits.parallelism.clamp(1, 4).clamp(1, seeds.isEmpty ? 1 : seeds.length);
      await Future.wait([for (var i = 0; i < count; i++) worker()]);
      if (!_active(epoch)) return;
      rows = [for (final row in resolved) ?row];
      _annotate();
      selected.addAll(rows.where((row) => row.state == FollowImportState.ready).map((row) => row.index));
      if (rows.isEmpty) errorKey = 'follow_batch_unrecognized';
    } on FollowBatchException catch (error) {
      if (_active(epoch)) errorKey = error.key;
    } on Object {
      if (_active(epoch)) errorKey = 'follow_batch_invalid_file';
    } finally {
      if (_active(epoch)) {
        busy = false;
        _emit();
      }
    }
  }

  String _prefix(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return '';
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !{'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const FollowBatchException('follow_batch_invalid_prefix');
    }
    if (uri.path.isEmpty) value += '/';
    return value;
  }

  Future<RoomLink?> _resolveRoom(String link, CancelToken cancel) =>
      Future<RoomLink?>.sync(() => _resolve(link, cancel, limits.timeout))
          .then<RoomLink?>((value) => value, onError: (Object _, StackTrace _) => null)
          .timeout(
            limits.timeout,
            onTimeout: () {
              cancel.cancel();
              return null;
            },
          );

  Future<FollowImportRow> _row(int index, FollowImportSeed seed, CancelToken cancel) async {
    final platform = seed.platform.trim().toLowerCase();
    LiveRoom? room;
    if (seed.prefix.isNotEmpty) {
      if (!_safeId(seed.roomId)) return FollowImportRow(index, seed, FollowImportState.failed);
      final link = seed.prefix + Uri.encodeComponent(seed.roomId);
      if (links.containsSupportedLink(link)) {
        final parsed = await _resolveRoom(link, cancel);
        if (parsed != null && (platform.isEmpty || parsed.platform == platform)) {
          room = LiveRoom(platform: parsed.platform, roomId: parsed.roomId, nick: seed.nick, title: seed.title);
        }
      }
    } else if (platforms.contains(platform) && _safeId(seed.roomId)) {
      room = LiveRoom(platform: platform, roomId: seed.roomId, nick: seed.nick, title: seed.title);
    } else if (seed.link.isNotEmpty &&
        links.containsSupportedLink(seed.link) &&
        Uri.tryParse(seed.link)?.userInfo.isEmpty == true) {
      final parsed = await _resolveRoom(seed.link, cancel);
      if (parsed != null) {
        room = LiveRoom(platform: parsed.platform, roomId: parsed.roomId, nick: seed.nick, title: seed.title);
      }
    } else if (!platforms.contains(platform) && _safeId(seed.roomId)) {
      return FollowImportRow(index, seed, FollowImportState.needsPlatform);
    }
    if (room == null || !platforms.contains(room.platform) || !isStorableRoom(room)) {
      return FollowImportRow(index, seed, FollowImportState.failed);
    }
    return FollowImportRow(index, seed, FollowImportState.ready, room: portableFollowRoom(room));
  }

  void _annotate() {
    final seen = <String>{};
    rows = [
      for (final row in rows)
        if (row.room case final room?)
          FollowImportRow(
            row.index,
            row.seed,
            !seen.add(room.identityKey)
                ? FollowImportState.duplicate
                : _existing.contains(room.identityKey)
                ? FollowImportState.existing
                : FollowImportState.ready,
            room: room,
          )
        else
          row,
    ];
    final ready = rows.where((row) => row.state == FollowImportState.ready).map((row) => row.index).toSet();
    selected.retainWhere(ready.contains);
  }

  /// Confirms an unknown ID without guessing a foreign numeric enum.
  void confirmPlatform(int index, String platform) {
    if (busy || committing || !platforms.contains(platform)) return;
    rows = [
      for (final row in rows)
        if (row.index == index && _safeId(row.seed.roomId))
          FollowImportRow(
            index,
            row.seed,
            FollowImportState.ready,
            room: portableFollowRoom(
              LiveRoom(platform: platform, roomId: row.seed.roomId, nick: row.seed.nick, title: row.seed.title),
            ),
          )
        else
          row,
    ];
    _annotate();
    if (rows.any((row) => row.index == index && row.state == FollowImportState.ready)) selected.add(index);
    _emit();
  }

  /// Toggles one eligible preview item.
  void toggle(int index) {
    if (busy || committing || !rows.any((row) => row.index == index && row.state == FollowImportState.ready)) return;
    if (!selected.remove(index)) selected.add(index);
    _emit();
  }

  /// Selects or inverts eligible items in the supplied visible subset.
  void all({bool invert = false, Iterable<int>? indices}) {
    if (busy || committing) return;
    final visible = indices?.toSet();
    final eligible = rows
        .where((row) => row.state == FollowImportState.ready && (visible == null || visible.contains(row.index)))
        .map((row) => row.index)
        .toList();
    if (invert) {
      for (final i in eligible) {
        if (!selected.remove(i)) selected.add(i);
      }
    } else {
      final remove = eligible.every(selected.contains);
      for (final i in eligible) {
        if (remove) {
          selected.remove(i);
        } else {
          selected.add(i);
        }
      }
    }
    _emit();
  }

  /// Atomically merges selected rooms; a failed write leaves the list intact.
  Future<({int added, int existing, int invalid})?> commit() async {
    if (busy || committing || selected.isEmpty || _disposed) return null;
    committing = true;
    errorKey = null;
    _emit();
    try {
      return await mergeFollowBatch(store, [
        for (final row in rows)
          if (selected.contains(row.index) && row.room != null) row.room!,
      ]);
    } on Object {
      errorKey = 'follow_batch_write_failed';
      return null;
    } finally {
      committing = false;
      _emit();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _cancel?.cancel();
    for (final item in _activeItems.toList()) {
      item.cancel();
    }
    _activeItems.clear();
    super.dispose();
  }
}
