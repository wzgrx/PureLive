import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/external_player_handoff.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';

/// Installed through the existing native FilePicker adapter.
final localPlayerSelectorProvider = Provider<LocalPlayerSelector>(
  (ref) =>
      () async => null,
);

/// Tests replace both probes and process launch; no real executable is run.
final localPlayerInspectorProvider = Provider<LocalPlayerInspector>((ref) => inspectLocalPlayer);

/// Never receives shell text or raw headers.
final localPlayerLauncherProvider = Provider<LocalPlayerLauncher>((ref) => startLocalPlayer);

/// Opens only for a deliberate room-menu action on Windows/Linux.
Future<void> showExternalPlayerDialog(
  BuildContext context,
  LiveRoomController controller,
  SettingsStore settings,
) async {
  final platform = defaultTargetPlatform;
  if (!externalPlayerSupported(platform)) return;
  final session = controller.session;
  final room = controller.room.identityKey;
  final selected = ExternalPlayerSource.fromSession(session);
  await showAppDialog<void>(
    context: context,
    builder: (_) => ExternalPlayerDialog(
      settings: settings,
      selected: selected,
      platform: platform,
      current: () =>
          !controller.isDisposed && controller.room.identityKey == room && identical(controller.session, session)
          ? ExternalPlayerSource.fromSession(session)
          : ExternalPlayerSource.inspect(
              input: null,
              generation: selected.generation,
              status: session.state.status,
              source: null,
            ),
      onBuiltin: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kSettings, arguments: 'playerKernel')),
    ),
  );
}

/// Two-step local selection and explicit confirmation; the media URL is not shown.
class ExternalPlayerDialog extends ConsumerStatefulWidget {
  /// [current] also fences the original room while this dialog remains open.
  const new({
    required this.settings,
    required this.selected,
    required this.current,
    required this.platform,
    required this.onBuiltin,
    super.key,
  });

  /// Only the executable path/kind are stored, as device-local settings.
  final SettingsStore settings;

  /// Input captured when the user opened this dialog.
  final ExternalPlayerSource selected;

  /// Reads the exact current input immediately before dispatch.
  final ExternalPlayerSource Function() current;

  /// Windows or Linux only.
  final TargetPlatform platform;

  /// Returns to the existing built-in standalone-player setting.
  final VoidCallback onBuiltin;

  @override
  ConsumerState<ExternalPlayerDialog> createState() => _ExternalPlayerDialogState();
}

class _ExternalPlayerDialogState extends ConsumerState<ExternalPlayerDialog> {
  LocalPlayerExecutable? _program;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final program = LocalPlayerExecutable.parse(
      widget.settings.get(Settings.externalPlayerExecutablePath),
      widget.platform,
    );
    if (program?.kind.name == widget.settings.get(Settings.externalPlayerKind)) _program = program;
  }

  Future<void> _choose() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final path = await ref.read(localPlayerSelectorProvider)();
      if (!mounted || path == null) return;
      final program = LocalPlayerExecutable.parse(path, widget.platform);
      if (program == null || !await ref.read(localPlayerInspectorProvider)(program, widget.platform)) {
        if (mounted) setState(() => _error = 'external_player_invalid');
        return;
      }
      if (!mounted) return;
      if (!widget.selected.matches(widget.current())) {
        setState(() => _error = 'external_player_changed');
        return;
      }
      await widget.settings.set(Settings.externalPlayerExecutablePath, program.path);
      await widget.settings.set(Settings.externalPlayerKind, program.kind.name);
      if (mounted) setState(() => _program = program);
    } on Object {
      if (mounted) setState(() => _error = 'external_player_invalid');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    final program = _program;
    if (_busy || program == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final action = ExternalPlayerHandoff(
      inspect: ref.read(localPlayerInspectorProvider),
      launch: ref.read(localPlayerLauncherProvider),
    );
    final result = await action.start(
      program: program,
      platform: widget.platform,
      selected: widget.selected,
      current: () => mounted
          ? widget.current()
          : ExternalPlayerSource.inspect(
              input: null,
              generation: widget.selected.generation,
              status: PlaybackStatus.stopped,
              source: null,
            ),
    );
    if (!mounted) return;
    if (result == ExternalPlayerLaunchStatus.started) {
      Navigator.of(context).pop();
      AppNavigator.toast(i18n('external_player_started'));
      return;
    }
    setState(() {
      _busy = false;
      _error = switch (result) {
        ExternalPlayerLaunchStatus.changed => 'external_player_changed',
        ExternalPlayerLaunchStatus.invalid => 'external_player_invalid',
        ExternalPlayerLaunchStatus.unavailable => 'external_player_unavailable',
        _ => 'external_player_failed',
      };
    });
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: i18n('external_player_open'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(i18n('external_player_hint')),
        const SizedBox(height: 12),
        if (!widget.selected.ready)
          Text(i18n('external_player_unavailable'), key: const ValueKey('external-player-unavailable')),
        OutlinedButton(
          key: const ValueKey('external-player-choose'),
          onPressed: _busy || !widget.selected.ready ? null : _choose,
          child: Text(_program?.kind.name ?? i18n('external_player_choose')),
        ),
        if (_error != null) Text(i18n(_error!), key: const ValueKey('external-player-error')),
        TextButton(
          key: const ValueKey('external-player-builtin'),
          onPressed: _busy
              ? null
              : () {
                  Navigator.of(context).pop();
                  widget.onBuiltin();
                },
          child: Text(i18n('player_standalone_mpv_window')),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(i18n('cancel'))),
      FilledButton(
        key: const ValueKey('external-player-confirm'),
        onPressed: _busy || _program == null || !widget.selected.ready ? null : _confirm,
        child: Text(i18n('confirm')),
      ),
    ],
  );
}
