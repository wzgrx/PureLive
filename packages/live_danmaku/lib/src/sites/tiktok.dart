import 'dart:async';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:live_core/live_core.dart';
import 'package:live_danmaku/src/codec/protobuf.dart';
import 'package:live_danmaku/src/connection.dart';
import 'package:live_danmaku/src/connection_base.dart';
import 'package:live_danmaku/src/exact_websocket.dart';
import 'package:live_danmaku/src/socket_connection.dart';
import 'package:live_net/live_net.dart';

/// One current-room server batch, with its correctly bound acknowledgement.
typedef TikTokDanmakuFrame = ({Uint8List? ack, List<LiveMessage> messages, int envelopes, bool entered, bool closed});

/// Official v3 PushFrame/Response framing. No signing or account API exists here.
abstract final class TikTokDanmakuProtocol {
  /// The initial read-only viewer entry; no creator or logged-in identity.
  static Uint8List enter(String roomId, {int? enterId}) {
    final body = ProtoWriter()
      ..integer(1, _roomId(roomId))
      ..integer(4, 12)
      ..string(5, 'audience')
      ..integer(7, 0)
      ..string(9, '0');
    if (enterId != null) body.integer(8, enterId);
    return _frame('im_enter_room', body.toBytes());
  }

  /// Room-bound application heartbeat, independent of WebSocket ping/pong.
  static Uint8List heartbeat(String roomId, int sequence) => _frame(
    'hb',
    (ProtoWriter()
          ..integer(1, _roomId(roomId))
          ..integer(2, sequence))
        .toBytes(),
  );
  static int _roomId(String value) {
    final number = BigInt.tryParse(value);
    if (number == null || number <= BigInt.zero || number.bitLength > 64) {
      throw const FormatException('Invalid IM room identity');
    }
    return number.toSigned(64).toInt();
  }

  static Uint8List _frame(String type, List<int> payload, {int? logId}) =>
      (ProtoWriter()
            ..string(6, 'pb')
            ..string(7, type)
            ..bytes(8, payload)
            ..integer(2, logId ?? 0))
          .toBytes();

  /// ACK uses the OUTER LogID and UTF-8 internal_ext, never a chat message id.
  static Uint8List acknowledgement(int logId, List<int> internalExt) => _frame('ack', internalExt, logId: logId);

  /// Decodes only bounded room messages. Unknown methods remain harmless;
  /// one malformed nested message cannot discard a valid sibling or its ACK.
  static TikTokDanmakuFrame decode(Object? value, String roomId) {
    if (value is! List<int> || value.length > 2 * 1024 * 1024) throw const FormatException('Invalid IM frame bounds');
    final frame = ProtoMessage.decode(value);
    final type = frame.string(7);
    if (type == 'close') return (ack: null, messages: const [], envelopes: 0, entered: false, closed: true);
    if (type != 'msg' && type != 'im_enter_room_resp') {
      return (ack: null, messages: const [], envelopes: 0, entered: false, closed: false);
    }
    var payload = frame.bytes(8) ?? Uint8List(0);
    final compressed =
        frame.messages(5).any((header) => header.string(1) == 'compress_type' && header.string(2) == 'gzip') ||
        payload.length >= 2 && payload[0] == 0x1f && payload[1] == 0x8b;
    if (compressed) {
      final sink = _BoundedBytes(4 * 1024 * 1024);
      try {
        gzip.decoder.startChunkedConversion(sink)
          ..add(payload)
          ..close();
        payload = sink.bytes;
      } on Object {
        throw const FormatException('Invalid compressed IM response');
      }
    }
    if (payload.length > 4 * 1024 * 1024) throw const FormatException('IM response bounds');
    final batch = ProtoMessage.decode(payload);
    final ack = batch.flag(9) ? acknowledgement(frame.integer(2) ?? 0, batch.bytes(5) ?? const []) : null;
    final entries = batch.fields
        .where((field) => field.number == 1 && field.wireType == ProtoMessage.lengthDelimitedType)
        .take(257)
        .toList();
    if (entries.length > 256) throw const FormatException('IM message count bounds');
    final messages = <LiveMessage>[];
    for (final raw in entries) {
      try {
        final entry = ProtoMessage.decode(raw.value as Uint8List);
        if (entry.string(1) != 'WebcastChatMessage') continue;
        final bytes = entry.bytes(2);
        if (bytes == null || bytes.length > 128 * 1024) continue;
        final chat = ProtoMessage.decode(bytes);
        final common = chat.message(1);
        final user = chat.message(2);
        final actual = common?.integer(3);
        if (actual != null && actual != 0 && ProtoMessage.unsigned(actual) != roomId) continue;
        final text = chat.string(3) ?? '';
        final name = user?.string(3) ?? '';
        if (text.isEmpty || text.runes.length > 8192 || name.runes.length > 256) continue;
        final uid = user?.integer(1) ?? 0;
        final id = common?.integer(2) ?? entry.integer(3) ?? 0;
        final seconds = common?.integer(4);
        final sentAt = seconds != null && seconds > 0 && seconds < 8640000000000
            ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
            : null;
        messages.add(
          LiveMessage(
            type: LiveMessageType.chat,
            userName: name,
            userId: uid == 0 ? '' : ProtoMessage.unsigned(uid),
            message: text,
            color: LiveMessageColor.white,
            messageId: id == 0 ? '' : 'tiktok:${ProtoMessage.unsigned(id)}',
            sentAt: sentAt,
          ),
        );
      } on FormatException {
        continue;
      }
    }
    return (
      ack: ack,
      messages: List.unmodifiable(messages),
      envelopes: entries.length,
      entered: type == 'im_enter_room_resp',
      closed: false,
    );
  }
}

final class _BoundedBytes implements Sink<List<int>> {
  new(this.limit);
  final int limit;
  final _bytes = BytesBuilder(copy: false);
  int _length = 0;
  Uint8List get bytes => _bytes.takeBytes();
  @override
  void add(List<int> data) {
    _length += data.length;
    if (_length > limit) throw const FormatException('IM gzip bounds');
    _bytes.add(data);
  }

  @override
  void close() {}
}

/// Native transport after a finite official visitor bootstrap. Only receiving,
/// room-entry acknowledgements and viewing heartbeats are implemented.
final class TikTokDanmakuConnection extends DanmakuSocketConnection<TikTokDanmakuArgs> implements DanmakuStartupBudget {
  /// Browser ownership is supplied by the app; this library never sees a vault.
  new({
    required this.guest,
    this.startupBudget = const Duration(seconds: 80),
    super.proxy,
    SocketConnector? connector,
    super.policy = const DanmakuSocketPolicy(
      heartbeatInterval: Duration(seconds: 10),
      joinTimeout: Duration(seconds: 20),
      maxReconnects: 3,
    ),
  }) : super(site: 'tiktok', connector: connector ?? connectExactWebSocketViaRoute);

  /// Current anonymous official SDK bootstrap.
  final TikTokGuest guest;
  @override
  final Duration startupBudget;
  int _renewals = 0;
  CancelToken? _cancel;
  late TikTokDanmakuArgs _args;
  late TikTokSocketSeed _seed;
  int _sequence = 0;
  final _seen = <String>{};

  @override
  Future<DanmakuSocketTarget> target(TikTokDanmakuArgs args, DanmakuRun run) async {
    final cancel = _cancel = CancelToken();
    unawaited(run.ended.then((_) => cancel.cancel()));
    _args = args;
    try {
      _seed = await guest.bootstrap(args, cancel: cancel);
    } on Object {
      throw const DanmakuStartFailure(DanmakuCloseReason.credentialsUnavailable);
    }
    if (!run.isActive || cancel.isCancelled) throw const DanmakuStartFailure(DanmakuCloseReason.credentialsUnavailable);
    return DanmakuSocketTarget(endpoints: [_seed.socket], headers: _seed.headers);
  }

  @override
  void onOpen(DanmakuSocketSession session) {
    _sequence = 0;
    session.send(TikTokDanmakuProtocol.enter(_args.liveRoomId));
  }

  @override
  void onData(DanmakuSocketSession session, Object? value) {
    final TikTokDanmakuFrame frame;
    try {
      frame = TikTokDanmakuProtocol.decode(value, _args.liveRoomId);
    } on FormatException {
      return;
    }
    if (frame.closed) {
      // An explicit server close is a policy/control result, not a silent
      // transport fault to retry forever with the same signed capability.
      session.run.closed(DanmakuCloseReason.credentialsUnavailable);
      return;
    }
    if (frame.ack case final Uint8List ack) session.send(ack);
    if (!session.isConnected && (frame.entered || frame.messages.isNotEmpty)) session.ready();
    if (!session.isConnected) return;
    for (final message in frame.messages) {
      if (message.messageId.isNotEmpty) {
        if (!_seen.add(message.messageId)) continue;
        if (_seen.length > 512) _seen.remove(_seen.first);
      }
      session.message(message);
    }
  }

  @override
  bool onReconnectsExhausted(DanmakuSocketSession session, String lastFailure) {
    if (_renewals++ == 0 && session.isActive) {
      unawaited(_renew(session));
    } else {
      session.run.closed(DanmakuCloseReason.credentialsUnavailable);
    }
    return true;
  }

  Future<void> _renew(DanmakuSocketSession session) async {
    try {
      final seed = await guest.bootstrap(_args, cancel: _cancel);
      if (!session.isActive || (_cancel?.isCancelled ?? true)) return;
      _seed = seed;
      await session.reopen(DanmakuSocketTarget(endpoints: [seed.socket], headers: seed.headers));
    } on Object {
      if (session.isActive) session.run.closed(DanmakuCloseReason.credentialsUnavailable);
    }
  }

  @override
  Object heartbeatFrame(DanmakuSocketSession session) => TikTokDanmakuProtocol.heartbeat(_args.liveRoomId, ++_sequence);
  @override
  Future<void> stop() async {
    _cancel?.cancel();
    _cancel = null;
    _seen.clear();
    _renewals = 0;
    await super.stop();
  }
}
