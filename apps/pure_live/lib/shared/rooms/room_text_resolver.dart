import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/links/input_intake.dart';

/// Resolves a room reference for a local picker, not a playback URL. Follows
/// supply existing display text; optional public metadata has a shared bound.
Future<LiveRoom?> resolveRoomReferenceText(
  String text, {
  required LinkParser links,
  required SiteRegistry sites,
  required FollowStore follows,
  required CancelToken cancel,
}) async {
  final watch = Stopwatch()..start();
  final target = await resolveRoomText(links, text, cancel: cancel, timeout: const Duration(seconds: 6));
  if (target == null || cancel.isCancelled) return null;
  final known = await follows.find(target.platform, target.roomId);
  if (cancel.isCancelled) return null;
  if (known != null) return known;
  final site = sites.maybeOf(target.platform);
  final remaining = const Duration(seconds: 10) - watch.elapsed;
  if (site == null || remaining <= Duration.zero) return target;
  try {
    final metadata = site is LiveSiteRoomRefresher
        ? (site as LiveSiteRoomRefresher).getRoomDetailForRefresh(roomId: target.roomId)
        : site.getRoomDetail(roomId: target.roomId);
    final detail = await Future.any<LiveRoom?>([metadata, cancel.whenCancelled.then((_) => null)])
        .timeout(remaining, onTimeout: () => target);
    if (cancel.isCancelled) return null;
    return detail != null && detail.platform == target.platform ? detail : target;
  } on NotFound {
    return null;
  } on Object {
    return cancel.isCancelled ? null : target;
  }
}
