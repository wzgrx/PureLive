import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/replay/replay_page.dart';
import 'package:pure_live/routes/route_args.dart';

export 'package:pure_live/shared/rooms/archive/archive_time.dart' show vodTime;

/// Thin compatibility wrapper consolidating Douyu VOD catalog browsing onto
/// [ReplayCatalogPage] (`BR-103`–`BR-104`).
class DouyuVodCatalogPage extends StatelessWidget {
  /// Optional route argument is a search term or official video URL.
  const new({required this.route, super.key});

  /// The route arguments.
  final RouteArgs route;

  @override
  Widget build(BuildContext context) => ReplayCatalogPage(douyuRoute: route);
}
