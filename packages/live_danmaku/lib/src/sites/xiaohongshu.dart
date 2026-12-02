import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_danmaku/src/connection.dart';
import 'package:live_danmaku/src/connection_base.dart';
import 'package:live_danmaku/src/socket_connection.dart';
import 'package:live_net/live_net.dart';

/// Pure RWP framing for public Xiaohongshu live rooms. No account messaging,
/// outgoing comments, reactions, purchases or private-message decoding.
abstract final class XiaohongshuDanmakuProtocol {
  /// The website's live push endpoint.
  static final Uri endpoint = Uri.parse('wss://apppush-rws.xiaohongshu.com/rwp');

  /// Transport control frame.
  static String control(String id, int operation, Map<String, Object?> body) => jsonEncode({
    'v': 1,
    't': 2,
    'm': id,
    'b': {
      'd': {'a': 1, 's': operation, 'b': body},
    },
  });

  /// Same guest handshake observed on the public website. The identity is
  /// obtained from an acknowledged, isolated visitor session at runtime.
  static String handshake(String id, XiaohongshuPushIdentity identity) => control(id, 0, {
    'appId': 'xhs-pc',
    'authInfo': {'authType': 'generic', 'sid': identity.sid, 'uid': identity.uid, 'domain': 'red'},
    'deviceInfo': {
      'deviceId': identity.deviceId,
      'fingerprint': identity.fingerprint,
      'platform': 'browser',
      'os': 'web',
      'osVersion': '10.15',
      'deviceName': 'Chrome',
      'appVersion': '131.0.0.0',
      'userAgent': identity.userAgent,
    },
    'serviceTag': '',
    'bizInfos': [
      {'bizName': 'dqa_chatsearch', 'serializeType': 'protobuf'},
      {'bizName': 'xhs_dots_pc', 'serializeType': 'protobuf'},
      {'bizName': 'push', 'serializeType': 'json'},
    ],
    'roomInfo': [],
    'roomInfos': [],
    'tagInfo': [],
    'extInfo': {},
    'state': 1,
  });

  /// Registers only the room JSON service.
  static String register(String id) => control(id, 1, {
    'bizInfo': {'bizName': 'room', 'serializeType': 'json'},
    'register': true,
  });

  /// Subscribes to exactly one broadcast.
  static String join(String id, String roomId) => control(id, 8, {
    'info': {'bizName': 'room', 'roomId': roomId, 'roomType': 'LIVE'},
  });

  static Map<Object?, Object?> _map(Object? value) => value is Map ? value : const {};
  static String _text(Object? value) => value is String
      ? value
      : value is int
      ? '$value'
      : '';
  static int? _count(Object? value) {
    final n = value is int
        ? value
        : value is String
        ? int.tryParse(value)
        : null;
    return n != null && n >= 0 && n <= 9007199254740991 ? n : null;
  }

  /// A bounded JSON envelope, or null. Malformed frames never escape into
  /// the shared socket callback and never contain diagnostic raw text.
  static Map<Object?, Object?>? envelope(Object? data) {
    if (data is! String || data.length > 1024 * 1024) return null;
    try {
      final value = jsonDecode(data);
      return value is Map ? value : null;
    } on FormatException {
      return null;
    }
  }

  /// Reads only room pushes for [roomId]. One corrupt item cannot hide the
  /// next message in a batch. Names are exactly those the server supplies;
  /// masked names and missing names are never reconstructed.
  static List<LiveMessage> messages(Map<Object?, Object?> frame, String roomId) {
    if (frame['t'] != 4) return const [];
    final data = _map(_map(frame['b'])['d']);
    final batch = data['b'];
    if (data['biz'] != 'room' || batch is! List || batch.length > 256) return const [];
    final out = <LiveMessage>[];
    for (final item in batch) {
      final encoded = _map(item)['d'];
      if (encoded is! String || encoded.length > 128 * 1024) continue;
      try {
        final payload = _map(jsonDecode(utf8.decode(base64Decode(encoded))));
        if (_text(payload['roomId']) != roomId || payload['roomType'] != 'LIVE') continue;
        final raw = payload['customData'];
        final custom = _map(raw is String ? jsonDecode(raw) : raw);
        final type = _text(custom['type']);
        final millis = _count(payload['ts']);
        final sentAt = millis == null || millis > 8640000000000000
            ? null
            : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
        switch (type) {
          case 'text':
            final text = custom['desc'] is String ? custom['desc']! as String : '';
            if (text.trim().isEmpty || text.length > 8192) continue;
            final profile = _map(custom['profile']);
            final nick = profile['nickname'] is String ? profile['nickname']! as String : '';
            if (nick.length > 512) continue;
            final id = _text(payload['msgId']).isNotEmpty ? _text(payload['msgId']) : _text(custom['commentId']);
            final fans = _fans(profile);
            out.add(
              LiveMessage(
                type: LiveMessageType.chat,
                userName: nick,
                userId: _text(profile['user_id']),
                message: text,
                messageId: id,
                color: LiveMessageColor.white,
                fansName: fans.name,
                fansLevel: fans.level,
                sentAt: sentAt,
              ),
            );
          case 'refresh':
            final room = _map(custom['room_data']);
            for (final metric in [
              (room['member_count'], LiveAudienceMetricKind.onlineViewers),
              (room['uv'], LiveAudienceMetricKind.totalViewers),
            ]) {
              final count = _count(metric.$1);
              if (count == null) continue;
              out.add(
                LiveMessage(
                  type: LiveMessageType.online,
                  userName: '',
                  message: '',
                  color: LiveMessageColor.white,
                  data: LiveAudienceUpdate(kind: metric.$2, value: count),
                ),
              );
            }
          case 'audience_join_v2':
            out.add(_event(custom, 'audience_join_v2', '来了', sentAt));
          case 'light':
            out.add(_event(custom, 'light', '潜水观看直播', sentAt));
          case 'praise':
            out.add(_event(custom, 'praise', '为主播点赞了', sentAt));
          case 'follow_emcee':
            if (_count(custom['is_follow']) == 1) out.add(_event(custom, 'follow_emcee', '关注了主播', sentAt));
          case 'join_fans_group':
            out.add(_event(custom, 'join_fans_group', '加入粉丝团', sentAt));
          case 'gift_comment':
          case 'gift_dock_and_effect':
            final gift = _gift(custom, sentAt);
            if (gift != null) out.add(gift);
        }
      } on FormatException {
        continue;
      }
    }
    return out;
  }

  /// A viewer's fan-club mark: `fans_group.fans_level` and its intimate name
  /// (or the group's own name when it has one). A level of 0 is no mark.
  static ({String name, String level}) _fans(Map<Object?, Object?> profile) {
    final group = _map(profile['fans_group']);
    final level = _count(group['fans_level']);
    if (level == null || level <= 0) return (name: '', level: '');
    final name = _text(group['group_name']).trim().isNotEmpty
        ? _text(group['group_name']).trim()
        : _text(group['intimate_name']).trim();
    return (name: name, level: '$level');
  }

  /// A room event line the web page shows as the sender's name plus an
  /// action ("来了", "为主播点赞了"). No ids are invented: the event's
  /// timestamp makes its id within this room.
  static LiveMessage _event(Map<Object?, Object?> custom, String type, String action, DateTime? sentAt) {
    final profile = _map(custom['profile']);
    final id = _text(profile['user_id']);
    final millis = _count(custom['current_time']);
    final name = _text(profile['nickname']).trim();
    final fans = _fans(profile);
    return LiveMessage(
      type: LiveMessageType.chat,
      userName: name.isNotEmpty ? name : _text(profile['nick_name']).trim(),
      userId: id,
      message: action,
      messageId: id.isEmpty ? '' : 'xhs:$type:$id:${millis ?? 0}',
      color: LiveMessageColor.white,
      fansName: fans.name,
      fansLevel: fans.level,
      sentAt: sentAt,
    );
  }

  /// A gift the web page shows as "送出 … ×N".
  static LiveMessage? _gift(Map<Object?, Object?> custom, DateTime? sentAt) {
    final base = _map(custom['base_gift_info']);
    final action = _map(custom['gift_action_info']);
    final name = _text(base['name']).trim();
    if (name.isEmpty) return null;
    final count = _count(action['count']) ?? 1;
    final id = _text(base['id']);
    final transaction = _text(action['transaction_id']);
    final sender = _map(custom['send_user_info']);
    final senderId = _text(sender['id']);
    final fans = _fans(sender);
    final gift = LiveGift(id: id, name: name, count: count, iconUrl: Uri.tryParse(_text(base['icon'])));
    return LiveMessage(
      type: LiveMessageType.gift,
      userName: _text(sender['nick_name']).trim(),
      userId: senderId,
      message: gift.plainText,
      messageId: transaction.isNotEmpty ? transaction : 'xhs:gift:$senderId:$id:$count',
      color: LiveMessageColor.white,
      fansName: fans.name,
      fansLevel: fans.level,
      data: gift,
      sentAt: sentAt,
    );
  }
}

/// One native socket per requested chat. Browser resources are released
/// before this socket starts; normal reconnects reuse the visitor identity.
final class XiaohongshuDanmakuConnection extends DanmakuSocketConnection<XiaohongshuDanmakuArgs> {
  /// Creates the read-only connection.
  new({
    required this.api,
    super.proxy,
    super.connector,
    super.policy = const DanmakuSocketPolicy(
      heartbeatInterval: Duration(seconds: 30),
      joinTimeout: Duration(seconds: 10),
    ),
  }) : super(site: 'xiaohongshu');

  /// Pure-HTTP credential supplier shared with the platform adapter.
  final XiaohongshuPushApi api;
  late XiaohongshuPushIdentity _identity;
  late XiaohongshuDanmakuArgs _args;
  CancelToken? _cancel;
  int _serial = 0;
  int _step = 0;
  int _renewals = 0;
  String _expected = '';
  final LinkedHashSet<String> _seen = LinkedHashSet();
  String _id() => 'pl-${DateTime.now().microsecondsSinceEpoch}-${_serial++}';

  DanmakuSocketTarget _target() => DanmakuSocketTarget(
    endpoints: [XiaohongshuDanmakuProtocol.endpoint],
    headers: {
      'Origin': 'https://www.xiaohongshu.com',
      'User-Agent': _identity.userAgent,
      if (_identity.cookie.isNotEmpty) 'Cookie': _identity.cookie,
    },
  );

  @override
  Future<DanmakuSocketTarget> target(XiaohongshuDanmakuArgs args, DanmakuRun run) async {
    if (!XiaohongshuApi.isRoomId(args.roomId)) {
      throw const DanmakuStartFailure(DanmakuCloseReason.credentialsUnavailable);
    }
    final cancel = _cancel = CancelToken();
    unawaited(run.ended.then((_) => cancel.cancel()));
    _args = args;
    final XiaohongshuPushIdentity identity;
    try {
      identity = await api.pushIdentity(args.roomId, cancel: cancel);
    } on Object {
      throw const DanmakuStartFailure(DanmakuCloseReason.credentialsUnavailable);
    }
    if (!run.isActive) throw const DanmakuStartFailure(DanmakuCloseReason.credentialsUnavailable);
    _identity = identity;
    return _target();
  }

  @override
  void onOpen(DanmakuSocketSession session) {
    _step = 0;
    _expected = _id();
    session.send(XiaohongshuDanmakuProtocol.handshake(_expected, _identity));
  }

  @override
  void onData(DanmakuSocketSession session, Object? data) {
    final frame = XiaohongshuDanmakuProtocol.envelope(data);
    if (frame == null) return;
    if (frame['t'] == 2 && frame['m'] == _expected) {
      final b = frame['b'];
      final ack = b is Map ? b['a'] : null;
      if (ack is! Map || ack['c'] is! int) return;
      if (ack['c'] != 0) {
        if (_step == 0 && _renewals++ == 0) {
          _expected = '';
          _step = -1;
          session.cancelJoinTimeout();
          session.run.reconnecting(DanmakuInterruption.disconnected);
          unawaited(_renew(session));
        } else {
          session.run.closed(DanmakuCloseReason.credentialsUnavailable);
        }
        return;
      }
      _expected = _id();
      if (_step == 0) {
        _step = 1;
        session.send(XiaohongshuDanmakuProtocol.register(_expected));
      } else if (_step == 1) {
        _step = 2;
        session.send(XiaohongshuDanmakuProtocol.join(_expected, _args.roomId));
      } else if (_step == 2) {
        _step = 3;
        _renewals = 0;
        session.ready();
      }
    }
    if (!session.isConnected) return;
    for (final message in XiaohongshuDanmakuProtocol.messages(frame, _args.roomId)) {
      if (message.messageId.isNotEmpty) {
        if (!_seen.add(message.messageId)) continue;
        if (_seen.length > 512) _seen.remove(_seen.first);
      }
      session.message(message);
    }
  }

  Future<void> _renew(DanmakuSocketSession session) async {
    final args = _args;
    final cancel = _cancel!;
    try {
      final identity = await api.pushIdentity(args.roomId, refresh: true, cancel: cancel);
      if (!session.isActive || cancel.isCancelled) return;
      _identity = identity;
      await session.reopen(_target());
    } on Object {
      if (session.isActive) session.run.closed(DanmakuCloseReason.credentialsUnavailable);
    }
  }

  @override
  Object? heartbeatFrame(DanmakuSocketSession session) => '{"v":1,"t":0}';

  @override
  Future<void> stop() async {
    _cancel?.cancel();
    _cancel = null;
    _seen.clear();
    _renewals = 0;
    await super.stop();
  }
}
