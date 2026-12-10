import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/replay/replay_page.dart';

/// Thin compatibility wrapper consolidating Huya presenter archives onto
/// [ReplayCatalogPage] (`BR-105`–`BR-106`), preserving route & navigation contracts.
class HuyaArchivePage extends StatelessWidget {
  /// An existing room pre-fills its public identity; no live media is opened.
  const new({this.room, this.beforePlay, this.onRetire, super.key});

  /// Optional initial room, including its presenter uid when known.
  final LiveRoom? room;

  /// Releases an owning live session before a VOD decoder is opened.
  final Future<void> Function()? beforePlay;

  /// Allows the owner to wait for asynchronous native retirement before resuming.
  final ValueChanged<Future<void>>? onRetire;

  @override
  Widget build(BuildContext context) =>
      ReplayCatalogPage(room: room, beforePlay: beforePlay, onRetire: onRetire, huyaCompat: true);
}
