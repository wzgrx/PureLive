import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// Writes only after the user explicitly chooses Export; tests inject a sink.
typedef WatchJournalSaver = Future<String?> Function(String text);

/// The current local clock, replaceable for calendar-boundary regression tests.
final watchJournalClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The explicit local export destination; this never uploads or opens a share sheet.
final watchJournalSaverProvider = Provider<WatchJournalSaver>((ref) => _saveLocalExport);

Future<String?> _saveLocalExport(String text) async {
  final folder = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'PureLive', 'watch-journal'));
  return (await writeWatchJournalExport(folder, text)).path;
}

/// Reserves a fresh file atomically, including concurrent desktop windows.
Future<File> writeWatchJournalExport(Directory folder, String text, {DateTime? now}) async {
  await folder.create(recursive: true);
  final at = (now ?? DateTime.now()).microsecondsSinceEpoch;
  for (var sequence = 0; ; sequence++) {
    final file = File(p.join(folder.path, 'purelive-watch-$at-$sequence.txt'));
    try {
      await file.create(exclusive: true);
    } on PathExistsException {
      continue;
    }
    try {
      await file.writeAsString(text, flush: true);
      return file;
    } on Object {
      // Only this invocation's exclusively reserved file is removed.
      try {
        await file.delete();
      } on FileSystemException {
        // Keep the original write error.
      }
      rethrow;
    }
  }
}

/// Human-readable local time, without interpreting a platform's clock.
String watchJournalTime(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}

/// Theme-owned caption role, shared by history sizing and its actual text.
TextStyle watchJournalCaptionStyle(BuildContext context) =>
    DefaultTextStyle.of(context).style.merge(context.textStyles.t11).copyWith(height: 1.35).tabular;

/// Measures two caption lines only when the user enabled journal details.
({double height, double width}) watchJournalCaptionMetrics(
  BuildContext context, {
  double maxWidth = double.infinity,
  TextStyle? style,
}) {
  var lineHeight = 0.0;
  var width = 0.0;
  final captionStyle = style == null
      ? watchJournalCaptionStyle(context)
      : DefaultTextStyle.of(context).style.merge(style);
  for (final kind in WatchJournalKind.values) {
    final painter = TextPainter(
      text: TextSpan(text: '${i18n('watch_journal_${kind.name}')} 88-88 88:88', style: captionStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth);
    if (painter.height > lineHeight) lineHeight = painter.height;
    if (painter.width > width) width = painter.width;
    painter.dispose();
  }
  return (height: lineHeight * 2 + 8, width: width + 4);
}

/// Opens the same local journal from settings, history or a room.
Future<void> showWatchJournal(BuildContext context, {LiveStore? store, LiveRoom? room}) => Navigator.of(context)
    .push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WatchJournalPage(store: store, room: room),
      ),
    );

/// Local start/stop observations, with opt-in, calendar filters and safe export.
class WatchJournalPage extends ConsumerStatefulWidget {
  /// Uses the app store by default; [room] restricts the view without networking.
  const new({this.store, this.room, super.key});

  /// Optional injected database, also used by room menus.
  final LiveStore? store;

  /// A local-only room filter.
  final LiveRoom? room;

  @override
  ConsumerState<WatchJournalPage> createState() => _WatchJournalPageState();
}

class _WatchJournalPageState extends ConsumerState<WatchJournalPage> with WidgetsBindingObserver {
  late final LiveStore _store = widget.store ?? ref.read(storeProvider);
  WatchJournalPeriod _period = WatchJournalPeriod.today;
  WatchJournalKind? _kind;
  int _count = 200;
  bool _busy = false;
  late Stream<List<WatchJournalEntry>> _rows;
  DateTime? _since;
  DateTime? _before;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bind();
  }

  void _bind() {
    // Explicit entry/filter/resume/midnight maintenance, never a watch loader.
    unawaited(
      _store.watchJournal.prune().catchError((Object _) {
        if (mounted) AppNavigator.toast(i18n('watch_journal_save_failed'));
      }),
    );
    final now = ref.read(watchJournalClockProvider)().toLocal();
    final (since, before) = _period.range(now);
    _since = since;
    _before = before;
    _rows = _store.watchJournal.watch(
      roomKey: widget.room == null ? null : WatchJournalStore.keyOf(widget.room!),
      since: since,
      before: before,
      kind: _kind,
      count: _count,
    );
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

  Future<void> _clear() async {
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: i18n('watch_journal_clear'),
      message: i18n(widget.room == null ? 'watch_journal_clear_all_confirm' : 'watch_journal_clear_room_confirm'),
      confirmLabel: i18n('clear'),
      danger: true,
      confirmKey: const ValueKey('watch-journal-clear-confirm'),
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await _store.watchJournal.clear(roomKey: widget.room == null ? null : WatchJournalStore.keyOf(widget.room!));
    } on Object {
      if (mounted) AppNavigator.toast(i18n('watch_journal_save_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    if (_busy) return;
    final roomKey = widget.room == null ? null : WatchJournalStore.keyOf(widget.room!);
    final since = _since;
    final before = _before;
    final kind = _kind;
    setState(() => _busy = true);
    try {
      await _store.watchJournal.drained;
      final rows = await _store.watchJournal.list(
        roomKey: roomKey,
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
        for (final reason in WatchStopReason.values)
          'reason.${reason.name}': i18n('watch_journal_reason_${reason.name}'),
      };
      final text = await _buildExport(safe, words);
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
    return _JournalEscape(
      child: Scaffold(
        appBar: settingsPageAppBar(
          context,
          title: i18n('watch_journal_title'),
          actions: [
            IconButton(
              key: const ValueKey('watch-journal-export'),
              tooltip: i18n('watch_journal_export'),
              icon: const Icon(AppIcons.exportFile),
              onPressed: _busy ? null : _export,
            ),
            IconButton(
              key: const ValueKey('watch-journal-clear'),
              tooltip: i18n('watch_journal_clear'),
              icon: const Icon(AppIcons.clearLog),
              onPressed: _busy ? null : _clear,
            ),
          ],
        ),
        body: Align(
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
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (widget.room case final room?)
                              Text(
                                room.displayNick(platformName(room.platform)),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            SettingsSwitchRow(
                              key: const ValueKey('watch-journal-enabled'),
                              title: i18n('watch_journal_enable'),
                              subtitle: enabled ? null : i18n('watch_journal_enable_hint'),
                              icon: AppIcons.settingsLog,
                              value: enabled,
                              onChanged: (v) => unawaited(_write(Settings.watchJournalEnabled, v)),
                            ),
                            ExpansionTile(
                              key: const ValueKey('watch-journal-options'),
                              title: Text(i18n('watch_journal_options')),
                              subtitle: enabled ? null : Text(i18n('watch_journal_needs_enable')),
                              children: [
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
                                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                  child: Text(
                                    i18n('watch_journal_retention_hint'),
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(i18n('watch_journal_time_hint'), style: Theme.of(context).textTheme.bodySmall),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final period in WatchJournalPeriod.values)
                                  ChoiceChip(
                                    key: ValueKey('watch-journal-period-${period.name}'),
                                    label: Text(i18n('watch_journal_period_${period.name}')),
                                    selected: _period == period,
                                    onSelected: (_) => setState(() {
                                      _period = period;
                                      _count = 200;
                                      _bind();
                                    }),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final kind in [null, ...WatchJournalKind.values])
                                  ChoiceChip(
                                    key: ValueKey('watch-journal-kind-${kind?.name ?? 'all'}'),
                                    label: Text(
                                      i18n(kind == null ? 'watch_journal_all_kinds' : 'watch_journal_${kind.name}'),
                                    ),
                                    selected: _kind == kind,
                                    onSelected: (_) => setState(() {
                                      _kind = kind;
                                      _count = 200;
                                      _bind();
                                    }),
                                  ),
                              ],
                            ),
                            if (!enabled)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(i18n('watch_journal_paused_hint')),
                              ),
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
                      const SliverToBoxAdapter(child: Center(child: CircularProgressIndicator()))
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
                      SliverList.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, index) {
                          final event = rows[index];
                          return ListTile(
                            key: ValueKey('watch-journal-row-${event.id}'),
                            leading: const Icon(AppIcons.watchHistory),
                            title: Text(event.label.isEmpty ? platformName(event.platform) : event.label),
                            subtitle: Text(
                              '${i18n('watch_journal_${event.kind.name}')}  ${watchJournalTime(event.at)}'
                              '${event.reason == null ? '' : '\n${i18n('watch_journal_reason_${event.reason!.name}')}'}',
                            ),
                            trailing: Text(platformName(event.platform), style: Theme.of(context).textTheme.bodySmall),
                            isThreeLine: event.reason != null,
                          );
                        },
                      ),
                    if (rows.length >= _count && _count < WatchJournalStore.limit)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: TextButton(
                            onPressed: () => setState(() {
                              _count = (_count + 200).clamp(1, WatchJournalStore.limit);
                              _bind();
                            }),
                            child: Text(i18n('watch_journal_load_more')),
                          ),
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _JournalEscape extends StatelessWidget {
  const new({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      SettingsPane.of(context) ? child : EscapeBack(onEscape: () => Navigator.of(context).maybePop(), child: child);
}

final StreamProviderFamily<bool, ({LiveStore store, BoolSetting setting})> _journalSettingProvider = StreamProvider
    .autoDispose
    .family<bool, ({LiveStore store, BoolSetting setting})>((ref, arg) => arg.store.settings.watch(arg.setting));

Future<String> _buildExport(List<Map<String, Object?>> safe, Map<String, String> words) =>
    Isolate.run(() => _exportText(safe, words));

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

/// Compact local timestamps for the ordinary room information panel.
class WatchJournalSummary extends StatefulWidget {
  /// Watches only two latest indexed observations for [room].
  const new({required this.store, required this.room, this.compact = false, this.captionStyle, super.key});

  /// The local database.
  final LiveStore store;

  /// Resolved local identity, never sent to another service.
  final LiveRoom room;

  /// Two reserved caption lines under a history card, without another button.
  final bool compact;

  /// Optional host caption role; ordinary history retains its existing style.
  final TextStyle? captionStyle;

  @override
  State<WatchJournalSummary> createState() => _WatchJournalSummaryState();
}

class _WatchJournalSummaryState extends State<WatchJournalSummary> {
  late Stream<List<WatchJournalEntry>> _events = widget.store.watchJournal.watchLatest(
    WatchJournalStore.keyOf(widget.room),
  );

  @override
  void didUpdateWidget(WatchJournalSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store || oldWidget.room.identityKey != widget.room.identityKey) {
      _events = widget.store.watchJournal.watchLatest(WatchJournalStore.keyOf(widget.room));
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<WatchJournalEntry>>(
    stream: _events,
    builder: (context, snapshot) {
      final entries = snapshot.data ?? const <WatchJournalEntry>[];
      if (widget.compact) {
        final style = widget.captionStyle ?? watchJournalCaptionStyle(context);
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final kind in WatchJournalKind.values)
                Builder(
                  builder: (context) {
                    final event = entries.where((entry) => entry.kind == kind).firstOrNull;
                    final full = event == null ? '—' : watchJournalTime(event.at);
                    final short = event == null ? '—' : full.substring(5, 16);
                    final prefix = i18n('watch_journal_${kind.name}');
                    return Text(
                      '$prefix $short',
                      key: ValueKey('history-journal-${WatchJournalStore.keyOf(widget.room)}-${kind.name}'),
                      semanticsLabel: '$prefix $full',
                      style: style,
                      softWrap: true,
                    );
                  },
                ),
            ],
          ),
        );
      }
      if (entries.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final entry in entries)
              Text(
                '${i18n('watch_journal_${entry.kind.name}')}：${watchJournalTime(entry.at)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            TextButton.icon(
              icon: const Icon(AppIcons.settingsLog),
              label: Text(i18n('watch_journal_title')),
              onPressed: () => unawaited(showWatchJournal(context, store: widget.store, room: widget.room)),
            ),
          ],
        ),
      );
    },
  );
}
