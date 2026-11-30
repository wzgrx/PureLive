import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_iptv/live_iptv.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/iptv/iptv_import.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/links/input_intake.dart';

/// Creates feature-neutral text actions over application services.
typedef TextInputFactory = TextInputIntake Function({
  required BuildContext context,
  required Future<void> Function(LiveRoom room) openRoom,
  required ValueChanged<String> notify,
  Future<bool> Function(Uri uri)? openExternal,
});

/// Shared composition used by explicit phone, desktop and TV search.
final textInputFactoryProvider = Provider<TextInputFactory>((ref) {
  final services = ref.watch(appServicesProvider);
  final sites = ref.watch(sitesProvider);
  return ({required context, required openRoom, required notify, openExternal}) => createTextInputIntake(
    services: services,
    sites: sites,
    context: context,
    openRoom: openRoom,
    notify: notify,
    openExternal: openExternal,
  );
});

/// Creates the same intake for system composition without a widget ref.
TextInputIntake createTextInputIntake({
  required AppServices services,
  required BuildContext context,
  required Future<void> Function(LiveRoom room) openRoom,
  required ValueChanged<String> notify,
  SiteRegistry? sites,
  Future<bool> Function(Uri uri)? openExternal,
}) => TextInputIntake(
  links: LinkParser(sites ?? services.sites, services.http),
  openRoom: openRoom,
  notify: notify,
  resource: (intent, cancel) =>
      _resource(context, services.iptvImporter, intent, cancel, openRoom, openExternal ?? AppNavigator.openExternal),
);

/// Offers a recognized clipboard location without making a platform request.
Future<bool> offerClipboardLink(BuildContext context) async =>
    await showAppDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        key: const ValueKey('clipboard-link-prompt'),
        title: i18n('input_link_title'),
        message: i18n('clipboard_link_detected'),
        actions: [
          DialogCancelButton(onPressed: () => Navigator.of(context).pop(false)),
          DialogActionButton(
            key: const ValueKey('clipboard-link-open'),
            label: i18n('input_link_open'),
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ) ??
    false;

enum _Action { play, playlist, guide, browser, keyword }

Future<TextResourceResult> _resource(
  BuildContext context,
  IptvImporter? importer,
  TextInputIntent intent,
  CancelToken cancel,
  Future<void> Function(LiveRoom room) openRoom,
  Future<bool> Function(Uri uri) external,
) async {
  final location = intent.location!;
  final actions = switch (intent.kind) {
    TextInputKind.playlist => [
      if (Uri.parse(location).path.toLowerCase().endsWith('.m3u8')) _Action.play,
      _Action.playlist,
    ],
    TextInputKind.guide => [_Action.guide],
    _ => _Action.values,
  };
  final action = await _choose(context, actions, cancel);
  if (!context.mounted || cancel.isCancelled || action == null) return TextResourceResult.cancelled;
  switch (action) {
    case _Action.keyword:
      return TextResourceResult.keyword;
    case _Action.browser:
      return await external(Uri.parse(location)) ? TextResourceResult.opened : TextResourceResult.failed;
    case _Action.play:
      unawaited(
        openRoom(LiveRoom(platform: SiteIds.iptv, roomId: location, link: location, title: Uri.parse(location).host)),
      );
      return TextResourceResult.opened;
    case _Action.playlist || _Action.guide:
      if (importer == null) return TextResourceResult.failed;
      final guide = action == _Action.guide;
      Future<bool> confirm(String name) async =>
          context.mounted &&
          !cancel.isCancelled &&
          await confirmReplace(context, name, guide ? IptvImportKind.guide : IptvImportKind.playlist) &&
          !cancel.isCancelled;
      final result = guide
          ? await importer.importGuideFromUrl(location, confirmReplace: confirm, cancel: cancel)
          : await importer.importPlaylistFromUrl(location, confirmReplace: confirm, cancel: cancel);
      if (cancel.isCancelled || result.status == IptvImportStatus.cancelled) return TextResourceResult.cancelled;
      return result.isImported ? TextResourceResult.imported : TextResourceResult.failed;
  }
}

Future<_Action?> _choose(BuildContext context, List<_Action> actions, CancelToken cancel) async {
  if (!context.mounted || cancel.isCancelled) return null;
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<_Action>(
    context: context,
    builder: (context) => AppDialog(
      key: const ValueKey('text-input-actions'),
      title: i18n('input_link_title'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final action in actions)
            ListTile(
              key: ValueKey('text-input-action-${action.name}'),
              title: Text(
                i18n(switch (action) {
                  _Action.play => 'input_link_play',
                  _Action.playlist => 'input_link_playlist',
                  _Action.guide => 'input_link_guide',
                  _Action.browser => 'input_link_browser',
                  _Action.keyword => 'input_link_search',
                }),
              ),
              onTap: () => Navigator.of(context).pop(action),
            ),
        ],
      ),
      actions: [DialogCancelButton(onPressed: () => Navigator.of(context).pop())],
    ),
  );
  unawaited(
    cancel.whenCancelled.then((_) {
      if (navigator.mounted && route.isActive) navigator.removeRoute(route);
    }),
  );
  return await navigator.push(route);
}
