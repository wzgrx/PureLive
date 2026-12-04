import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/connection_health.dart';
import 'package:pure_live/shared/danmaku/setting_rows.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/settings/settings_text_presenter.dart';
import 'package:pure_live/shared/settings/value_dialogs.dart';

/// Shared optional plans and live telemetry for this app instance only.
class DanmakuConnectionSettings extends ConsumerStatefulWidget {
  /// Creates the same group for ordinary, TV and multi-view settings.
  const new({super.key});
  @override
  ConsumerState<DanmakuConnectionSettings> createState() => _DanmakuConnectionSettingsState();
}

class _DanmakuConnectionSettingsState extends ConsumerState<DanmakuConnectionSettings> {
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
    // notifies the room/controller or rebuilds the setting controls.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _pulse.value = DateTime.now());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _hub?.removeListener(_syncTimer);
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _set<T extends Object>(Setting<T> setting, T value) async {
    try {
      await ref.read(storeProvider).settings.set(setting, value);
      if (mounted && _error) setState(() => _error = false);
    } on Object {
      if (mounted) setState(() => _error = true);
    }
  }

  String _seconds(int value) => i18n('danmaku_connection_seconds', args: {'count': '$value'});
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
      label: seconds ? _seconds : (v) => '$v',
    );
    if (mounted && picked != null) await _set(setting, picked);
  }

  String _clock(int minute) =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
  Future<void> _daily(int minute) async {
    final presenter = SettingsTextPresenter.maybeOf(context);
    int? selected;
    if (presenter != null) {
      var draft = _clock(minute);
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
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
      );
      if (time != null) selected = time.hour * 60 + time.minute;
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
      child: Text(seconds ? _seconds(value) : '$value'),
    ),
  );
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
    DanmakuStatus.idle => i18n('danmaku_connection_idle'),
    DanmakuStatus.connecting => i18n('danmaku_connection_connecting'),
    DanmakuStatus.connected => i18n('danmaku_connection_connected'),
    DanmakuStatus.reconnecting => i18n('danmaku_connection_reconnecting'),
    DanmakuStatus.closed => i18n('danmaku_connection_closed'),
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

  Widget _connection(DanmakuConnectionControl connection) => ValueListenableBuilder(
    valueListenable: connection.health,
    builder: (context, health, _) => Padding(
      key: ValueKey('danmaku-health-${health.id}'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            i18n(
              'danmaku_connection_instance',
              args: {'platform': platformName(health.platform), 'index': '${health.id}'},
            ),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(_status(health.status)),
          Text(
            i18n(
              'danmaku_connection_last',
              args: {
                'time': health.lastMessageAt == null ? i18n('danmaku_connection_never') : _date(health.lastMessageAt!),
              },
            ),
          ),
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
                          'time': '${_date(at)} · ${_seconds(at.difference(now).inSeconds.clamp(0, 86400))}',
                        },
                      ),
              );
            },
          ),
          Text(
            i18n(
              'danmaku_connection_attempts',
              args: {
                'count': '${health.retries}',
                'max': '${ref.read(storeProvider).settings.get(Settings.danmakuConnectionRetryCount)}',
              },
            ),
          ),
          if (health.credentialsUnavailable) Text(i18n('danmaku_connection_credentials')),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: _busy.contains(connection) ? null : () => unawaited(_reconnect(connection)),
                child: Text(i18n('danmaku_connection_now')),
              ),
              TextButton(
                onPressed: health.nextAt == null ? null : connection.cancelNext,
                child: Text(i18n('danmaku_connection_cancel')),
              ),
            ],
          ),
        ],
      ),
    ),
  );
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelGroupTitle(i18n('danmaku_connection_group')),
        PanelCard(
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
                onPressed: managed && daily ? () => unawaited(_daily(minute)) : null,
                child: Text(_clock(minute)),
              ),
            ),
            Padding(padding: const EdgeInsets.all(16), child: Text(i18n('danmaku_connection_quiet_hint'))),
            if (_error) Padding(padding: const EdgeInsets.all(16), child: Text(i18n('danmaku_connection_failed'))),
            if (hub == null)
              Padding(padding: const EdgeInsets.all(16), child: Text(i18n('danmaku_connection_empty')))
            else
              ValueListenableBuilder(
                valueListenable: hub,
                builder: (context, connections, _) => connections.isEmpty
                    ? Padding(padding: const EdgeInsets.all(16), child: Text(i18n('danmaku_connection_empty')))
                    : Column(children: [for (final connection in connections) _connection(connection)]),
              ),
          ],
        ),
      ],
    );
  }
}
