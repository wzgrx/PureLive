import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/connection_health.dart';
import 'package:pure_live/shared/danmaku/setting_rows.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/settings/settings_text_presenter.dart';
import 'package:pure_live/shared/settings/value_dialogs.dart';

String _formatSeconds(int value) => i18n('danmaku_connection_seconds', args: {'count': '$value'});

String _formatClock(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

/// Live danmaku connection diagnostics and manual controls (RM-079):
/// exported for `PlaybackInfoPanel` so developer telemetry stays out of
/// everyday danmaku viewer settings.
class DanmakuConnectionDiagnosticsCard extends ConsumerStatefulWidget {
  /// Creates the live diagnostics card.
  const new({this.showEmpty = true, super.key});

  /// Shows the empty-state caption when there are no active connections.
  final bool showEmpty;

  @override
  ConsumerState<DanmakuConnectionDiagnosticsCard> createState() => _DanmakuConnectionDiagnosticsCardState();
}

class _DanmakuConnectionDiagnosticsCardState extends ConsumerState<DanmakuConnectionDiagnosticsCard> {
  final ValueNotifier<DateTime> _pulse = ValueNotifier(DateTime.now());
  final _busy = <DanmakuConnectionControl>{};
  Timer? _timer;
  DanmakuConnectionHub? _hub;
  bool _error = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTimer();
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (!mounted ||
        (_hub?.value.isEmpty ?? true) ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    // Only the health subtree listens to this local second tick. It never
    // notifies the room/controller or rebuilds setting controls.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _pulse.value = DateTime.now());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _hub?.removeListener(_syncTimer);
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _reconnect(DanmakuConnectionControl connection) async {
    if (!_busy.add(connection)) return;
    setState(() {});
    try {
      await connection.reconnectNow();
      if (mounted && _error) setState(() => _error = false);
    } on Object {
      if (mounted) setState(() => _error = true);
    } finally {
      _busy.remove(connection);
      if (mounted) setState(() {});
    }
  }

  String _status(DanmakuStatus status) => switch (status) {
    DanmakuStatus.connected => i18n('danmaku_connection_connected'),
    DanmakuStatus.connecting => i18n('danmaku_connection_connecting'),
    DanmakuStatus.reconnecting => i18n('danmaku_connection_reconnecting'),
    DanmakuStatus.closed => i18n('danmaku_connection_closed'),
    DanmakuStatus.idle => i18n('danmaku_connection_idle'),
  };

  Color _statusDotColor(DanmakuStatus status, LiveColorTokens tokens) => switch (status) {
    DanmakuStatus.connected => tokens.success,
    DanmakuStatus.connecting || DanmakuStatus.reconnecting => tokens.warning,
    DanmakuStatus.closed || DanmakuStatus.idle => tokens.inkMuted,
  };

  String _action(DanmakuConnectionAction action) => switch (action) {
    DanmakuConnectionAction.retry => i18n('danmaku_connection_retry_action'),
    DanmakuConnectionAction.periodic => i18n('danmaku_connection_periodic_action'),
    DanmakuConnectionAction.countdown => i18n('danmaku_connection_countdown_action'),
    DanmakuConnectionAction.daily => i18n('danmaku_connection_daily_action'),
    DanmakuConnectionAction.manual => i18n('danmaku_connection_manual_action'),
  };

  String _date(DateTime at) {
    final local = at.toLocal();
    return '${local.month}-${local.day} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}:${local.second.toString().padLeft(2, '0')}';
  }

  Widget _connection(BuildContext context, DanmakuConnectionControl connection) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final metaStyle = theme.textTheme.bodySmall?.regular.tabular.copyWith(color: tokens.inkSecondary);
    return ValueListenableBuilder(
      valueListenable: connection.health,
      builder: (context, health, _) {
        final dotColor = _statusDotColor(health.status, tokens);
        return Padding(
          key: ValueKey('danmaku-health-${health.id}'),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                    child: const SizedBox.square(dimension: 8),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      i18n(
                        'danmaku_connection_instance',
                        args: {'platform': platformName(health.platform), 'index': '${health.id}'},
                      ),
                      style: theme.textTheme.titleSmall?.emphasis.copyWith(color: tokens.ink),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(color: dotColor.withValues(alpha: 0.14), borderRadius: AppRadii.pill),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 2),
                      child: Text(
                        _status(health.status),
                        style: theme.textTheme.labelSmall?.emphasis.copyWith(color: dotColor),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                i18n(
                  'danmaku_connection_last',
                  args: {
                    'time': health.lastMessageAt == null
                        ? i18n('danmaku_connection_never')
                        : _date(health.lastMessageAt!),
                  },
                ),
                style: metaStyle,
              ),
              const SizedBox(height: 2),
              ValueListenableBuilder(
                valueListenable: _pulse,
                builder: (context, now, _) {
                  final at = health.nextAt;
                  return Text(
                    at == null || health.nextAction == null
                        ? i18n('danmaku_connection_none')
                        : i18n(
                            'danmaku_connection_next',
                            args: {
                              'action': _action(health.nextAction!),
                              'time': '${_date(at)} · ${_formatSeconds(at.difference(now).inSeconds.clamp(0, 86400))}',
                            },
                          ),
                    style: metaStyle,
                  );
                },
              ),
              const SizedBox(height: 2),
              Text(
                i18n(
                  'danmaku_connection_attempts',
                  args: {
                    'count': '${health.retries}',
                    'max': '${ref.read(storeProvider).settings.get(Settings.danmakuConnectionRetryCount)}',
                  },
                ),
                style: metaStyle,
              ),
              if (health.credentialsUnavailable) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  i18n('danmaku_connection_credentials'),
                  style: theme.textTheme.bodySmall?.copyWith(color: tokens.warning),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy.contains(connection) ? null : () => unawaited(_reconnect(connection)),
                    icon: const Icon(AppIcons.refresh, size: AppIconSizes.sm),
                    label: Text(i18n('danmaku_connection_now')),
                  ),
                  TextButton(
                    onPressed: health.nextAt == null ? null : connection.cancelNext,
                    child: Text(i18n('danmaku_connection_cancel')),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final hub = danmakuConnectionHubOf(ref.watch(danmakuProvider));
    if (!identical(hub, _hub)) {
      _hub?.removeListener(_syncTimer);
      _hub = hub;
      _hub?.addListener(_syncTimer);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncTimer();
      });
    }
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final emptyNote = Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Text(
        i18n('danmaku_connection_empty'),
        style: theme.textTheme.bodyMedium?.copyWith(color: tokens.inkSecondary),
      ),
    );
    if (hub == null) {
      if (!widget.showEmpty) return const SizedBox.shrink();
      return PanelCard(
        key: const ValueKey('danmaku-connection-diagnostics-card'),
        margin: EdgeInsets.zero,
        children: [emptyNote],
      );
    }
    return ValueListenableBuilder(
      valueListenable: hub,
      builder: (context, connections, _) {
        if (connections.isEmpty && !widget.showEmpty) return const SizedBox.shrink();
        return PanelCard(
          key: const ValueKey('danmaku-connection-diagnostics-card'),
          margin: EdgeInsets.zero,
          children: [
            if (_error)
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
                child: Text(
                  i18n('danmaku_connection_failed'),
                  style: theme.textTheme.bodyMedium?.copyWith(color: tokens.error),
                ),
              ),
            if (connections.isEmpty)
              emptyNote
            else
              for (final connection in connections) _connection(context, connection),
          ],
        );
      },
    );
  }
}

/// Shared optional reconnect policy plans (and optional live telemetry) for
/// this app instance only.
class DanmakuConnectionSettings extends ConsumerStatefulWidget {
  /// Creates the group for ordinary, TV and multi-view settings.
  const new({this.showDiagnostics = true, this.showTitle = true, this.margin, super.key});

  /// Whether to render the live [DanmakuConnectionDiagnosticsCard] below the
  /// policy controls. Set to false in the 3-Tab viewer drawer because live
  /// diagnostics live inside `PlaybackInfoPanel` (RM-079).
  final bool showDiagnostics;

  /// Whether to show the outer [PanelGroupTitle].
  final bool showTitle;

  /// Optional outer card margin override.
  final EdgeInsetsGeometry? margin;

  @override
  ConsumerState<DanmakuConnectionSettings> createState() => _DanmakuConnectionSettingsState();
}

class _DanmakuConnectionSettingsState extends ConsumerState<DanmakuConnectionSettings> {
  bool _error = false;

  Future<void> _set<T extends Object>(Setting<T> setting, T value) async {
    try {
      await ref.read(storeProvider).settings.set(setting, value);
      if (mounted && _error) setState(() => _error = false);
    } on Object {
      if (mounted) setState(() => _error = true);
    }
  }

  Future<void> _number(
    IntSetting setting,
    String title,
    int current,
    int min,
    int max,
    List<int> presets, {
    bool seconds = true,
  }) async {
    final picked = await showNumberDialog(
      context: context,
      title: title,
      current: current,
      presets: presets,
      min: min,
      max: max,
      label: seconds ? _formatSeconds : (v) => '$v',
    );
    if (mounted && picked != null) await _set(setting, picked);
  }

  Future<void> _daily(int minute) async {
    final presenter = SettingsTextPresenter.maybeOf(context);
    int? selected;
    if (presenter != null) {
      var draft = _formatClock(minute);
      while (mounted) {
        final text = await presenter.prompt(
          context,
          title: i18n('danmaku_connection_time_format'),
          initial: draft,
          maxLength: 5,
        );
        if (!mounted || text == null) return;
        final match = RegExp(r'^([01][0-9]|2[0-3]):([0-5][0-9])$').firstMatch(text.trim());
        if (match != null) {
          selected = int.parse(match[1]!) * 60 + int.parse(match[2]!);
          break;
        }
        draft = text;
      }
    } else {
      selected = await showAppDialog<int>(
        context: context,
        builder: (_) => _DailyTimeDialog(initialMinute: minute),
      );
    }
    if (mounted && selected != null) await _set(Settings.danmakuConnectionDailyMinute, selected);
  }

  Widget _numberRow(
    String key,
    String title,
    IntSetting setting,
    int value,
    int min,
    int max,
    List<int> presets, {
    required bool enabled,
    bool seconds = true,
  }) => SettingRow(
    settingKey: key,
    title: title,
    enabled: enabled,
    trailing: TextButton(
      key: ValueKey('danmaku-number-$key'),
      onPressed: enabled ? () => unawaited(_number(setting, title, value, min, max, presets, seconds: seconds)) : null,
      child: Text(seconds ? _formatSeconds(value) : '$value', style: const TextStyle().tabular),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final managed = watchSetting(ref, Settings.danmakuConnectionManaged);
    final retry = watchSetting(ref, Settings.danmakuConnectionRetryEnabled);
    final count = watchSetting(ref, Settings.danmakuConnectionRetryCount);
    final retrySeconds = watchSetting(ref, Settings.danmakuConnectionRetrySeconds);
    final periodic = watchSetting(ref, Settings.danmakuConnectionPeriodicEnabled);
    final periodicSeconds = watchSetting(ref, Settings.danmakuConnectionPeriodicSeconds);
    final countdown = watchSetting(ref, Settings.danmakuConnectionCountdownEnabled);
    final countdownSeconds = watchSetting(ref, Settings.danmakuConnectionCountdownSeconds);
    final daily = watchSetting(ref, Settings.danmakuConnectionDailyEnabled);
    final minute = watchSetting(ref, Settings.danmakuConnectionDailyMinute);
    final cardMargin = widget.margin ?? const EdgeInsets.symmetric(horizontal: AppSpacing.sm);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showTitle) PanelGroupTitle(i18n('danmaku_connection_group')),
        PanelCard(
          margin: cardMargin,
          children: [
            SettingSwitchRow(
              settingKey: 'connectionManaged',
              title: i18n('danmaku_connection_managed'),
              subtitle: i18n('danmaku_connection_managed_desc'),
              value: managed,
              onChanged: (v) => unawaited(_set(Settings.danmakuConnectionManaged, v)),
            ),
            SettingSwitchRow(
              settingKey: 'connectionRetry',
              title: i18n('danmaku_connection_retry'),
              value: retry,
              onChanged: managed ? (v) => unawaited(_set(Settings.danmakuConnectionRetryEnabled, v)) : null,
            ),
            _numberRow(
              'connectionRetryCount',
              i18n('danmaku_connection_retry_count'),
              Settings.danmakuConnectionRetryCount,
              count,
              1,
              20,
              [1, 3, 5, 10, 20],
              enabled: managed && retry,
              seconds: false,
            ),
            _numberRow(
              'connectionRetrySeconds',
              i18n('danmaku_connection_retry_seconds'),
              Settings.danmakuConnectionRetrySeconds,
              retrySeconds,
              5,
              300,
              [5, 15, 30, 60],
              enabled: managed && retry,
            ),
            SettingSwitchRow(
              settingKey: 'connectionPeriodic',
              title: i18n('danmaku_connection_periodic'),
              value: periodic,
              onChanged: managed ? (v) => unawaited(_set(Settings.danmakuConnectionPeriodicEnabled, v)) : null,
            ),
            _numberRow(
              'connectionPeriodicSeconds',
              i18n('danmaku_connection_periodic_seconds'),
              Settings.danmakuConnectionPeriodicSeconds,
              periodicSeconds,
              60,
              86400,
              [60, 300, 600, 1800, 3600],
              enabled: managed && periodic,
            ),
            SettingSwitchRow(
              settingKey: 'connectionCountdown',
              title: i18n('danmaku_connection_countdown'),
              value: countdown,
              onChanged: managed ? (v) => unawaited(_set(Settings.danmakuConnectionCountdownEnabled, v)) : null,
            ),
            _numberRow(
              'connectionCountdownSeconds',
              i18n('danmaku_connection_countdown_seconds'),
              Settings.danmakuConnectionCountdownSeconds,
              countdownSeconds,
              10,
              86400,
              [10, 60, 300, 600],
              enabled: managed && countdown,
            ),
            SettingSwitchRow(
              settingKey: 'connectionDaily',
              title: i18n('danmaku_connection_daily'),
              value: daily,
              subtitle: i18n('danmaku_connection_daily_hint'),
              onChanged: managed ? (v) => unawaited(_set(Settings.danmakuConnectionDailyEnabled, v)) : null,
            ),
            SettingRow(
              settingKey: 'connectionDailyTime',
              title: i18n('danmaku_connection_daily_time'),
              enabled: managed && daily,
              trailing: TextButton(
                key: const ValueKey('danmaku-connection-daily-time'),
                onPressed: managed && daily ? () => unawaited(_daily(minute)) : null,
                child: Text(_formatClock(minute), style: const TextStyle().tabular),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(
                i18n('danmaku_connection_quiet_hint'),
                style: theme.textTheme.bodySmall?.copyWith(color: tokens.inkSecondary),
              ),
            ),
            if (_error)
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
                child: Text(
                  i18n('danmaku_connection_failed'),
                  style: theme.textTheme.bodyMedium?.copyWith(color: tokens.error),
                ),
              ),
          ],
        ),
        if (widget.showDiagnostics) ...[
          const SizedBox(height: AppSpacing.sm),
          Padding(padding: cardMargin, child: const DanmakuConnectionDiagnosticsCard()),
        ],
      ],
    );
  }
}

/// Dark-aware 24-hour HH:mm dialog replacing raw Material `showTimePicker`
/// so daily reconnect time works cleanly in Forced-Dark fullscreen overlays.
class _DailyTimeDialog extends StatefulWidget {
  const new({required this.initialMinute});

  final int initialMinute;

  @override
  State<_DailyTimeDialog> createState() => _DailyTimeDialogState();
}

class _DailyTimeDialogState extends State<_DailyTimeDialog> {
  static final RegExp _pattern = RegExp(r'^([01]?[0-9]|2[0-3]):([0-5][0-9])$');
  late final TextEditingController _controller = TextEditingController(text: _formatClock(widget.initialMinute));
  late int _hour = (widget.initialMinute ~/ 60).clamp(0, 23);
  late int _minute = (widget.initialMinute % 60).clamp(0, 59);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setTime(int hour, int minute) {
    setState(() {
      _hour = hour.clamp(0, 23);
      _minute = minute.clamp(0, 59);
      _error = null;
      _controller.text = _formatClock(_hour * 60 + _minute);
    });
  }

  void _submit() {
    final match = _pattern.firstMatch(_controller.text.trim());
    if (match == null) {
      setState(() => _error = i18n('danmaku_connection_time_format'));
      return;
    }
    final minutes = int.parse(match[1]!) * 60 + int.parse(match[2]!);
    Navigator.of(context).pop(minutes);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    return AppModalDialog(
      key: const ValueKey('danmaku-daily-time-dialog'),
      title: i18n('danmaku_connection_daily_time'),
      icon: AppIcons.liveDuration,
      onEnter: _submit,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('danmaku-daily-time-input'),
            controller: _controller,
            maxLength: 5,
            textInputAction: TextInputAction.done,
            onChanged: (value) {
              final match = _pattern.firstMatch(value.trim());
              setState(() {
                _error = null;
                if (match != null) {
                  _hour = int.parse(match[1]!);
                  _minute = int.parse(match[2]!);
                }
              });
            },
            onSubmitted: (_) => _submit(),
            style: theme.textTheme.titleMedium?.emphasis.tabular,
            decoration: dialogFieldDecoration(
              context,
              hint: '21:30',
              helper: i18n('danmaku_connection_time_format'),
              error: _error,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CountButton(
                key: const ValueKey('danmaku-daily-hour'),
                minValue: 0,
                maxValue: 23,
                selectedValue: _hour,
                onChanged: (h) => _setTime(h, _minute),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: Text(':', style: theme.textTheme.titleMedium?.emphasis.copyWith(color: tokens.ink)),
              ),
              CountButton(
                key: const ValueKey('danmaku-daily-minute'),
                minValue: 0,
                maxValue: 59,
                selectedValue: _minute,
                onChanged: (m) => _setTime(_hour, m),
              ),
            ],
          ),
        ],
      ),
      actions: [
        const DialogCancelButton(),
        DialogActionButton(key: const ValueKey('danmaku-daily-time-save'), label: i18n('confirm'), onPressed: _submit),
      ],
    );
  }
}
