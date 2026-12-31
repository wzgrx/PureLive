import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/qr_scan.dart';
import 'package:pure_live/shared/remote/playback_remote.dart';
import 'package:pure_live/shared/remote/remote_access.dart';
import 'package:pure_live/shared/remote/remote_client.dart';
import 'package:pure_live/shared/remote/screen_capture_hint.dart';
import 'package:pure_live/shared/remote/screen_share.dart';

/// Rebuilt LAN Playback Remote & Screen Share page (v6.0 Sheet 10, `ST-268`..`ST-273`).
///
/// Replaces bare prototype inputs with crisp [SettingsGroup] cards, 12 px
/// spacing & button radii, a true 3×3 tactile D-Pad (`↑ ↓ ← → OK`), dedicated
/// media transport & volume controls, and an always-visible Screen Share card.
class PlaybackRemotePage extends ConsumerStatefulWidget {
  /// Creates the remote page.
  const new({required this.route, this.onBack, super.key});

  /// The route which opened this page.
  final RouteArgs route;

  /// Returns from an embedded desktop settings destination.
  final VoidCallback? onBack;

  @override
  ConsumerState<PlaybackRemotePage> createState() => _PlaybackRemotePageState();
}

class _PlaybackRemotePageState extends ConsumerState<PlaybackRemotePage> {
  final _address = TextEditingController();
  final _code = TextEditingController();
  final _link = TextEditingController();
  final _text = TextEditingController();
  late final ScreenShare _share;
  PlaybackRemoteClient? _client;
  late final PlaybackRemote _receiver;
  List<RemoteControlPeer> _peers = const [];
  Map<String, dynamic>? _status;
  Timer? _timer;
  bool _busy = false;
  bool _polling = false;
  String _message = '';
  double? _dragVolume;

  @override
  void initState() {
    super.initState();
    _receiver = ref.read(appServicesProvider).remoteControl;
    _share = ref.read(appServicesProvider).screenShare;
    _share.addListener(_changed);
    final outgoing = _share.outgoingOwner;
    if (outgoing is PlaybackRemoteClient && outgoing.paired) {
      _client = outgoing;
      _address.text = outgoing.uri.toString();
      unawaited(_poll());
    }
    _receiver.addListener(_changed);
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_poll()));
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _receiver.removeListener(_changed);
    _share.removeListener(_changed);
    _timer?.cancel();
    final client = _client;
    if (client != null && !identical(_share.outgoingOwner, client)) {
      unawaited(client.disconnect().catchError((Object _) {}));
    }
    _address.dispose();
    _code.dispose();
    _link.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) setState(() => _message = i18n('remote_control_ok'));
    } on RemoteControlAccessDenied {
      if (mounted) setState(() => _message = i18n('remote_control_permission_denied'));
    } on Object {
      if (mounted) setState(() => _message = i18n('remote_control_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _poll() async {
    final client = _client;
    if (_polling || _busy || client == null || !client.paired) return;
    _polling = true;
    final previous = _status;
    bool current() => mounted && !_busy && identical(client, _client) && identical(previous, _status);
    try {
      final status = await client.status();
      if (current()) {
        setState(() {
          final old = _status?['state'];
          final next = status['state'];
          if (old is! Map ||
              next is! Map ||
              old['inputId'] != next['inputId'] ||
              old['secretInput'] != next['secretInput']) {
            _text.clear();
          }
          _status = status;
        });
      }
    } on Object {
      if (current()) {
        setState(() {
          _status = null;
          _message = i18n('remote_control_failed');
        });
      }
    } finally {
      _polling = false;
    }
  }

  Future<void> _pair() => _run(() async {
    final uri = remoteControlUri(_address.text);
    if (uri == null) throw const FormatException('invalid receiver');
    final client = PlaybackRemoteClient(uri);
    try {
      await client.pair(_code.text.trim());
      final status = await client.status();
      if (!mounted) {
        await client.disconnect();
        return;
      }
      final previous = _client;
      if (previous != null) {
        if (identical(_share.outgoingOwner, previous)) {
          await _share.stop();
        } else {
          await previous.disconnect();
        }
      }
      _client = client;
      _status = status;
      _code.clear();
    } on Object {
      await client.disconnect().catchError((Object _) {});
      rethrow;
    }
  });

  Future<void> _command(String command, {double? value}) => _run(() async {
    final target = _status?['targetId'];
    final client = _client;
    if (target is! String || client == null) throw StateError('no target');
    try {
      await client.command(target, command, value: value);
    } finally {
      // Refresh even on a stale target rejection. Never replay the command.
      if (mounted && identical(client, _client)) {
        final status = await client.status();
        if (mounted && identical(client, _client)) _status = status;
      }
    }
  });

  Future<void> _scan() => _run(() async {
    final text = await scanQrCode(context, hint: i18n('remote_control_scan'));
    if (text == null || !mounted) return;
    final uri = remoteControlUri(text);
    if (uri == null) throw const FormatException('invalid QR');
    _address.text = uri.toString();
  });

  Future<void> _unpair() => _run(() async {
    if (identical(_share.outgoingOwner, _client)) {
      await _share.stop();
    } else {
      await _client?.disconnect();
    }
    _client = null;
    _status = null;
  });

  Future<void> _pickCaptureHint() async {
    final selected = await showAppOptionDialog<String>(
      context: context,
      title: i18n('screen_capture_hint_title'),
      options: [
        for (final mode in ['full', 'compact', 'hidden'])
          AppDialogOption(value: mode, label: i18n('screen_capture_hint_$mode')),
      ],
      selected: ScreenCaptureHint.of(ref.read(storeProvider).settings.get(Settings.screenCaptureHint)).name,
    );
    if (selected != null && mounted) {
      await ref.read(storeProvider).settings.set(Settings.screenCaptureHint, selected);
    }
  }

  Widget _badge(BuildContext context, {required String label, required Color color}) => DecoratedBox(
    decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: AppRadii.sm),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 3),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.textStyles.t12.copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final state = _status?['state'];
    final fields = state is Map ? state : const <String, Object?>{};
    final available = fields['commands'] is List ? fields['commands'] as List : const <String>[];
    final followed = fields['followed'] == true;
    final followTarget = _status?['targetId'];
    final followReady = fields['followReady'] == true && fields['followed'] is bool && followTarget is String;
    final volume = fields['volume'];
    final selectedVolume = _dragVolume ?? (volume is num ? volume.toDouble().clamp(0.0, 1.0) : 0.5);
    final paired = _client?.paired ?? false;
    final hintMode = ScreenCaptureHint.of(watchSetting(ref, Settings.screenCaptureHint));

    return Scaffold(
      appBar: settingsPageAppBar(context, title: i18n('remote_control_title'), onBack: widget.onBack),
      body: SettingsPageList(
        children: [
          // 1. Receiver card: let other devices control this device
          SettingsGroup(
            first: true,
            title: i18n('remote_control_receive'),
            children: [
              SettingsSwitchRow(
                key: const ValueKey('remote-control-enable'),
                icon: AppIcons.cast,
                title: i18n('remote_control_enable'),
                subtitle: i18n('remote_control_receive_hint'),
                subtitleMaxLines: null,
                value: _receiver.running,
                enabled: !_busy,
                onChanged: (enabled) => unawaited(
                  _run(() async {
                    if (enabled) {
                      await _receiver.start();
                    } else {
                      await _receiver.stop();
                    }
                  }),
                ),
              ),
              if (_receiver.running)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                            decoration: BoxDecoration(
                              color: tokens.surface2,
                              borderRadius: AppRadii.md,
                              border: Border.all(color: tokens.borderSubtle),
                            ),
                            child: SelectableText(
                              i18n('remote_control_pairing', args: {'code': _receiver.code}),
                              style: context.textStyles.t15.emphasis.tabular.copyWith(color: colors.primary),
                            ),
                          ),
                          _badge(
                            context,
                            label: i18n('remote_control_sessions', args: {'count': '${_receiver.pairedCount}'}),
                            color: _receiver.pairedCount > 0
                                ? LiveSemanticColors.success(theme.brightness)
                                : colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (_receiver.url.isNotEmpty) ...[
                        Wrap(
                          spacing: AppSpacing.md,
                          runSpacing: AppSpacing.sm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            QrCodeCard(data: _receiver.url, status: QrCodeStatus.ready, size: 176),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SelectableText(_receiver.url, style: context.textStyles.t14.tabular),
                                  const SizedBox(height: AppSpacing.sm),
                                  Wrap(
                                    spacing: AppSpacing.xs,
                                    runSpacing: AppSpacing.xs,
                                    children: [
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 40),
                                          shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                                        ),
                                        onPressed: () {
                                          unawaited(Clipboard.setData(ClipboardData(text: _receiver.url)));
                                          AppNavigator.toast(i18n('copied_to_clipboard'));
                                        },
                                        icon: const Icon(AppIcons.copy, size: AppIconSizes.sm),
                                        label: Text(i18n('copy')),
                                      ),
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          minimumSize: const Size(0, 40),
                                          foregroundColor: colors.error,
                                          shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                                        ),
                                        onPressed: _receiver.revoke,
                                        child: Text(i18n('remote_control_revoke')),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        StatusBanner(kind: StatusBannerKind.warning, text: i18n('remote_control_no_lan')),
                        const SizedBox(height: AppSpacing.xs),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(onPressed: _receiver.revoke, child: Text(i18n('remote_control_revoke'))),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),

          // 2. Discovery & Pairing card (12 px vertical gaps — zero border collision!)
          SettingsGroup(
            title: i18n('remote_control_send_title'),
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            i18n('remote_control_send_hint'),
                            style: context.textStyles.t13.copyWith(color: colors.onSurfaceVariant, height: 1.45),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        _badge(
                          context,
                          label: i18n(paired ? 'remote_control_paired_badge' : 'remote_control_unpaired_badge'),
                          color: paired ? LiveSemanticColors.success(theme.brightness) : colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('remote-control-discover'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                          ),
                          onPressed: _busy
                              ? null
                              : () => unawaited(
                                  _run(() async {
                                    final peers = await discoverPlaybackRemotes();
                                    if (mounted) _peers = peers;
                                  }),
                                ),
                          icon: const Icon(AppIcons.deviceSync, size: AppIconSizes.md),
                          label: Text(i18n('remote_control_discover')),
                        ),
                        if (QrScan.available)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                            ),
                            onPressed: _busy ? null : () => unawaited(_scan()),
                            icon: const Icon(AppIcons.scanQr, size: AppIconSizes.md),
                            label: Text(i18n('remote_control_scan')),
                          ),
                      ],
                    ),
                    if (_peers.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      for (final peer in _peers)
                        SettingsRow(
                          icon: AppIcons.deviceOther,
                          title: peer.name,
                          subtitle: peer.uri.toString(),
                          onTap: () => setState(() => _address.text = peer.uri.toString()),
                        ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      key: const ValueKey('remote-control-address'),
                      controller: _address,
                      decoration: dialogFieldDecoration(
                        context,
                        label: i18n('remote_control_address'),
                      ).copyWith(prefixIcon: const Icon(AppIcons.lanAddress, size: AppIconSizes.md)),
                      keyboardType: TextInputType.url,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      key: const ValueKey('remote-control-code'),
                      controller: _code,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      style: context.textStyles.t15.tabular,
                      decoration: dialogFieldDecoration(
                        context,
                        label: i18n('remote_control_code'),
                      ).copyWith(prefixIcon: const Icon(AppIcons.password, size: AppIconSizes.md)),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    FilledButton.icon(
                      key: const ValueKey('remote-control-pair'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                      ),
                      onPressed: _busy ? null : () => unawaited(_pair()),
                      icon: const Icon(AppIcons.link, size: AppIconSizes.md),
                      label: Text(i18n('remote_control_pair')),
                    ),
                    if (_message.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        _message,
                        key: const ValueKey('remote-control-message'),
                        style: context.textStyles.t13.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          // 3. Rebuilt 3×3 D-Pad + Media Transport Deck (when paired)
          if (paired) ...[
            SettingsGroup(
              title: i18n('remote_control_dpad'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _status?['targetId'] == null
                                  ? i18n('remote_control_idle')
                                  : [fields['nick'], fields['title']].whereType<String>().join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.textStyles.t14SemiBold,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: colors.error,
                              shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                            ),
                            onPressed: _busy ? null : () => unawaited(_unpair()),
                            child: Text(i18n('remote_control_unpair')),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth >= 520;
                          final dpad = _buildDPad(context, available);
                          final transport = _buildMediaTransport(
                            context,
                            available,
                            followed: followed,
                            onFollow: followReady
                                ? () {
                                    if (_status?['targetId'] != followTarget) return;
                                    unawaited(_command('follow', value: followed ? 0 : 1));
                                  }
                                : null,
                          );
                          if (wide) {
                            return Row(
                              children: [
                                SizedBox(width: 212, child: dpad),
                                const SizedBox(width: AppSpacing.lg),
                                Expanded(child: transport),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(child: SizedBox(width: 224, child: dpad)),
                              const SizedBox(height: AppSpacing.md),
                              transport,
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Icon(AppIcons.volumeDown, size: AppIconSizes.md, color: colors.onSurfaceVariant),
                          Expanded(
                            child: Slider(
                              key: const ValueKey('remote-control-volume'),
                              value: selectedVolume,
                              onChanged: !_busy && available.contains('volume')
                                  ? (value) => setState(() => _dragVolume = value)
                                  : null,
                              onChangeEnd: (value) {
                                setState(() => _dragVolume = null);
                                unawaited(_command('volume', value: value));
                              },
                            ),
                          ),
                          ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 44),
                            child: Text(
                              '${(selectedVolume * 100).round()}%',
                              textAlign: TextAlign.end,
                              style: context.textStyles.t13.tabular.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Push live link & remote text input card
            SettingsGroup(
              title: i18n('remote_control_send'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const ValueKey('remote-control-link'),
                        controller: _link,
                        maxLength: 4096,
                        decoration: dialogFieldDecoration(
                          context,
                          label: i18n('remote_control_link'),
                        ).copyWith(prefixIcon: const Icon(AppIcons.openLink, size: AppIconSizes.md)),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                          shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                        ),
                        onPressed: _busy
                            ? null
                            : () => unawaited(
                                _run(() async {
                                  await _client!.sendLink(_link.text.trim());
                                  if (mounted) _link.clear();
                                }),
                              ),
                        icon: const Icon(AppIcons.send, size: AppIconSizes.md),
                        label: Text(i18n('remote_control_send')),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        key: const ValueKey('remote-control-text'),
                        controller: _text,
                        enabled: fields['inputId'] is int,
                        obscureText: fields['secretInput'] == true,
                        maxLength: 4096,
                        decoration: dialogFieldDecoration(
                          context,
                          label: i18n('remote_control_text_hint'),
                        ).copyWith(prefixIcon: const Icon(AppIcons.typeAddress, size: AppIconSizes.md)),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      FilledButton.tonalIcon(
                        key: const ValueKey('remote-control-type'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                          shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                        ),
                        onPressed: _busy || fields['inputId'] is! int
                            ? null
                            : () => unawaited(
                                _run(() async {
                                  final id = _status?['targetId'];
                                  if (id is! String) return;
                                  await _client!.insertText(id, fields['inputId']! as int, _text.text);
                                  if (mounted) _text.clear();
                                  _status = await _client!.status();
                                }),
                              ),
                        icon: const Icon(AppIcons.typeAddress, size: AppIconSizes.md),
                        label: Text(i18n('remote_control_text')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],

          // 4. Always-visible Screen Share & Mirror card (ST-269, ST-272, Sheet 10)
          SettingsGroup(
            key: const ValueKey('screen-share-card'),
            title: i18n('screen_share_title'),
            footer: [
              i18n('screen_share_video_only'),
              i18n('screen_share_local_consent'),
              if (Theme.of(context).platform == TargetPlatform.iOS) i18n('screen_share_ios_scope'),
            ].join(' '),
            children: [
              SettingsSwitchRow(
                key: const ValueKey('screen-share-receive'),
                icon: AppIcons.cast,
                title: i18n('screen_share_allow_receive'),
                subtitle: i18n('screen_share_restore'),
                subtitleMaxLines: null,
                value: _share.receiveAllowed,
                enabled: _receiver.running && !_busy && !_share.capturing,
                disabledReason: _receiver.running ? null : i18n('remote_control_enable_first'),
                onChanged: (value) => unawaited(_run(() => _share.allowReceive(enabled: value))),
              ),
              SettingsLinkRow(
                key: const ValueKey('screen-capture-hint-setting'),
                icon: AppIcons.info,
                title: i18n('screen_capture_hint_title'),
                subtitle: i18n('screen_capture_hint_desc'),
                subtitleMaxLines: 2,
                choice: true,
                value: i18n('screen_capture_hint_${hintMode.name}'),
                onTap: () => unawaited(_pickCaptureHint()),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        FilledButton.icon(
                          key: const ValueKey('screen-share-capture'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                          ),
                          onPressed: !_receiver.running || _busy
                              ? null
                              : () => unawaited(_run(_share.capturing ? _share.stop : _share.startCapture)),
                          icon: Icon(_share.capturing ? AppIcons.syncStop : AppIcons.cast, size: AppIconSizes.md),
                          label: Text(i18n(_share.capturing ? 'screen_share_stop' : 'screen_share_enable_capture')),
                        ),
                        if (paired) ...[
                          FilledButton.tonalIcon(
                            key: const ValueKey('screen-share-send'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 42),
                              shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                            ),
                            onPressed: _busy || _share.connected
                                ? null
                                : () => unawaited(
                                    _run(() async {
                                      final client = _client!;
                                      final status = await client.status();
                                      final screen = status['screen'];
                                      if (screen is! Map || screen['receiveAllowed'] != true) {
                                        throw StateError('mirror receiver not armed');
                                      }
                                      await _share.sendTo(
                                        client.screen,
                                        clientOwner: client,
                                        closeClient: client.disconnect,
                                      );
                                    }),
                                  ),
                            icon: const Icon(AppIcons.send, size: AppIconSizes.md),
                            label: Text(i18n('screen_share_send')),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey('screen-share-browser'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 42),
                              shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                            ),
                            onPressed: () => unawaited(AppNavigator.openExternal(_client!.uri)),
                            icon: const Icon(AppIcons.openExternal, size: AppIconSizes.sm),
                            label: Text(i18n('screen_share_browser')),
                          ),
                        ],
                      ],
                    ),
                    if (paired) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        i18n('screen_share_send_hint'),
                        style: context.textStyles.t12.copyWith(color: colors.onSurfaceVariant, height: 1.45),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// True 3×3 directional pad (`↑ ↓ ← → OK`) matching Sheet 10 (`ST-271`).
  Widget _buildDPad(BuildContext context, List<dynamic> available) {
    final colors = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    bool can(String cmd) => !_busy && available.contains(cmd);

    Widget dirButton(String cmd, String label, {bool primary = false}) {
      final enabled = can(cmd);
      const shape = RoundedRectangleBorder(borderRadius: AppRadii.button);
      if (primary) {
        return FilledButton(
          key: ValueKey('remote-cmd-$cmd'),
          style: FilledButton.styleFrom(
            foregroundColor: colors.onPrimary,
            minimumSize: const Size(52, 52),
            padding: EdgeInsets.zero,
            shape: shape,
            textStyle: context.textStyles.t14SemiBold,
          ),
          onPressed: enabled ? () => unawaited(_command(cmd)) : null,
          child: Text(label),
        );
      }
      return OutlinedButton(
        key: ValueKey('remote-cmd-$cmd'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(52, 52),
          padding: EdgeInsets.zero,
          shape: shape,
          textStyle: context.textStyles.t16.emphasis,
        ),
        onPressed: enabled ? () => unawaited(_command(cmd)) : null,
        child: Text(label),
      );
    }

    return Container(
      key: const ValueKey('remote-control-dpad'),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: tokens.surface2,
        borderRadius: AppRadii.card,
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(child: SizedBox(height: 52)),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: dirButton('up', '↑')),
              const SizedBox(width: AppSpacing.xs),
              const Expanded(child: SizedBox(height: 52)),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Expanded(child: dirButton('left', '←')),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: dirButton('ok', 'OK', primary: true)),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: dirButton('right', '→')),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              const Expanded(child: SizedBox(height: 52)),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: dirButton('down', '↓')),
              const SizedBox(width: AppSpacing.xs),
              const Expanded(child: SizedBox(height: 52)),
            ],
          ),
        ],
      ),
    );
  }

  /// Dedicated system navigation & media transport bar matching Sheet 10.
  Widget _buildMediaTransport(
    BuildContext context,
    List<dynamic> available, {
    required bool followed,
    required VoidCallback? onFollow,
  }) {
    bool can(String cmd) => !_busy && available.contains(cmd);

    Widget keyButton(String cmd, String label, {bool primary = false}) {
      final action = cmd == 'follow' ? onFollow : () => unawaited(_command(cmd));
      const shape = RoundedRectangleBorder(borderRadius: AppRadii.button);
      if (primary) {
        return FilledButton(
          key: ValueKey('remote-cmd-$cmd'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            shape: shape,
          ),
          onPressed: can(cmd) ? action : null,
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
      }
      return OutlinedButton(
        key: ValueKey('remote-cmd-$cmd'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          shape: shape,
        ),
        onPressed: can(cmd) ? action : null,
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
    }

    Widget row(List<Widget> buttons) => Row(
      children: [
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.xs),
          Expanded(child: buttons[i]),
        ],
      ],
    );

    return Column(
      key: const ValueKey('remote-control-media'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          i18n('remote_control_media'),
          style: context.textStyles.t12.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        row([keyButton('back', i18n('back')), keyButton('home', i18n('home')), keyButton('refresh', i18n('refresh'))]),
        const SizedBox(height: AppSpacing.xs),
        row([
          keyButton('previous', i18n('previous')),
          keyButton('play', i18n('play'), primary: true),
          keyButton('pause', i18n('pause')),
          keyButton('next', i18n('next')),
        ]),
        const SizedBox(height: AppSpacing.xs),
        row([
          keyButton('fullscreen', i18n('fullscreen')),
          keyButton('danmaku', i18n('danmaku')),
          if (available.contains('follow'))
            keyButton('follow', i18n(followed ? 'followed' : 'follow'), primary: followed),
          keyButton('mute', i18n('mute')),
        ]),
      ],
    );
  }
}
