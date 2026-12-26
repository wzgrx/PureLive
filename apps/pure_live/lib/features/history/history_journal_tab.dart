import 'dart:async';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/watch_history/watch_journal_page.dart';

/// Embedded Watch Journal tab inside `HistoryPage` (`BR-073`–`BR-075`):
/// groups settings into [SettingsGroup] cards, uses unified [AppChip] filters,
/// and exposes `exportJournal` / `clearJournal` for the shared AppBar menu.
class HistoryWatchJournalBody extends ConsumerStatefulWidget {
  /// Creates the embedded journal tab.
  const new({this.store, super.key});

  /// Optional injected store (defaults to [storeProvider]).
  final LiveStore? store;

  @override
  ConsumerState<HistoryWatchJournalBody> createState() => HistoryWatchJournalBodyState();
}

/// Public state so `HistoryPage` can trigger export and clear from its `⋮` menu.
class HistoryWatchJournalBodyState extends ConsumerState<HistoryWatchJournalBody> with WidgetsBindingObserver {
  late final LiveStore _store = widget.store ?? ref.read(storeProvider);
  WatchJournalPeriod _period = WatchJournalPeriod.today;
  WatchJournalKind? _kind;
  int _count = 200;
  bool _busy = false;
  bool _optionsExpanded = false;
  late Stream<List<WatchJournalEntry>> _rows;
  DateTime? _since;
  DateTime? _before;
  Timer? _midnight;

  /// Whether export or clear is running.
  bool get busy => _busy;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bind();
  }

  void _bind() {
    unawaited(
      _store.watchJournal.prune().catchError((Object _) {
        if (mounted) AppNavigator.toast(i18n('watch_journal_save_failed'));
      }),
    );
    final now = ref.read(watchJournalClockProvider)().toLocal();
    final (since, before) = _period.range(now);
    _since = since;
    _before = before;
    _rows = _store.watchJournal.watch(since: since, before: before, kind: _kind, count: _count);
    _midnight?.cancel();
    final until = DateTime(now.year, now.month, now.day + 1).difference(now);
    _midnight = Timer(until < const Duration(seconds: 1) ? const Duration(seconds: 1) : until, () {
      if (mounted) setState(_bind);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(_bind);
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _write(BoolSetting setting, bool value) async {
    try {
      await _store.settings.set(setting, value);
    } on Object {
      if (mounted) AppNavigator.toast(i18n('watch_journal_save_failed'));
    }
  }

  /// Clears all local watch journal records after confirmation.
  Future<void> clearJournal() async {
    if (_busy) return;
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: i18n('watch_journal_clear'),
      message: i18n('watch_journal_clear_all_confirm'),
      confirmLabel: i18n('clear'),
      danger: true,
      confirmKey: const ValueKey('watch-journal-clear-confirm'),
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await _store.watchJournal.clear();
    } on Object {
      if (mounted) AppNavigator.toast(i18n('watch_journal_save_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Exports the currently filtered journal rows to a sanitized local file.
  Future<void> exportJournal() async {
    if (_busy) return;
    final since = _since;
    final before = _before;
    final kind = _kind;
    setState(() => _busy = true);
    try {
      await _store.watchJournal.drained;
      final rows = await _store.watchJournal.list(
        since: since,
        before: before,
        kind: kind,
        count: WatchJournalStore.limit,
      );
      final safe = WatchJournalStore.sanitizedExport(rows);
      final words = <String, String>{
        'title': i18n('watch_journal_export_title'),
        'hint': i18n('watch_journal_time_hint'),
        'started': i18n('watch_journal_started'),
        'stopped': i18n('watch_journal_stopped'),
        'room': i18n('watch_journal_anonymous_room'),
        for (final site in safe.map((row) => row['platform']! as String).toSet()) 'platform.$site': platformName(site),
        for (final reason in WatchStopReason.values) 'reason.${reason.name}': _reasonLabel(reason),
      };
      final text = await Isolate.run(() => _exportText(safe, words));
      final path = await ref.read(watchJournalSaverProvider)(text);
      if (mounted && path != null) AppNavigator.toast(i18n('watch_journal_export_saved', args: {'path': path}));
    } on Object {
      if (mounted) AppNavigator.toast(i18n('watch_journal_export_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled =
        ref.watch(_journalSettingProvider((store: _store, setting: Settings.watchJournalEnabled))).value ??
        _store.watchJournal.enabled;
    final starts =
        ref.watch(_journalSettingProvider((store: _store, setting: Settings.watchJournalStarts))).value ??
        _store.settings.get(Settings.watchJournalStarts);
    final stops =
        ref.watch(_journalSettingProvider((store: _store, setting: Settings.watchJournalStops))).value ??
        _store.settings.get(Settings.watchJournalStops);
    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: StreamBuilder<List<WatchJournalEntry>>(
          stream: _rows,
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <WatchJournalEntry>[];
            return CustomScrollView(
              key: const ValueKey('watch-journal-scroll'),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SettingsGroup(
                          first: true,
                          children: [
                            SettingsSwitchRow(
                              key: const ValueKey('watch-journal-enabled'),
                              title: i18n('watch_journal_enable'),
                              subtitle: enabled ? null : i18n('watch_journal_enable_hint'),
                              icon: AppIcons.settingsLog,
                              value: enabled,
                              onChanged: (v) => unawaited(_write(Settings.watchJournalEnabled, v)),
                            ),
                            SettingsRow(
                              key: const ValueKey('watch-journal-options'),
                              title: i18n('watch_journal_options'),
                              subtitle: enabled ? null : i18n('watch_journal_needs_enable'),
                              stackTrailing: false,
                              trailing: Icon(
                                _optionsExpanded ? AppIcons.foldUp : AppIcons.dropDown,
                                size: 20,
                                color: tokens.inkSecondary,
                              ),
                              onTap: () => setState(() => _optionsExpanded = !_optionsExpanded),
                            ),
                            if (_optionsExpanded) ...[
                              SettingsSwitchRow(
                                key: const ValueKey('watch-journal-starts'),
                                title: i18n('watch_journal_record_starts'),
                                value: starts,
                                onChanged: (v) => unawaited(_write(Settings.watchJournalStarts, v)),
                              ),
                              SettingsSwitchRow(
                                key: const ValueKey('watch-journal-stops'),
                                title: i18n('watch_journal_record_stops'),
                                value: stops,
                                onChanged: (v) => unawaited(_write(Settings.watchJournalStops, v)),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                                child: Text(i18n('watch_journal_retention_hint'), style: styles.t12Muted),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(i18n('watch_journal_time_hint'), style: styles.t12Muted),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            for (final period in WatchJournalPeriod.values)
                              AppChip(
                                key: ValueKey('watch-journal-period-${period.name}'),
                                label: _periodLabel(period),
                                selected: _period == period,
                                onSelected: () => setState(() {
                                  _period = period;
                                  _count = 200;
                                  _bind();
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            for (final kind in [null, ...WatchJournalKind.values])
                              AppChip(
                                key: ValueKey('watch-journal-kind-${kind?.name ?? 'all'}'),
                                label: kind == null ? i18n('watch_journal_all_kinds') : _kindLabel(kind),
                                selected: _kind == kind,
                                onSelected: () => setState(() {
                                  _kind = kind;
                                  _count = 200;
                                  _bind();
                                }),
                              ),
                          ],
                        ),
                        if (!enabled) ...[
                          const SizedBox(height: AppSpacing.sm),
                          StatusBanner(
                            key: const ValueKey('watch-journal-paused-banner'),
                            kind: StatusBannerKind.info,
                            text: i18n('watch_journal_paused_hint'),
                            margin: EdgeInsets.zero,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (snapshot.hasError)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: AppStatusView(
                      type: AppStatusType.error,
                      title: i18n('watch_journal_load_failed'),
                      buttonText: i18n('retry'),
                      onButtonPressed: () => setState(_bind),
                    ),
                  )
                else if (!snapshot.hasData)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(AppSpacing.xl),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  )
                else if (rows.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: AppStatusView(
                      type: AppStatusType.empty,
                      title: i18n('watch_journal_empty'),
                      subtitle: i18n('watch_journal_empty_hint'),
                      icon: AppIcons.watchHistory,
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    sliver: SliverList.separated(
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.xs),
                      itemBuilder: (context, index) => _JournalEntryCard(event: rows[index]),
                    ),
                  ),
                if (rows.length >= _count && _count < WatchJournalStore.limit)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: TextButton(
                        onPressed: () => setState(() {
                          _count = (_count + 200).clamp(1, WatchJournalStore.limit);
                          _bind();
                        }),
                        child: Text(i18n('watch_journal_load_more')),
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _JournalEntryCard extends StatelessWidget {
  const new({required this.event});

  final WatchJournalEntry event;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;
    final started = event.kind == WatchJournalKind.started;
    final badgeColor = started ? tokens.success : tokens.inkSecondary;
    final platform = platformName(event.platform);
    return DecoratedBox(
      key: ValueKey('watch-journal-row-${event.id}'),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: AppRadii.md,
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: PlatformLogo(event.platform, size: 20)),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          event.label.isEmpty ? platform : event.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: styles.t14.emphasis,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Text(platform, style: styles.t12Muted),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xxs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(_kindLabel(event.kind), style: styles.t12.emphasis.copyWith(color: badgeColor)),
                      Text(watchJournalTime(event.at), style: styles.t12Muted.tabular),
                    ],
                  ),
                  if (event.reason case final reason?) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(_reasonLabel(reason), style: styles.t12Muted),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final StreamProviderFamily<bool, ({LiveStore store, BoolSetting setting})> _journalSettingProvider = StreamProvider
    .autoDispose
    .family<bool, ({LiveStore store, BoolSetting setting})>((ref, arg) => arg.store.settings.watch(arg.setting));

String _periodLabel(WatchJournalPeriod period) => switch (period) {
  WatchJournalPeriod.today => i18n('watch_journal_period_today'),
  WatchJournalPeriod.week => i18n('watch_journal_period_week'),
  WatchJournalPeriod.month => i18n('watch_journal_period_month'),
  WatchJournalPeriod.quarter => i18n('watch_journal_period_quarter'),
  WatchJournalPeriod.all => i18n('watch_journal_period_all'),
};

String _kindLabel(WatchJournalKind kind) => switch (kind) {
  WatchJournalKind.started => i18n('watch_journal_started'),
  WatchJournalKind.stopped => i18n('watch_journal_stopped'),
};

String _reasonLabel(WatchStopReason reason) => switch (reason) {
  WatchStopReason.closed => i18n('watch_journal_reason_closed'),
  WatchStopReason.completed => i18n('watch_journal_reason_completed'),
  WatchStopReason.exitRequested => i18n('watch_journal_reason_exitRequested'),
  WatchStopReason.failed => i18n('watch_journal_reason_failed'),
  WatchStopReason.interrupted => i18n('watch_journal_reason_interrupted'),
  WatchStopReason.offline => i18n('watch_journal_reason_offline'),
};

String _exportText(List<Map<String, Object?>> rows, Map<String, String> words) {
  final lines = <String>[words['title']!, words['hint']!];
  for (final row in rows) {
    final at = DateTime.parse(row['at']! as String);
    final platform = words['platform.${row['platform']}'] ?? row['platform'];
    final reason = words['reason.${row['reason']}'];
    lines.add(
      '${watchJournalTime(at)}  $platform  ${words['room']} ${row['room']}  ${words[row['kind']]}'
      '${reason == null ? '' : '  $reason'}',
    );
  }
  return '${lines.join('\n')}\n';
}
