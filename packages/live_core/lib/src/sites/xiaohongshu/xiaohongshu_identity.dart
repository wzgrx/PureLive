import 'package:live_net/live_net.dart';
import 'package:meta/meta.dart';

/// The read-only credential supplier the danmaku socket needs. The room API
/// implements it over HTTP; no browser backend is involved.
abstract interface class XiaohongshuPushApi {
  /// A visitor identity for the independent room socket. A refused identity
  /// may be renewed once with [refresh].
  Future<XiaohongshuPushIdentity> pushIdentity(String roomId, {bool refresh = false, CancelToken? cancel});
}

/// Ephemeral RWP credentials. Deliberately has no serialization or diagnostic
/// representation: logs and stored rooms must never contain the SID.
@immutable
final class XiaohongshuPushIdentity {
  /// Creates an identity obtained from a successful visitor handshake.
  const new({
    required this.sid,
    required this.uid,
    required this.deviceId,
    required this.fingerprint,
    required this.userAgent,
    this.cookie = '',
  });

  /// Short-lived guest token.
  final String sid;

  /// Visitor id, not the streamer's stable id.
  final String uid;

  /// Browser device id.
  final String deviceId;

  /// RWP client fingerprint.
  final String fingerprint;

  /// User agent of the initializing browser.
  final String userAgent;

  /// Wire cookie for the RWP upgrade.
  final String cookie;
}

/// Non-secret room arguments; credentials are obtained only on connection.
@immutable
final class XiaohongshuDanmakuArgs {
  /// Creates the arguments.
  const new({required this.roomId});

  /// Exact broadcast id, preserved as text.
  final String roomId;
}
