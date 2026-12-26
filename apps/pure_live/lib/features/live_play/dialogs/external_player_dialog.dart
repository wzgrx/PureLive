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

/// Auto-discovers supported installed players on desktop platforms.
final localPlayerDetectorProvider = Provider<LocalPlayerDetector>((ref) => detectLocalPlayers);

/// Never receives shell text or raw credential headers.
final localPlayerLauncherProvider = Provider<LocalPlayerLauncher>((ref) => startLocalPlayer);

/// Opens only for a deliberate room-menu action on desktop platforms.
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
    forcedDark: Theme.of(context).brightness == Brightness.dark,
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

  /// Desktop platform (Windows, Linux, or macOS).
  final TargetPlatform platform;

  /// Returns to the existing built-in standalone-player setting.
  final VoidCallback onBuiltin;

  @override
  ConsumerState<ExternalPlayerDialog> createState() => _ExternalPlayerDialogState();
}

class _ExternalPlayerDialogState extends ConsumerState<ExternalPlayerDialog> {
  LocalPlayerExecutable? _program;
  List<LocalPlayerExecutable> _detected = const [];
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
    if (widget.selected.ready) unawaited(_detect());
  }

  Future<void> _detect() async {
    try {
      final found = await ref.read(localPlayerDetectorProvider)(widget.platform);
      if (mounted) setState(() => _detected = found);
    } on Object {
      // Auto-detection is best-effort; manual selection always remains available.
    }
  }

  Future<void> _selectDetected(LocalPlayerExecutable program) async {
    if (_busy || !widget.selected.ready) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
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

  String _unavailableMessage() => switch (widget.selected.unavailableReason) {
    ExternalPlayerUnavailableReason.localRelay => i18nOr(
      'external_player_unavailable_relay',
      i18nChinese ? '当前源使用本机代理中继，无法直接移交第三方播放器，建议使用内置独立 mpv 窗口。' : 'This stream uses a local relay and cannot be handed off directly. Use the built-in standalone mpv window instead.',
    ),
    ExternalPlayerUnavailableReason.proxyConfigured => i18nOr(
      'external_player_unavailable_proxy',
      i18nChinese ? '当前源启用了网络代理，为保护代理凭据无法移交第三方播放器，建议使用内置独立 mpv 窗口。' : 'This stream uses a network proxy and cannot be handed off to protect proxy credentials. Use the built-in standalone mpv window instead.',
    ),
    ExternalPlayerUnavailableReason.separateAudio => i18nOr(
      'external_player_unavailable_separate_audio',
      i18nChinese ? '当前源采用音视频分离流，单链接无法移交第三方播放器，建议使用内置独立 mpv 窗口。' : 'This stream uses separate audio and video tracks and cannot be handed off as a single URL. Use the built-in standalone mpv window instead.',
    ),
    ExternalPlayerUnavailableReason.privateSource => i18nOr(
      'external_player_unavailable_private',
      i18nChinese ? '当前源包含受保护的私有流信息，无法移交第三方播放器，建议使用内置独立 mpv 窗口。' : 'This stream is private and cannot be handed off to an external player. Use the built-in standalone mpv window instead.',
    ),
    _ => i18n('external_player_unavailable'),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = widget.selected;
    final headerWarning =
        selected.ready && selected.safeHeaders.isNotEmpty && _program != null && !_program!.kind.supportsSafeHeaders;
    // RM-127 / Sheet 16: put player picker chips FIRST, unify buttons to
    // 12 px radius (AppRadii.md), and tuck technical disclaimer into a calm
    // footnote below the picker.
    return AppDialog(
      title: i18n('external_player_open'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!selected.ready) ...[
            Text(
              _unavailableMessage(),
              key: const ValueKey('external-player-unavailable'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (selected.ready && _detected.isNotEmpty) ...[
            Text(
              i18nOr('external_player_detected', i18nChinese ? '已检测到本机播放器' : 'Detected local players'),
              style: theme.textTheme.bodySmall?.emphasis.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final candidate in _detected)
                  AppChip(
                    key: ValueKey('external-player-detected-${candidate.kind.name}'),
                    label: candidate.kind.displayName,
                    selected: _program == candidate,
                    onSelected: _busy ? null : () => unawaited(_selectDetected(candidate)),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          OutlinedButton.icon(
            key: const ValueKey('external-player-choose'),
            style: OutlinedButton.styleFrom(
              shape: const RoundedRectangleBorder(borderRadius: AppRadii.md),
              minimumSize: const Size(0, 42),
            ),
            onPressed: _busy || !selected.ready ? null : _choose,
            icon: const Icon(AppIcons.enterRoom, size: AppIconSizes.sm),
            label: Text(_program?.kind.displayName ?? i18n('external_player_choose')),
          ),
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('external-player-builtin'),
              style: TextButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: AppRadii.md)),
              onPressed: _busy
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.onBuiltin();
                    },
              child: Text(i18n('player_standalone_mpv_window')),
            ),
          ),
          if (headerWarning) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              i18nOr(
                'external_player_no_header_support',
                i18nChinese ? '所选播放器不支持通过命令行传递请求头，如无法播放可改选 mpv/VLC/PotPlayer 或内置独立 mpv 窗口。' : 'The selected player does not support CLI HTTP headers. Try mpv, VLC, PotPlayer, or the built-in standalone mpv window if playback fails.',
              ),
              key: const ValueKey('external-player-header-warning'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              i18n(_error!),
              key: const ValueKey('external-player-error'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            i18n('external_player_hint'),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          if (selected.ready && (selected.safeHeaders.isNotEmpty || selected.safeHeaders.strippedSensitiveHeaders)) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              i18nOr(
                'external_player_headers_stripped',
                i18nChinese ? '移交时仅传递基础来源请求头，不会向第三方播放器暴露 Cookie 或登录凭据。' : 'Only basic playback headers (User-Agent/Referer/Origin) are forwarded; cookies and credentials are never passed.',
              ),
              key: const ValueKey('external-player-headers-note'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: AppRadii.md)),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(i18n('cancel')),
        ),
        FilledButton(
          key: const ValueKey('external-player-confirm'),
          style: FilledButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: AppRadii.md)),
          onPressed: _busy || _program == null || !selected.ready ? null : _confirm,
          child: Text(i18n('confirm')),
        ),
      ],
    );
  }
}
