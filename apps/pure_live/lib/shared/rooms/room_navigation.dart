import 'package:flutter/widgets.dart';
import 'package:live_core/live_core.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/rooms/foreground_room_open.dart';

/// Applies the standard room route and separately awaits real page retirement:
/// native media, window fullscreen, orientation and late system UI cleanup.
InterruptingRoomNavigation navigateRoomWithRetirement(LiveRoom room, {bool replace = false, bool appointment = false}) {
  var retirement = Future<void>.value();
  Object? failure;
  StackTrace? trace;
  final arguments = LiveRoomArgs(
    room: room,
    appointment: appointment,
    onRetire: (future) {
      retirement = future.then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {
          failure = error;
          trace = stack;
        },
      );
    },
  );
  final closed = replace
      ? AppNavigator.offAndToNamed<void>(RoutePath.kLivePlay, arguments: arguments)
      : AppNavigator.toNamed<void>(RoutePath.kLivePlay, arguments: arguments);
  Future<void> retired() async {
    await closed;
    await retirement;
    if (failure != null) Error.throwWithStackTrace(failure!, trace!);
  }

  return (applied: WidgetsBinding.instance.endOfFrame, retired: retired());
}
