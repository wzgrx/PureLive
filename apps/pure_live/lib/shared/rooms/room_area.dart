import 'package:flutter/widgets.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// Distinguishes real content labels from a platform's global/region list.
String roomAreaNavigationLabel(LiveRoom room) {
  final known = knownRoomAreaReference(room);
  if (known != null && known.areaName.trim().isNotEmpty) return known.areaName.trim();
  if (roomAreaIsBrowseList(room)) return i18n('live_play_area_browse_list');
  return room.area?.trim().isNotEmpty == true ? room.area!.trim() : room.areaId ?? '';
}

/// One mounted owner's category action, shared by touch and native TV focus.
/// Busy ownership lasts through the real push/pop future, not just lookup.
final class RoomAreaVisit extends ChangeNotifier {
  /// Allows the same boundary to be verified without a native router/server.
  new({
    Future<LiveArea?> Function({required LiveSite site, required LiveRoom room, CancelToken? cancel})? resolve,
    Future<void> Function(LiveSite site, LiveArea area)? navigate,
  }) : _resolve = resolve ?? resolveRoomAreaReference,
       _navigate =
           navigate ?? ((site, area) => AppNavigator.toCategoryDetail(site: site, category: area, waitForReturn: true));

  final Future<LiveArea?> Function({required LiveSite site, required LiveRoom room, CancelToken? cancel}) _resolve;
  final Future<void> Function(LiveSite site, LiveArea area) _navigate;
  CancelToken? _cancel;
  bool _disposed = false;
  bool _busy = false;
  int _generation = 0;

  /// True while lookup/navigation belongs to this owner.
  bool get busy => _busy;

  /// Whether there is meaningful metadata to resolve.
  static bool canOpen(LiveRoom room) => room.platform != SiteIds.iptv && roomAreaNavigationLabel(room).isNotEmpty;

  /// Stops work after an owner/room is replaced. It never pops another page.
  void cancel() {
    _generation++;
    _cancel?.cancel();
    _cancel = null;
    if (_busy) {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Applies only to the captured room/owner after every asynchronous boundary.
  Future<void> open({
    required BuildContext anchor,
    required LiveSite site,
    required LiveRoom room,
    required bool Function() isCurrent,
  }) async {
    if (_disposed || _busy || !canOpen(room)) return;
    final generation = ++_generation;
    final token = _cancel = CancelToken();
    bool current() => !_disposed && generation == _generation && !token.isCancelled && anchor.mounted && isCurrent();
    _busy = true;
    notifyListeners();
    try {
      final target = await _resolve(site: site, room: room, cancel: token);
      if (!current()) return;
      if (target == null) {
        AppNavigator.toast(i18n('live_play_area_not_found'));
        return;
      }
      await Future.any<void>([_navigate(site, target), token.whenCancelled]);
    } on TransportFailure catch (failure) {
      if (current() && failure.reason != TransportReason.cancelled) AppNavigator.toast(describeLoadError(failure));
    } on Object catch (error) {
      if (current()) AppNavigator.toast(describeLoadError(error));
    } finally {
      if (!_disposed && generation == _generation) {
        _cancel = null;
        _busy = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}
