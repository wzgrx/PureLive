import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_record/live_record.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/record/record_actions.dart';
import 'package:pure_live/shared/record/record_look.dart';
import 'package:pure_live/shared/record/record_state.dart';
import 'package:pure_live/shared/record/record_status_card.dart';
import 'package:pure_live/shared/record/saved_file.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

/// What a card's buttons do (the page owns the recorder).
final class RecorderCardActions {
  /// Creates the actions.
  const new({
    required this.open,
    required this.again,
    required this.startNow,
    required this.stop,
    required this.remove,
    required this.setAuto,
    required this.limit,
    required this.folder,
    required this.reason,
    required this.failed,
  });

  /// Opens the room ("进入直播间", a tap on the card).
  final void Function(RecordTask task) open;

  /// "开始录制", "再录一次": a new session (3.x `forceStartTask`).
  final Future<void> Function(RecordTask task) again;

  /// "现在就录", "重试" (3.x's 立即检测 and 重试, also `forceStartTask`).
  final Future<void> Function(RecordTask task) startNow;

  /// "停止录制", "取消".
  final Future<void> Function(RecordTask task) stop;

  /// "删除任务": stops (and saves) the task, then removes it.
  final Future<void> Function(RecordTask task) remove;

  /// "开播自动录" on or off.
  final Future<void> Function(RecordTask task, {required bool on}) setAuto;

  /// "改上限": the recording settings.
  final VoidCallback limit;

  /// "打开文件夹" of a saved recording.
  final void Function(RecordTask task) folder;

  /// "查看原因".
  final void Function(BuildContext context, RecordTask task) reason;

  /// An action threw.
  final VoidCallback failed;
}

/// What the card's layout depends on: the status facts and the head.
typedef _CardView = ({
  RecordCardFacts facts,
  String nick,
  String title,
  String cover,
  String platform,
  String audience,
  bool auto,
  String? output,
});

/// The entries of a card's menu (U.7a c4).
enum _CardMenu {
  /// "进入直播间".
  open,

  /// "开播自动录" (a switch).
  auto,

  /// "删除任务".
  delete,
}

/// One task of the recording centre (`BR-091`–`BR-093`): flattened single-layer
/// L1 surface card (`12 px` radius + `1 px` hairline) containing the header,
/// a hairline divider, and the inline status & actions section (no nested card
/// inside a card). A tap opens the room; a long press, right click or "⋮" opens
/// the menu.
class RecorderTaskCard extends StatefulWidget {
  /// Creates the card of the task [taskId].
  const new({
    required this.taskId,
    required this.task,
    required this.facts,
    required this.changes,
    required this.chatCount,
    required this.actions,
    this.wide = false,
    this.now,
    this.subtitleJob,
    this.onExportSubtitles,
    super.key,
  });

  /// The task's id.
  final String taskId;

  /// The task as it is now (null once removed).
  final RecordTask? Function() task;

  /// The status card's facts of a task.
  final RecordCardFacts Function(RecordTask task) facts;

  /// Announces the recorder's and the settings' changes.
  final Listenable changes;

  /// The chat lines saved for a task.
  final int Function(RecordTask task) chatCount;

  /// The buttons.
  final RecorderCardActions actions;

  /// Optional decoupled bilingual `.srt` post-processing state.
  final RecordingSubtitleJobState? subtitleJob;

  /// Optional callback triggering decoupled `.srt` export for a completed MP4.
  final void Function(RecordTask task, String outputPath)? onExportSubtitles;

  /// A wide page: the larger cover (160×90 instead of 96×54).
  final bool wide;

  /// The clock; a fixed one (tests) does not tick.
  final DateTime Function()? now;

  @override
  State<RecorderTaskCard> createState() => _RecorderTaskCardState();
}

class _RecorderTaskCardState extends State<RecorderTaskCard> {
  final _menu = GlobalKey<AppMenuButtonState<_CardMenu>>();
  bool _acting = false;

  /// Whether the last recording's file is there, asked in the background
  /// (B09 c6: never synchronous `File.existsSync` on the UI thread).
  late final SavedFileCheck _output = SavedFileCheck(() {
    if (mounted) setState(() {});
  });

  @override
  void dispose() {
    _output.dispose();
    super.dispose();
  }

  _CardView? _view() {
    final task = widget.task();
    if (task == null) return null;
    final audience = task.watching.trim();
    return (
      facts: widget.facts(task),
      nick: task.nick.trim().isNotEmpty ? task.nick.trim() : task.roomId,
      title: task.title.trim().isNotEmpty ? task.title.trim() : task.roomId,
      cover: normalizeImageUrl(task.cover),
      platform: task.platform,
      audience: audience.isEmpty || audience == '0'
          ? ''
          : '${audienceLabel(task.audienceMetricType)} ${readableAudience(audience)}',
      auto: autoRecordOn(task),
      output: task.lastOutputPath,
    );
  }

  Future<void> _run(Future<void> Function(RecordTask task) action) async {
    final task = widget.task();
    if (task == null || _acting) return;
    setState(() => _acting = true);
    try {
      await action(task);
    } on Object {
      widget.actions.failed();
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  void _showMenu() => unawaited(_menu.currentState?.show());

  void _onMenu(_CardMenu entry) {
    final task = widget.task();
    if (task == null) return;
    switch (entry) {
      case _CardMenu.open:
        widget.actions.open(task);
      case _CardMenu.auto:
        unawaited(_run((task) => widget.actions.setAuto(task, on: !autoRecordOn(task))));
      case _CardMenu.delete:
        unawaited(_confirmDelete(task));
    }
  }

  Future<void> _confirmDelete(RecordTask task) async {
    final name = [
      task.nick,
      task.title,
      task.roomId,
    ].map((value) => value.trim()).firstWhere((value) => value.isNotEmpty, orElse: () => '--');
    final ok = await showAppConfirmDialog(
      context: context,
      key: const ValueKey('recorder-delete-dialog'),
      title: i18n('recorder_delete_title', args: {'name': name}),
      message: i18n('recorder_delete_body'),
      confirmLabel: i18n('delete'),
      danger: true,
      confirmKey: const ValueKey('recorder-delete-confirm'),
    );
    if (ok) await _run(widget.actions.remove);
  }

  List<AppMenuEntry<_CardMenu>> _menuItems() => [
    AppMenuEntry(
      key: const ValueKey('recorder-menu-open'),
      value: _CardMenu.open,
      icon: AppIcons.enterRoom,
      label: i18n('room_open'),
    ),
    AppMenuEntry(
      key: const ValueKey('recorder-menu-auto'),
      value: _CardMenu.auto,
      icon: AppIcons.autoRecord,
      label: i18n('record_panel_auto_switch'),
      switchValue: autoRecordOn(widget.task()),
      switchKey: const ValueKey('recorder-menu-auto-switch'),
    ),
    AppMenuEntry(
      key: const ValueKey('recorder-menu-delete'),
      value: _CardMenu.delete,
      icon: AppIcons.delete,
      label: i18n('recorder_delete_task'),
      danger: true,
      divider: true,
    ),
  ];

  @override
  Widget build(BuildContext context) => ListenableSelector<_CardView?>(
    listenable: widget.changes,
    selector: _view,
    builder: (context, view, _) {
      if (view == null) return const SizedBox.shrink();
      final tokens = LiveColorTokens.of(context);
      final actions = widget.actions;
      void run(Future<void> Function(RecordTask task) action) => unawaited(_run(action));
      final output = _output.saved(view.output);
      return Material(
        color: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.md,
          side: BorderSide(color: tokens.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('recorder-card-${widget.taskId}'),
          borderRadius: AppRadii.md,
          onTap: () {
            if (widget.task() case final task?) actions.open(task);
          },
          onLongPress: _showMenu,
          onSecondaryTap: _showMenu,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Head(view: view, wide: widget.wide),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                    ),
                    _FlattenedRecordStatus(
                      facts: view.facts,
                      changes: widget.changes,
                      task: widget.task,
                      chatCount: widget.chatCount,
                      acting: _acting,
                      now: widget.now,
                      onStart: () => run(actions.again),
                      onStartTask: () => run(actions.startNow),
                      onStop: () => run(actions.stop),
                      onLimit: actions.limit,
                      onPlay: output != null ? () => unawaited(playRecording(output)) : null,
                      onFolder: () {
                        if (widget.task() case final task?) actions.folder(task);
                      },
                      onReason: () {
                        if (widget.task() case final task?) actions.reason(context, task);
                      },
                    ),
                    if (output != null && widget.onExportSubtitles != null)
                      RecordingSubtitleCardSection(
                        job: widget.subtitleJob,
                        onStartExport: () {
                          if (widget.task() case final task?) widget.onExportSubtitles!(task, output);
                        },
                      ),
                  ],
                ),
              ),
              Positioned(
                top: 2,
                right: 2,
                child: SizedBox.square(dimension: 48, child: Center(child: _menuButton())),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _menuButton() => AppMenuButton<_CardMenu>(
    key: _menu,
    tooltip: i18n('more'),
    icon: const Icon(AppIcons.more, size: 22),
    entries: _menuItems,
    onSelected: _onMenu,
  );
}

/// The card's head (U.7a c3): cover, the streamer with "自动录", the title,
/// the platform and the audience; room for "⋮" at the top right.
class _Head extends StatelessWidget {
  const new({required this.view, required this.wide});

  final _CardView view;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final secondary = scheme.onSurfaceVariant;
    final (width, height) = wide ? (160.0, 90.0) : (96.0, 54.0);
    Widget blank(BuildContext _) => ColoredBox(color: scheme.surfaceContainerHighest);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: AppRadii.sm,
          child: SizedBox(
            key: const ValueKey('recorder-card-cover'),
            width: width,
            height: height,
            child: view.cover.isEmpty
                ? blank(context)
                : LiveNetworkImage(
                    url: view.cover,
                    placeholder: blank,
                    error: blank,
                    memCacheWidth: (width * 2).round(),
                  ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      view.nick,
                      key: const ValueKey('recorder-card-nick'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.emphasis.copyWith(color: scheme.onSurface),
                    ),
                  ),
                  if (view.auto) ...[const SizedBox(width: 6), const _AutoPill()],
                ],
              ),
              const SizedBox(height: 1),
              Text(
                view.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.regular.copyWith(color: secondary),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  ClipRRect(borderRadius: BorderRadius.circular(3), child: PlatformLogo(view.platform, size: 13)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      [platformName(view.platform), if (view.audience.isNotEmpty) view.audience].join(' · '),
                      key: const ValueKey('recorder-card-meta'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.regular.tabular.copyWith(color: secondary),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 40),
      ],
    );
  }
}

/// "⏱ 自动录" badge pill.
class _AutoPill extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      key: const ValueKey('recorder-card-auto'),
      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: AppRadii.sm),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 2, 8, 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.autoRecord, size: 13, color: scheme.onPrimaryContainer),
            const SizedBox(width: 3),
            Text(
              i18n('live_play_auto_record'),
              maxLines: 1,
              style: theme.textTheme.bodySmall?.emphasis.copyWith(color: scheme.onPrimaryContainer),
            ),
          ],
        ),
      ),
    );
  }
}

enum _StatusTone { neutral, red, yellow, green, error }

_StatusTone _toneOf(RecordCardState state) => switch (state) {
  RecordCardState.recording => _StatusTone.red,
  RecordCardState.queued || RecordCardState.reconnecting => _StatusTone.yellow,
  RecordCardState.saved => _StatusTone.green,
  RecordCardState.failed => _StatusTone.error,
  _ => _StatusTone.neutral,
};

Color _accentOf(_StatusTone tone, ColorScheme scheme) => switch (tone) {
  _StatusTone.red => LiveSemanticColors.recording,
  _StatusTone.yellow => LiveSemanticColors.warning(scheme.brightness),
  _StatusTone.green => LiveSemanticColors.success(scheme.brightness),
  _StatusTone.error => scheme.error,
  _StatusTone.neutral => scheme.onSurfaceVariant,
};

/// Single-layer inline status and actions block inside [RecorderTaskCard]
/// (`BR-091`–`BR-093`): avoids double-nested bordered cards while keeping every
/// semantic glyph, metric, live clock, and compact action button intact.
class _FlattenedRecordStatus extends StatelessWidget {
  const new({
    required this.facts,
    required this.changes,
    required this.task,
    required this.chatCount,
    required this.acting,
    required this.onStart,
    required this.onStartTask,
    required this.onStop,
    required this.onLimit,
    required this.onPlay,
    required this.onFolder,
    required this.onReason,
    this.now,
  });

  final RecordCardFacts facts;
  final Listenable changes;
  final RecordTask? Function() task;
  final int Function(RecordTask task) chatCount;
  final bool acting;
  final DateTime Function()? now;
  final VoidCallback onStart;
  final VoidCallback onStartTask;
  final VoidCallback onStop;
  final VoidCallback onLimit;
  final VoidCallback? onPlay;
  final VoidCallback onFolder;
  final VoidCallback onReason;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tone = _toneOf(facts.state);
    final accent = _accentOf(tone, scheme);
    final neutral = tone == _StatusTone.neutral;
    final body = theme.textTheme.bodyMedium?.regular.copyWith(color: scheme.onSurfaceVariant);
    final warning = LiveSemanticColors.warning(scheme.brightness);
    VoidCallback? live(VoidCallback action) => acting ? null : action;
    Widget record(String key, String text, VoidCallback action, {bool dot = true}) =>
        _CardRecordButton(key: ValueKey(key), text: text, dot: dot, onPressed: live(action));
    Widget plain(String key, String text, VoidCallback? action) =>
        _CardPlainButton(key: ValueKey(key), text: text, onPressed: action);
    Widget stop() =>
        _CardStopButton(key: const ValueKey('record-panel-stop'), text: i18n('stop_record'), onPressed: live(onStop));
    Widget row(List<Widget> buttons) => LayoutBuilder(
      builder: (context, constraints) {
        const gap = AppSpacing.xs;
        final share = (constraints.maxWidth - gap * (buttons.length - 1)) / buttons.length;
        final fits = buttons.every((button) => _buttonWidth(context, button) <= share);
        if (fits) {
          return Row(
            children: [
              for (final (index, button) in buttons.indexed) ...[
                if (index > 0) const SizedBox(width: gap),
                Expanded(child: button),
              ],
            ],
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: gap, children: buttons);
      },
    );
    final quality = facts.quality;
    final ink = tone == _StatusTone.yellow ? accent : scheme.onSurfaceVariant;
    Widget glyph(RecordCardState state) => RecordGlyph(state: recordGlyphState(state), size: 20, color: ink);
    final (icon, title, meta, texts, buttons) = switch (facts.state) {
      RecordCardState.idle => (
        glyph(RecordCardState.idle),
        i18n('record_panel_idle_title'),
        null,
        const <Widget>[],
        <Widget>[record('record-panel-start', i18n('record_panel_start'), onStart)],
      ),
      RecordCardState.waiting => (
        glyph(RecordCardState.waiting),
        i18n('record_panel_waiting_title'),
        null,
        <Widget>[
          if (facts.polling)
            Text(
              [
                i18n('record_panel_polling_info', args: {'seconds': '${facts.interval}'}),
                if (facts.lastCheck case final time?) i18n('record_panel_last_check', args: {'time': time}),
              ].join(' · '),
              key: const ValueKey('record-card-polling'),
              style: body?.tabular,
            )
          else
            Text(
              i18n('record_panel_polling_off'),
              key: const ValueKey('record-card-polling-off'),
              style: body?.copyWith(color: warning),
            ),
        ],
        <Widget>[record('record-panel-start-now', i18n('record_panel_start_now'), onStartTask)],
      ),
      RecordCardState.preparing => (
        glyph(RecordCardState.preparing),
        i18n('record_panel_preparing_title'),
        null,
        <Widget>[
          Text(i18n('record_panel_preparing_desc', args: {'quality': quality}), style: body),
        ],
        <Widget>[plain('record-panel-cancel', i18n('cancel'), live(onStop))],
      ),
      RecordCardState.queued => (
        glyph(RecordCardState.queued),
        i18n('record_panel_queued_title'),
        null,
        <Widget>[
          Text(
            i18n('record_panel_queued_desc', args: {'max': '${facts.maxTasks}', 'running': '${facts.running}'}),
            style: body,
          ),
        ],
        <Widget>[
          row([
            plain('record-panel-cancel', i18n('cancel'), live(onStop)),
            plain('record-panel-limit', i18n('record_panel_raise_limit'), onLimit),
          ]),
        ],
      ),
      RecordCardState.recording => (
        glyph(RecordCardState.recording),
        i18n('recording'),
        ListenableSelector<int>(
          listenable: changes,
          selector: () => recordSegmentNumber(task()?.recordedSeconds ?? 0, facts.segmentTime),
          builder: (context, segment, _) => Text(
            i18n('record_panel_segment', args: {'index': '$segment', 'minutes': '${(facts.segmentTime / 60).round()}'}),
            key: const ValueKey('record-panel-segment'),
            style: theme.textTheme.bodySmall?.tabular.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        <Widget>[
          if (facts.started case final started?)
            _CardTicking(
              now: now,
              builder: (context, current) => Text(
                recordClockText(current.difference(started)),
                key: const ValueKey('record-panel-clock'),
                style: theme.textTheme.headlineSmall?.emphasis.tabular.copyWith(color: scheme.onSurface),
              ),
            ),
          ListenableSelector<(int, int, String?, int, bool)>(
            listenable: changes,
            selector: () {
              final current = task();
              return (
                (current?.fileSize ?? 0) ~/ (1024 * 1024),
                (current?.bitrate ?? 0).round() ~/ 100,
                current?.selectedQuality,
                current == null ? 0 : chatCount(current),
                current?.recordsChat(fallback: facts.recordDanmaku) ?? false,
              );
            },
            builder: (context, _, _) {
              final current = task();
              return Wrap(
                key: const ValueKey('record-panel-figures'),
                spacing: 6,
                runSpacing: 6,
                children: [
                  _MetricPill(
                    i18n('record_panel_recorded_size', args: {'size': recordShortSize(current?.fileSize ?? 0)}),
                  ),
                  _MetricPill(recordBitrateText(current?.bitrate ?? 0)),
                  _MetricPill(current?.selectedQuality ?? quality),
                  if (current != null && current.recordsChat(fallback: facts.recordDanmaku))
                    _MetricPill(i18n('record_panel_danmaku_count', args: {'count': groupedNumber(chatCount(current))})),
                ],
              );
            },
          ),
        ],
        <Widget>[stop()],
      ),
      RecordCardState.reconnecting => (
        glyph(RecordCardState.reconnecting),
        i18n('record_panel_reconnecting_title'),
        Text(
          i18n('record_panel_reconnect_attempt', args: {'count': '${facts.retry}', 'max': '${facts.maxRetry}'}),
          style: theme.textTheme.bodySmall?.tabular.copyWith(color: scheme.onSurfaceVariant),
        ),
        <Widget>[
          _CardTicking(
            now: now,
            builder: (context, current) {
              final left = facts.retryAt?.difference(current).inSeconds ?? 0;
              return Text(
                i18n(
                  'record_panel_reconnect_desc',
                  args: {
                    'seconds': '${left < 0 ? 0 : left}',
                    'duration': recordClockText(Duration(seconds: facts.seconds)),
                    'size': recordShortSize(facts.bytes),
                  },
                ),
                style: body?.tabular,
              );
            },
          ),
        ],
        <Widget>[stop()],
      ),
      RecordCardState.processing => (
        ListenableSelector<int?>(
          listenable: changes,
          selector: () => recordMergePercent(task()?.mergeProgress),
          builder: (context, percent, _) => RecordGlyph(
            state: RecordGlyphState.processing,
            size: 20,
            color: ink,
            progress: percent == null ? null : percent / 100,
          ),
        ),
        i18n('record_panel_processing_title'),
        ListenableSelector<int?>(
          listenable: changes,
          selector: () => recordMergePercent(task()?.mergeProgress),
          builder: (context, percent, _) => Text(
            percent == null ? '' : '$percent%',
            key: const ValueKey('record-card-merge-percent'),
            style: theme.textTheme.bodySmall?.tabular.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        <Widget>[
          Text(
            i18n(
              'record_card_processing_desc',
              args: {'count': '${recordSegmentCount(facts.seconds, facts.segmentTime)}'},
            ),
            style: body,
          ),
          ListenableSelector<int?>(
            listenable: changes,
            selector: () => recordMergePercent(task()?.mergeProgress),
            builder: (context, percent, _) => LinearProgressIndicator(
              key: const ValueKey('record-card-merge-progress'),
              value: percent == null ? null : percent / 100,
              minHeight: 4,
              borderRadius: BorderRadius.circular(2),
              semanticsLabel: i18n('record_panel_processing_title'),
              semanticsValue: percent == null ? null : '$percent%',
            ),
          ),
        ],
        const <Widget>[],
      ),
      RecordCardState.saved => (
        Icon(AppIcons.recordSaved, size: 20, color: accent),
        i18n('record_panel_saved_title'),
        facts.finished == null
            ? null
            : Text(
                recordDayTime(facts.finished!, (now ?? DateTime.now)()),
                style: theme.textTheme.bodySmall?.tabular.copyWith(color: scheme.onSurfaceVariant),
              ),
        <Widget>[
          Text(
            [
              i18n('record_panel_saved_desc', args: {'duration': recordClockText(Duration(seconds: facts.seconds))}),
              recordShortSize(facts.bytes),
              ?facts.applied,
              if (task() case final saved? when saved.recordsChat(fallback: facts.recordDanmaku))
                if (chatCount(saved) case final count when count > 0)
                  i18n('record_panel_danmaku_count', args: {'count': groupedNumber(count)}),
            ].join(' · '),
            key: const ValueKey('record-panel-saved'),
            style: body?.tabular,
          ),
        ],
        <Widget>[
          row([
            if (onPlay != null) plain('record-panel-play', i18n('record_panel_play'), onPlay),
            plain('record-card-folder', i18n('recorder_open_folder'), onFolder),
            record('record-panel-again', i18n('record_panel_again'), onStart),
          ]),
        ],
      ),
      RecordCardState.failed => (
        glyph(RecordCardState.failed),
        i18n('record_panel_failed_title'),
        null,
        <Widget>[
          Text(
            [
              ?facts.failure,
              if (facts.retry > 0) i18n('record_panel_failed_retries', args: {'count': '${facts.retry}'}),
            ].join(),
            style: body,
          ),
        ],
        <Widget>[
          row([
            plain('record-panel-reason', i18n('record_panel_reason'), onReason),
            record('record-panel-retry', i18n('retry'), onStartTask, dot: false),
          ]),
        ],
      ),
    };
    final gaps = (facts.coverageIncomplete || facts.tailDiscarded || facts.damagedKept) && _showsGaps(facts.state);
    return Column(
      key: ValueKey('record-card-${facts.state.name}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox.square(dimension: 22, child: Center(child: icon)),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                title,
                key: const ValueKey('record-card-title'),
                style: theme.textTheme.titleSmall?.emphasis.copyWith(color: neutral ? scheme.onSurface : accent),
              ),
            ),
            if (meta != null) Flexible(child: meta),
          ],
        ),
        for (final child in texts) ...[const SizedBox(height: 6), child],
        if (gaps) ...[
          const SizedBox(height: AppSpacing.xs),
          Row(
            key: const ValueKey('record-card-gaps'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.warning, size: 16, color: warning),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  [
                    if (facts.coverageIncomplete) i18n('recorder_input_coverage_incomplete'),
                    if (facts.tailDiscarded) i18n('recorder_input_tail_discarded'),
                    if (facts.damagedKept) i18n('recorder_input_damaged_kept'),
                  ].join('\n'),
                  style: theme.textTheme.bodySmall?.copyWith(color: warning, height: 1.45),
                ),
              ),
            ],
          ),
        ],
        for (final child in buttons) ...[const SizedBox(height: 10), child],
      ],
    );
  }
}

bool _showsGaps(RecordCardState state) => switch (state) {
  RecordCardState.recording ||
  RecordCardState.reconnecting ||
  RecordCardState.processing ||
  RecordCardState.saved ||
  RecordCardState.failed => true,
  _ => false,
};

class _CardTicking extends StatefulWidget {
  const new({required this.builder, this.now});

  final Widget Function(BuildContext context, DateTime now) builder;
  final DateTime Function()? now;

  @override
  State<_CardTicking> createState() => _CardTickingState();
}

class _CardTickingState extends State<_CardTicking> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.now == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: widget.builder(context, (widget.now ?? DateTime.now)()));
}

class _MetricPill extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: tokens.surface2, borderRadius: AppRadii.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
        child: Text(text, style: theme.textTheme.bodySmall?.regular.tabular.copyWith(color: tokens.ink)),
      ),
    );
  }
}

const OutlinedBorder _cardButtonShape = RoundedRectangleBorder(borderRadius: AppRadii.button);
const double _cardButtonHeight = 40;
const EdgeInsets _cardButtonPadding = EdgeInsets.symmetric(horizontal: 8);

double _buttonWidth(BuildContext context, Widget button) {
  final (text, extra) = switch (button) {
    _CardRecordButton(:final text, :final dot) => (text, dot ? 16.0 : 0.0),
    _CardPlainButton(:final text) => (text, 0.0),
    _CardStopButton(:final text) => (text, 26.0),
    _ => ('', 0.0),
  };
  final painter = TextPainter(
    text: TextSpan(text: text, style: Theme.of(context).textTheme.labelLarge),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width + extra + 18;
}

class _CardRecordButton extends StatelessWidget {
  const new({required this.text, required this.onPressed, this.dot = true, super.key});

  final String text;
  final VoidCallback? onPressed;
  final bool dot;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: LiveSemanticColors.recording,
      foregroundColor: LiveSemanticColors.onRecording,
      minimumSize: const Size.fromHeight(_cardButtonHeight),
      padding: _cardButtonPadding,
      shape: _cardButtonShape,
    ),
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot) ...[
          const SizedBox.square(
            dimension: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(color: LiveSemanticColors.onRecording, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
      ],
    ),
  );
}

class _CardStopButton extends StatelessWidget {
  const new({required this.text, required this.onPressed, super.key});

  final String text;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: LiveSemanticColors.recording,
      side: const BorderSide(color: LiveSemanticColors.recording),
      minimumSize: const Size.fromHeight(_cardButtonHeight),
      padding: _cardButtonPadding,
      shape: _cardButtonShape,
    ),
    onPressed: onPressed,
    icon: const Icon(AppIcons.stopRecording, size: 18),
    label: Text(text),
  );
}

class _CardPlainButton extends StatelessWidget {
  const new({required this.text, required this.onPressed, super.key});

  final String text;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(_cardButtonHeight),
      padding: _cardButtonPadding,
      shape: _cardButtonShape,
    ),
    onPressed: onPressed,
    child: Text(text, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}
