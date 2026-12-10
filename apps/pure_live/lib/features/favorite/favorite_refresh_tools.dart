import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// Null means unavailable; an empty list is a valid empty target scope.
typedef FavoriteRefreshScopeResolver = Future<List<LiveRoom>?> Function(FollowRefreshScope scope);

/// Shared entry which snapshots the actual page at the user's explicit click.
class FavoriteRefreshToolsButton extends StatelessWidget {
  /// Uses the existing bounded refresher and independently saved local plans.
  ///
  /// When [onDirectRefresh] is supplied (ordinary Favorites bar, BR-034), a
  /// tap runs an immediate refresh while a long-press opens Refresh Plans and
  /// Saved Views. Without [onDirectRefresh] (TV / standalone tools trigger), a
  /// tap opens the tools modal directly.
  const new({
    required this.controller,
    required this.currentPage,
    required this.currentList,
    required this.resolveScope,
    this.platform = '',
    this.group = 'all',
    this.nativeTv = false,
    this.onViewSelected,
    this.onDirectRefresh,
    super.key,
  });

  /// Existing metadata owner and store.
  final FavoriteController controller;

  /// The actually visible page, evaluated at the opening click.
  final List<LiveRoom> Function() currentPage;

  /// The complete current filtered list, evaluated at the opening click.
  final List<LiveRoom> Function() currentList;

  /// Rechecks current membership without broadening unavailable scopes.
  final FavoriteRefreshScopeResolver resolveScope;

  /// Current platform for dynamic filter scopes.
  final String platform;

  /// all/live/replay/offline context for dynamic filters.
  final String group;

  /// Uses native remote frames, input and focus treatment.
  final bool nativeTv;

  /// Chooses a named follow view; null explicitly clears it.
  final ValueChanged<String?>? onViewSelected;

  /// Immediate refresh callback invoked on tap when provided; long-press still
  /// opens the Refresh Plans & Saved Views dialog.
  final Future<void> Function()? onDirectRefresh;

  @override
  Widget build(BuildContext context) {
    void openTools() => unawaited(
      showFavoriteRefreshTools(
        context,
        controller: controller,
        currentPage: currentPage,
        currentList: currentList,
        resolveScope: resolveScope,
        platform: platform,
        group: group,
        nativeTv: nativeTv,
        onViewSelected: onViewSelected,
      ),
    );
    if (nativeTv) return TvButton(label: i18n('favorite_refresh_tools'), onTap: openTools);
    final direct = onDirectRefresh;
    if (direct == null) {
      return IconButton(
        tooltip: i18n('favorite_refresh_tools'),
        icon: const Icon(AppIcons.refresh),
        onPressed: openTools,
      );
    }
    final tokens = LiveColorTokens.of(context);
    return Tooltip(
      message: '${i18n('refresh')} · ${i18n('favorite_refresh_tools')}',
      child: InkWell(
        borderRadius: AppRadii.sm,
        onTap: () => unawaited(direct()),
        onLongPress: openTools,
        child: SizedBox(
          width: kMinInteractiveDimension,
          height: kMinInteractiveDimension,
          child: Center(child: Icon(AppIcons.refresh, size: 20, color: tokens.ink)),
        ),
      ),
    );
  }
}

/// Opens one state owner across ordinary and native-TV layouts.
Future<void> showFavoriteRefreshTools(
  BuildContext context, {
  required FavoriteController controller,
  required List<LiveRoom> Function() currentPage,
  required List<LiveRoom> Function() currentList,
  required FavoriteRefreshScopeResolver resolveScope,
  String platform = '',
  String group = 'all',
  bool nativeTv = false,
  ValueChanged<String?>? onViewSelected,
}) {
  final input = _Input(
    controller,
    List<LiveRoom>.unmodifiable(currentPage()),
    List<LiveRoom>.unmodifiable(currentList()),
    resolveScope,
    platform,
    group,
    nativeTv,
    onViewSelected,
  );
  return nativeTv
      ? showTvDialog<void>(context, builder: (_) => _Tools(input))
      : showAppDialog<void>(context: context, builder: (_) => _Tools(input));
}

class _Input {
  const new(this.controller, this.page, this.list, this.resolve, this.platform, this.group, this.tv, this.selectView);
  final FavoriteController controller;
  final List<LiveRoom> page;
  final List<LiveRoom> list;
  final FavoriteRefreshScopeResolver resolve;
  final String platform;
  final String group;
  final bool tv;
  final ValueChanged<String?>? selectView;
  LiveStore get store => controller.store;
}

String _date(DateTime value) {
  final d = value.toLocal();
  String n(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${n(d.month)}-${n(d.day)} ${n(d.hour)}:${n(d.minute)}';
}

String _modeKey(String mode) => switch (mode) {
  'interval' => 'favorite_refresh_mode_interval',
  'countdown' => 'favorite_refresh_mode_countdown',
  _ => 'favorite_refresh_mode_once',
};
String _stateKey(String state) => switch (state) {
  'waiting' => 'favorite_refresh_state_waiting',
  'running' => 'favorite_refresh_state_running',
  'paused' => 'favorite_refresh_state_paused',
  'completed' => 'favorite_refresh_state_completed',
  'failed' => 'favorite_refresh_state_failed',
  'skipped' => 'favorite_refresh_state_skipped',
  'missed' => 'favorite_refresh_state_missed',
  'interrupted' => 'favorite_refresh_state_interrupted',
  _ => 'favorite_refresh_state_scheduled',
};
String _errorKey(Object error) => error is FollowRefreshStoreException ? error.key : 'favorite_refresh_task_failed';
Widget _button(bool tv, String key, String label, VoidCallback? action) => tv
    ? TvButton(key: ValueKey(key), label: label, onTap: action)
    : TextButton(key: ValueKey(key), onPressed: action, child: Text(label));

class _Frame extends StatelessWidget {
  const new({
    required this.title,
    required this.tv,
    required this.child,
    required this.actions,
    this.busy = false,
    this.dismissableWhileBusy = false,
    this.onDismissed,
    this.message,
    this.messageKey,
    this.messageIsError = false,
    this.frameKey,
  });
  final String title;
  final bool tv;
  final Widget child;
  final List<Widget> actions;
  final bool busy;
  final bool dismissableWhileBusy;
  final VoidCallback? onDismissed;
  final String? message;
  final Key? messageKey;
  final bool messageIsError;
  final Key? frameKey;
  Widget _body(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .7,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: message == null ? EdgeInsets.zero : const EdgeInsets.only(bottom: 8),
          child: Semantics(
            liveRegion: true,
            child: message == null
                ? const SizedBox.shrink()
                : Text(
                    message!,
                    key: messageKey,
                    style: messageIsError
                        ? Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)
                        : null,
                  ),
          ),
        ),
        Expanded(child: child),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy || dismissableWhileBusy,
    onPopInvokedWithResult: (didPop, result) {
      if (didPop) onDismissed?.call();
    },
    child: tv
        ? TvDialog(key: frameKey, title: title, width: 760, actions: actions, child: _body(context))
        : AppDialog(
            key: frameKey,
            title: title,
            wide: true,
            scrollable: false,
            busy: busy && !dismissableWhileBusy,
            actions: actions,
            content: _body(context),
          ),
  );
}

Future<T?> _show<T>(BuildContext context, bool tv, WidgetBuilder builder) =>
    tv ? showTvDialog<T>(context, builder: builder) : showAppDialog<T>(context: context, builder: builder);
Future<String?> _choice(BuildContext context, bool tv, String title, List<(String, String)> items) => tv
    ? showTvChoice<String>(
        context,
        title: title,
        options: [for (final item in items) TvChoice(value: item.$1, label: item.$2)],
      )
    : showAppOptionDialog<String>(
        context: context,
        title: title,
        options: [for (final item in items) AppDialogOption(value: item.$1, label: item.$2)],
      );
Future<bool> _remove(BuildContext context, bool tv, String title, String name) => tv
    ? showTvConfirm(context, title: title, message: name, confirmLabel: i18n('delete'), danger: true)
    : showAppConfirmDialog(context: context, title: title, message: name, confirmLabel: i18n('delete'), danger: true);
String _scopeLabel(FollowRefreshScope scope, FollowRefreshSnapshot? snapshot) => switch (scope.kind) {
  'all' => i18n('favorite_refresh_scope_all'),
  'keys' => '${i18n('favorite_refresh_scope_selection')} (${scope.keys.length})',
  'filter' =>
    '${i18n('favorite_refresh_scope_tags')} (${scope.tagIds.length})${scope.query.isEmpty ? '' : ' · ${scope.query}'}',
  'view' =>
    snapshot?.views
            .where((v) => v.id == scope.viewId && v.revision == scope.viewRevision && v.enabled)
            .firstOrNull
            ?.name ??
        i18n('favorite_view_unavailable'),
  _ => i18n('favorite_refresh_invalid_scope'),
};

class _Tools extends StatefulWidget {
  const new(this.input);
  final _Input input;
  @override
  State<_Tools> createState() => _ToolsState();
}

class _ToolsState extends State<_Tools> {
  _Input get input => widget.input;
  late final Stream<FollowRefreshSnapshot> _changes = input.store.followRefresh.watch();
  FollowRefreshSnapshot? _snapshot;
  int _tab = 0;
  bool _busy = false;
  bool _disposed = false;
  final _cancelled = Completer<void>();
  bool _manualRunning = false;
  String? _message;
  void _cancelOwner() {
    _disposed = true;
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  @override
  void dispose() {
    _cancelOwner();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await work();
    } on Object catch (error) {
      if (mounted && !_disposed) setState(() => _message = i18n(_errorKey(error)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String key, {Map<String, String>? args}) {
    if (mounted && !_disposed) setState(() => _message = i18n(key, args: args));
  }

  Future<void> _exact(FollowRefreshScope scope) async {
    if (!scope.valid) {
      _say('favorite_refresh_invalid_scope');
      return;
    }
    if (mounted) setState(() => _manualRunning = true);
    try {
      final rooms = await input.resolve(scope);
      if (_disposed) return;
      if (rooms == null) {
        _say('favorite_refresh_invalid_scope');
        return;
      }
      if (rooms.isEmpty) {
        _say('favorite_refresh_empty');
        return;
      }
      final result = await input.controller.refreshExact(
        rooms,
        cancelled: () => _disposed,
        whenCancelled: _cancelled.future,
      );
      if (_disposed) return;
      if (result.busy) {
        _say('favorite_refresh_busy');
        return;
      }
      if (!result.executed || !result.persisted || result.cancelled) {
        _say('favorite_refresh_task_failed');
        return;
      }
      _say(
        'favorite_refresh_done',
        args: {'count': '${result.attemptedKeys.length}', 'failed': '${result.failedKeys.length}'},
      );
    } finally {
      if (mounted) setState(() => _manualRunning = false);
    }
  }

  Future<void> _manual(String action) => _guard(() async {
    if (action == 'all') {
      // This legacy path also verifies independent open-on-live presets. Its
      // void Future has no trustworthy outcome, so it never invents a count.
      if (mounted) setState(() => _manualRunning = true);
      try {
        await input.controller.refreshAll(cancelled: () => _disposed, whenCancelled: _cancelled.future);
      } finally {
        if (mounted) setState(() => _manualRunning = false);
      }
      return;
    }
    if ((action == 'page' && input.page.isEmpty) || (action == 'list' && input.list.isEmpty)) {
      _say('favorite_refresh_empty');
      return;
    }
    final scope = await _pickScope(context, input, _snapshot, initial: action);
    if (mounted && scope != null) await _exact(scope);
  });
  Future<void> _view([FollowRefreshView? view]) async {
    final tags = await input.store.tags.all();
    if (!mounted) return;
    final saved = await _show<FollowRefreshView>(context, input.tv, (_) => _ViewEditor(input, tags, view));
    if (saved != null) _say('favorite_refresh_saved');
  }

  Future<void> _viewActions(FollowRefreshView view) => _guard(() async {
    final action = await _choice(context, input.tv, view.name, [
      if (view.enabled && input.selectView != null) ('use', view.name),
      ('edit', i18n('favorite_view_edit')),
      ('toggle', '${view.enabled ? '✓ ' : ''}${i18n('favorite_view_enabled')}'),
      ('remove', i18n('favorite_refresh_remove_view')),
    ]);
    if (!mounted) return;
    if (action == 'use') {
      input.selectView!(view.id);
      Navigator.pop(context);
      return;
    }
    if (action == 'edit') {
      await _view(view);
      return;
    }
    if (action == 'toggle') {
      await input.store.followRefresh.saveView(view.copyWith(enabled: !view.enabled));
      _say('favorite_refresh_saved');
      return;
    }
    if (action == 'remove' && await _remove(context, input.tv, i18n('favorite_refresh_remove_view'), view.name)) {
      await input.store.followRefresh.removeView(view.id);
      _say('favorite_refresh_saved');
    }
  });
  Future<void> _job([FollowRefreshJob? job, bool reschedule = false]) async {
    final scope = job?.scope ?? await _pickScope(context, input, _snapshot);
    if (!mounted || scope == null) return;
    final saved = await _show<FollowRefreshJob>(
      context,
      input.tv,
      (_) => _JobEditor(input, scope, _snapshot, job, reschedule),
    );
    if (saved != null) _say('favorite_refresh_saved');
  }

  Future<void> _jobActions(FollowRefreshJob job) => _guard(() async {
    final action = await _choice(context, input.tv, job.name, [
      ('run', i18n('favorite_refresh_run_now')),
      ('edit', i18n('favorite_refresh_job_edit')),
      ('reschedule', i18n('favorite_refresh_reschedule')),
      ('toggle', i18n(job.enabled ? 'favorite_refresh_pause_plan' : 'favorite_refresh_enable_plan_action')),
      ('remove', i18n('favorite_refresh_remove')),
    ]);
    if (!mounted) return;
    if (action == 'run') {
      await _exact(job.scope);
      return;
    }
    if (action == 'edit' || action == 'reschedule') {
      await _job(job, action == 'reschedule');
      return;
    }
    if (action == 'toggle') {
      final saved = await input.store.followRefresh.setEnabled(job.id, !job.enabled);
      _say(saved ? 'favorite_refresh_saved' : 'favorite_refresh_invalid_job');
      return;
    }
    if (action == 'remove' && await _remove(context, input.tv, i18n('favorite_refresh_remove'), job.name)) {
      await input.store.followRefresh.removeJob(job.id);
      _say('favorite_refresh_saved');
    }
  });
  Widget _row(
    String key,
    String title,
    String? subtitle,
    VoidCallback? tap, {
    bool autofocus = false,
    bool immediate = false,
    IconData? leading,
  }) => input.tv
      ? TvOptionRow(key: ValueKey(key), label: title, description: subtitle, autofocus: autofocus, onTap: tap)
      : ListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          leading: leading == null ? null : Icon(leading, size: 20),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          trailing: immediate ? null : const Icon(AppIcons.navigate),
          onTap: tap,
        );
  @override
  Widget build(BuildContext context) => StreamBuilder<FollowRefreshSnapshot>(
    stream: _changes,
    builder: (context, event) {
      _snapshot = event.data ?? _snapshot;
      final state = _snapshot;
      final views = state?.views ?? const <FollowRefreshView>[];
      final jobs = state?.jobs ?? const <FollowRefreshJob>[];
      final labels = ['refresh', 'favorite_views_title', 'favorite_refresh_jobs'];
      final count = _tab == 1 ? views.length : jobs.length;
      return _Frame(
        title: i18n('favorite_refresh_tools'),
        tv: input.tv,
        busy: _busy,
        dismissableWhileBusy: _manualRunning,
        onDismissed: _cancelOwner,
        message: _message,
        messageKey: const ValueKey('favorite-refresh-message'),
        frameKey: const ValueKey('favorite-refresh-tools'),
        actions: [
          _button(
            input.tv,
            'favorite-refresh-close',
            i18n('close'),
            _busy && !_manualRunning ? null : () => Navigator.pop(context),
          ),
        ],
        child: CustomScrollView(
          key: const ValueKey('favorite-refresh-scroll'),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (var i = 0; i < labels.length; i++)
                        if (input.tv)
                          TvButton(
                            key: ValueKey('favorite-refresh-tab-$i'),
                            label: i18n(labels[i]),
                            selected: _tab == i,
                            onTap: _busy
                                ? null
                                : () => setState(() {
                                    _tab = i;
                                    _message = null;
                                  }),
                          )
                        else
                          AppChip(
                            key: ValueKey('favorite-refresh-tab-$i'),
                            label: i18n(labels[i]),
                            selected: _tab == i,
                            onSelected: _busy
                                ? null
                                : () => setState(() {
                                    _tab = i;
                                    _message = null;
                                  }),
                          ),
                    ],
                  ),
                  if (_manualRunning) const LinearProgressIndicator(),
                  if (event.hasError) Text(i18n('favorite_refresh_task_failed')),
                  if ((state?.unreadable ?? 0) > 0)
                    Text(i18n('favorite_refresh_unreadable', args: {'count': '${state!.unreadable}'})),
                  if (_tab == 1)
                    _button(
                      input.tv,
                      'favorite-refresh-view-new',
                      i18n('favorite_view_new'),
                      _busy ? null : () => unawaited(_guard(_view)),
                    ),
                  if (_tab == 1 && input.selectView != null)
                    _button(
                      input.tv,
                      'favorite-refresh-view-all',
                      i18n('favorite_refresh_scope_all'),
                      _busy
                          ? null
                          : () {
                              input.selectView!(null);
                              Navigator.pop(context);
                            },
                    ),
                  if (_tab == 2) ...[
                    _button(
                      input.tv,
                      'favorite-refresh-job-new',
                      i18n('favorite_refresh_job_new'),
                      _busy ? null : () => unawaited(_guard(_job)),
                    ),
                  ],
                ],
              ),
            ),
            if (_tab == 0)
              SliverList.list(
                children: [
                  _row(
                    'favorite-refresh-page',
                    i18n('favorite_refresh_current_page', args: {'count': '${input.page.length}'}),
                    null,
                    _busy ? null : () => unawaited(_manual('page')),
                    autofocus: true,
                    immediate: true,
                    leading: AppIcons.refresh,
                  ),
                  _row(
                    'favorite-refresh-list',
                    i18n('favorite_refresh_current_list', args: {'count': '${input.list.length}'}),
                    null,
                    _busy ? null : () => unawaited(_manual('list')),
                    immediate: true,
                    leading: AppIcons.refresh,
                  ),
                  _row(
                    'favorite-refresh-all',
                    i18n('favorite_refresh_all'),
                    null,
                    _busy ? null : () => unawaited(_manual('all')),
                    immediate: true,
                    leading: AppIcons.refresh,
                  ),
                  _row(
                    'favorite-refresh-tags',
                    i18n('favorite_refresh_tags'),
                    null,
                    _busy ? null : () => unawaited(_manual('tags')),
                    leading: AppIcons.tag,
                  ),
                  _row(
                    'favorite-refresh-selection',
                    i18n('favorite_refresh_selection'),
                    null,
                    _busy ? null : () => unawaited(_manual('selection')),
                    leading: AppIcons.search,
                  ),
                ],
              )
            else if (state == null)
              const SliverToBoxAdapter(child: Center(child: CircularProgressIndicator()))
            else if (count == 0)
              SliverToBoxAdapter(child: Text(i18n(_tab == 1 ? 'favorite_views_empty' : 'favorite_refresh_jobs_empty')))
            else
              SliverList.builder(
                itemCount: count,
                itemBuilder: (context, index) {
                  if (_tab == 1) {
                    final view = views[index];
                    return _row(
                      'favorite-refresh-view-${view.id}',
                      view.name,
                      '${i18n(view.enabled ? 'room_automation_enabled' : 'room_automation_paused')} · ${view.query}${view.tagIds.isEmpty ? '' : ' · ${i18n('favorite_view_tags')} (${view.tagIds.length})'}',
                      _busy ? null : () => unawaited(_viewActions(view)),
                    );
                  }
                  final job = jobs[index];
                  final running = {'waiting', 'running'}.contains(job.state);
                  final status = job.lastResult == 'interrupted' && !running ? 'interrupted' : job.state;
                  final lines = [
                    i18n(_stateKey(status)),
                    '${i18n(_modeKey(job.mode))} · ${_date(job.nextAt)}',
                    _scopeLabel(job.scope, state),
                  ];
                  if (!running && job.lastAt != null && job.lastResult.isNotEmpty) {
                    lines.add(
                      '${i18n('favorite_refresh_last_result')} ${_date(job.lastAt!)} · ${i18n(_stateKey(job.lastResult))}',
                    );
                    if (job.lastCountsKnown) {
                      lines.add(
                        i18n(
                          'favorite_refresh_result_counts',
                          args: {'count': '${job.lastAttempted}', 'failed': '${job.lastFailed}'},
                        ),
                      );
                    }
                  }
                  return _row(
                    'favorite-refresh-job-${job.id}',
                    job.name,
                    lines.join('\n'),
                    _busy ? null : () => unawaited(_jobActions(job)),
                  );
                },
              ),
          ],
        ),
      );
    },
  );
}

Future<FollowRefreshScope?> _pickScope(
  BuildContext context,
  _Input input,
  FollowRefreshSnapshot? state, {
  String? initial,
}) async {
  final action =
      initial ??
      await _choice(context, input.tv, i18n('favorite_refresh_scope'), [
        ('page', '${i18n('favorite_refresh_scope_page')} (${input.page.length})'),
        ('list', '${i18n('favorite_refresh_scope_list')} (${input.list.length})'),
        ('all', i18n('favorite_refresh_scope_all')),
        ('selection', i18n('favorite_refresh_scope_selection')),
        ('tags', i18n('favorite_refresh_scope_tags')),
        ('view', i18n('favorite_refresh_scope_view')),
      ]);
  if (!context.mounted || action == null) return null;
  if (action == 'all') return const FollowRefreshScope.all();
  if (action == 'page' || action == 'list') {
    return FollowRefreshScope.keys((action == 'page' ? input.page : input.list).map((r) => r.identityKey));
  }
  if (action == 'selection') {
    final picked = input.tv
        ? await pickTvStoredRooms(context, maxSelected: 10000, allowedSources: const {PickerSource.follows})
        : await pickStoredRooms(
            context,
            maxSelected: 10000,
            keyPrefix: 'favorite-refresh-pick',
            allowedSources: const {PickerSource.follows},
          );
    return picked == null ? null : FollowRefreshScope.keys(picked.map((r) => r.identityKey));
  }
  if (action == 'tags') {
    final tags = await input.store.tags.all();
    if (!context.mounted) return null;
    final picked = await _tagsDialog(context, input.tv, tags, const []);
    return picked == null
        ? null
        : FollowRefreshScope.filter(tags: picked, platform: input.platform, group: input.group);
  }
  final views = state?.views.where((v) => v.enabled).toList() ?? const <FollowRefreshView>[];
  final id = await _choice(context, input.tv, i18n('favorite_refresh_scope_view'), [
    for (final view in views) (view.id, view.name),
  ]);
  final view = views.where((v) => v.id == id).firstOrNull;
  return view == null
      ? null
      : FollowRefreshScope.view(view.id, view.revision, platform: input.platform, group: input.group);
}

Future<List<String>?> _tagsDialog(BuildContext context, bool tv, List<StoreTag> tags, Iterable<String> selected) =>
    _show<List<String>>(context, tv, (_) => _Tags(tv, tags, selected.toSet()));

class _Tags extends StatefulWidget {
  const new(this.tv, this.tags, this.selected);
  final bool tv;
  final List<StoreTag> tags;
  final Set<String> selected;
  @override
  State<_Tags> createState() => _TagsState();
}

class _TagsState extends State<_Tags> {
  late final Set<String> _selected = widget.selected.intersection(widget.tags.map((tag) => tag.id).toSet());

  void _toggle(String id) => setState(() {
    if (!_selected.remove(id)) _selected.add(id);
  });

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    return _Frame(
      title: i18n('favorite_refresh_tags'),
      tv: widget.tv,
      actions: [
        _button(widget.tv, 'favorite-tags-cancel', i18n('cancel'), () => Navigator.pop(context)),
        _button(
          widget.tv,
          'favorite-refresh-tags-confirm',
          i18n('confirm'),
          () => Navigator.pop(context, _selected.toList()),
        ),
      ],
      child: widget.tv
          ? ListView.builder(
              itemCount: widget.tags.length,
              itemBuilder: (context, index) {
                final tag = widget.tags[index];
                final picked = _selected.contains(tag.id);
                return Semantics(
                  checked: picked,
                  child: TvOptionRow(
                    key: ValueKey('favorite-refresh-tag-${tag.id}'),
                    label: tag.name,
                    current: picked,
                    autofocus: index == 0,
                    onTap: () => _toggle(tag.id),
                  ),
                );
              },
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final twoColumns = constraints.maxWidth >= 360;
                final itemWidth = twoColumns ? (constraints.maxWidth - AppSpacing.xs) / 2 : constraints.maxWidth;
                return SingleChildScrollView(
                  child: Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final tag in widget.tags)
                        SizedBox(
                          width: itemWidth,
                          child: Builder(
                            builder: (context) {
                              final picked = _selected.contains(tag.id);
                              return Semantics(
                                checked: picked,
                                button: true,
                                child: InkWell(
                                  key: ValueKey('favorite-refresh-tag-${tag.id}'),
                                  borderRadius: AppRadii.md,
                                  onTap: () => _toggle(tag.id),
                                  child: Container(
                                    constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.sm,
                                      vertical: AppSpacing.xs,
                                    ),
                                    decoration: BoxDecoration(
                                      color: picked ? tokens.brandSoft : tokens.surface2,
                                      borderRadius: AppRadii.md,
                                      border: Border.all(color: picked ? scheme.primary : tokens.borderSubtle),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          picked ? AppIcons.chosen : AppIcons.tag,
                                          size: 18,
                                          color: picked ? scheme.primary : tokens.inkSecondary,
                                        ),
                                        const SizedBox(width: AppSpacing.xs),
                                        Expanded(
                                          child: Text(
                                            tag.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                              color: tokens.ink,
                                              fontWeight: picked ? FontWeight.w600 : FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _ViewEditor extends StatefulWidget {
  const new(this.input, this.tags, this.existing);
  final _Input input;
  final List<StoreTag> tags;
  final FollowRefreshView? existing;
  @override
  State<_ViewEditor> createState() => _ViewEditorState();
}

class _ViewEditorState extends State<_ViewEditor> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _query = TextEditingController(text: widget.existing?.query ?? '');
  late Set<String> _tags = widget.existing?.tagIds.toSet() ?? {};
  late bool _enabled = widget.existing?.enabled ?? true;
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final view = FollowRefreshView(
      id: widget.existing?.id ?? FollowRefreshStore.newId(),
      revision: widget.existing?.revision ?? 0,
      name: _name.text.trim(),
      query: _query.text.trim(),
      tagIds: _tags,
      enabled: _enabled,
    );
    if (!view.valid) {
      setState(() => _error = 'favorite_view_invalid');
      return;
    }
    setState(() => _busy = true);
    try {
      final saved = await widget.input.store.followRefresh.saveView(view);
      if (mounted) Navigator.pop(context, saved);
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorKey(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _text(String key, String label, TextEditingController c, int max) => widget.input.tv
      ? TvOptionRow(
          key: ValueKey(key),
          label: label,
          description: c.text,
          onTap: _busy
              ? null
              : () async {
                  final value = await showTvInput(context, title: label, text: c.text, maxLength: max);
                  if (mounted && value != null) setState(() => c.text = value);
                },
        )
      : TextField(
          key: ValueKey(key),
          controller: c,
          maxLength: max,
          enabled: !_busy,
          decoration: InputDecoration(labelText: label),
        );
  @override
  Widget build(BuildContext context) => _Frame(
    title: i18n(widget.existing == null ? 'favorite_view_new' : 'favorite_view_edit'),
    tv: widget.input.tv,
    busy: _busy,
    message: _error == null ? null : i18n(_error!),
    messageKey: const ValueKey('favorite-view-error'),
    messageIsError: true,
    actions: [
      _button(widget.input.tv, 'favorite-view-cancel', i18n('cancel'), _busy ? null : () => Navigator.pop(context)),
      _button(widget.input.tv, 'favorite-view-save', i18n('save'), _busy ? null : () => unawaited(_save())),
    ],
    child: ListView(
      children: [
        _text('favorite-view-name', i18n('favorite_view_name'), _name, 60),
        _text('favorite-view-query', i18n('favorite_view_query'), _query, 120),
        Text(i18n('favorite_view_hint')),
        _button(
          widget.input.tv,
          'favorite-view-tags',
          '${i18n('favorite_view_tags')} (${_tags.length})',
          _busy
              ? null
              : () async {
                  final tags = await _tagsDialog(context, widget.input.tv, widget.tags, _tags);
                  if (mounted && tags != null) setState(() => _tags = tags.toSet());
                },
        ),
        if (widget.input.tv)
          Semantics(
            toggled: _enabled,
            child: TvOptionRow(
              label: i18n('favorite_view_enabled'),
              current: _enabled,
              onTap: _busy ? null : () => setState(() => _enabled = !_enabled),
            ),
          )
        else
          SwitchListTile(
            title: Text(i18n('favorite_view_enabled')),
            value: _enabled,
            onChanged: _busy ? null : (v) => setState(() => _enabled = v),
          ),
      ],
    ),
  );
}

class _JobEditor extends StatefulWidget {
  const new(this.input, this.scope, this.snapshot, this.existing, this.reschedule);
  final _Input input;
  final FollowRefreshScope scope;
  final FollowRefreshSnapshot? snapshot;
  final FollowRefreshJob? existing;
  final bool reschedule;
  @override
  State<_JobEditor> createState() => _JobEditorState();
}

class _JobEditorState extends State<_JobEditor> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _interval = TextEditingController(text: '${widget.existing?.intervalMinutes ?? 30}');
  late final _seconds = TextEditingController(text: '${widget.existing?.countdownSeconds ?? 60}');
  late FollowRefreshScope _scope = widget.scope;
  late String _mode = widget.existing?.mode ?? 'interval';
  late bool _enabled = widget.existing?.enabled ?? false;
  late DateTime _when = widget.existing?.nextAt.toLocal() ?? DateTime.now().add(const Duration(hours: 1));
  bool _busy = false;
  bool _previewing = true;
  int? _count;
  int _epoch = 0;
  String? _error;
  @override
  void initState() {
    super.initState();
    unawaited(_preview());
  }

  @override
  void dispose() {
    _epoch++;
    _name.dispose();
    _interval.dispose();
    _seconds.dispose();
    super.dispose();
  }

  Future<void> _preview() async {
    final epoch = ++_epoch;
    try {
      final rooms = _scope.valid ? await widget.input.resolve(_scope) : null;
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _count = rooms?.length;
        _error = rooms == null ? 'favorite_refresh_invalid_scope' : null;
      });
    } on Object {
      if (mounted && epoch == _epoch) {
        setState(() {
          _count = null;
          _error = 'favorite_refresh_task_failed';
        });
      }
    } finally {
      if (mounted && epoch == _epoch) setState(() => _previewing = false);
    }
  }

  Future<void> _timeInput() async {
    if (widget.input.tv) {
      final value = await showTvInput(
        context,
        title: i18n('favorite_refresh_due_input'),
        text: _date(_when),
        maxLength: 16,
      );
      if (!mounted || value == null) return;
      final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})$').firstMatch(value.trim());
      if (match == null) {
        setState(() => _error = 'favorite_refresh_invalid_job');
        return;
      }
      final p = [for (var i = 1; i <= 5; i++) int.parse(match.group(i)!)];
      final date = DateTime(p[0], p[1], p[2], p[3], p[4]);
      if (date.year != p[0] || date.month != p[1] || date.day != p[2] || date.hour != p[3] || date.minute != p[4]) {
        setState(() => _error = 'favorite_refresh_invalid_job');
        return;
      }
      setState(() {
        _when = date;
        _error = null;
      });
      return;
    }
    final now = DateTime.now();
    final initial = _when.isBefore(now) ? now : _when;
    final lastYear = initial.year > now.year + 5 ? initial.year : now.year + 5;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year),
      lastDate: DateTime(lastYear, 12, 31),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_when));
    if (!mounted || time == null) return;
    setState(() {
      _when = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    final rawInterval = int.tryParse(_interval.text.trim());
    final rawSeconds = int.tryParse(_seconds.text.trim());
    final interval = _mode == 'interval'
        ? rawInterval
        : rawInterval != null && rawInterval >= 5 && rawInterval <= 360
        ? rawInterval
        : 30;
    final seconds = _mode == 'countdown'
        ? rawSeconds
        : rawSeconds != null && rawSeconds >= 1 && rawSeconds <= 604800
        ? rawSeconds
        : 60;
    if (_count == null || !_scope.valid) {
      setState(() => _error = 'favorite_refresh_invalid_scope');
      return;
    }
    if (interval == null || interval < 5 || interval > 360 || seconds == null || seconds < 1 || seconds > 604800) {
      setState(() => _error = 'favorite_refresh_invalid_job');
      return;
    }
    setState(() => _busy = true);
    try {
      final fresh = await widget.input.resolve(_scope);
      if (!mounted) return;
      if (fresh == null) {
        setState(() => _error = 'favorite_refresh_invalid_scope');
        return;
      }
      final now = DateTime.now();
      final next = switch (_mode) {
        'interval' => now.add(Duration(minutes: interval)),
        'countdown' => now.add(Duration(seconds: seconds)),
        _ => _when,
      };
      final job = FollowRefreshJob(
        id: widget.existing?.id ?? FollowRefreshStore.newId(),
        revision: widget.existing?.revision ?? 0,
        name: _name.text.trim(),
        scope: _scope,
        mode: _mode,
        enabled: _enabled,
        nextAt: next,
        intervalMinutes: interval,
        countdownSeconds: seconds,
      );
      if (!job.valid || _enabled && !next.isAfter(now)) {
        setState(() => _error = 'favorite_refresh_invalid_job');
        return;
      }
      final saved = await widget.input.store.followRefresh.saveJob(job, now: now);
      if (mounted) Navigator.pop(context, saved);
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorKey(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _text(String key, String label, TextEditingController c, {bool numeric = false, int max = 60}) =>
      widget.input.tv
      ? TvOptionRow(
          key: ValueKey(key),
          label: label,
          description: c.text,
          onTap: _busy
              ? null
              : () async {
                  final value = await showTvInput(
                    context,
                    title: label,
                    text: c.text,
                    maxLength: max,
                    numeric: numeric,
                  );
                  if (mounted && value != null) setState(() => c.text = value);
                },
        )
      : TextField(
          key: ValueKey(key),
          controller: c,
          enabled: !_busy,
          maxLength: max,
          keyboardType: numeric ? TextInputType.number : TextInputType.text,
          inputFormatters: numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
          decoration: InputDecoration(labelText: label),
        );
  @override
  Widget build(BuildContext context) => _Frame(
    title: i18n(
      widget.reschedule
          ? 'favorite_refresh_reschedule'
          : widget.existing == null
          ? 'favorite_refresh_job_new'
          : 'favorite_refresh_job_edit',
    ),
    tv: widget.input.tv,
    busy: _busy,
    message: _error == null ? null : i18n(_error!),
    messageKey: const ValueKey('favorite-refresh-job-error'),
    messageIsError: true,
    actions: [
      _button(
        widget.input.tv,
        'favorite-refresh-job-cancel',
        i18n('cancel'),
        _busy ? null : () => Navigator.pop(context),
      ),
      _button(
        widget.input.tv,
        'favorite-refresh-job-save',
        i18n('save'),
        _busy || _previewing ? null : () => unawaited(_save()),
      ),
    ],
    child: ListView(
      children: [
        _text('favorite-refresh-job-name', i18n('favorite_refresh_job_name'), _name),
        _button(
          widget.input.tv,
          'favorite-refresh-job-scope',
          _scopeLabel(_scope, widget.snapshot),
          _busy
              ? null
              : () async {
                  final scope = await _pickScope(context, widget.input, widget.snapshot);
                  if (!mounted || scope == null) return;
                  setState(() {
                    _scope = scope;
                    _count = null;
                    _previewing = true;
                  });
                  await _preview();
                },
        ),
        if (_previewing) const LinearProgressIndicator(),
        if (_count != null) Text(i18n('favorite_refresh_preview_count', args: {'count': '$_count'})),
        _button(
          widget.input.tv,
          'favorite-refresh-job-mode',
          '${i18n('favorite_refresh_job_mode')}: ${i18n(_modeKey(_mode))}',
          _busy
              ? null
              : () async {
                  final mode = await _choice(context, widget.input.tv, i18n('favorite_refresh_job_mode'), [
                    for (final m in ['interval', 'once', 'countdown']) (m, i18n(_modeKey(m))),
                  ]);
                  if (mounted && mode != null) {
                    setState(() {
                      _mode = mode;
                      _error = null;
                    });
                  }
                },
        ),
        if (_mode == 'interval')
          _text(
            'favorite-refresh-interval',
            i18n('favorite_refresh_interval_minutes'),
            _interval,
            numeric: true,
            max: 3,
          ),
        if (_mode == 'countdown')
          _text(
            'favorite-refresh-countdown',
            i18n('favorite_refresh_countdown_seconds'),
            _seconds,
            numeric: true,
            max: 6,
          ),
        if (_mode == 'once')
          _button(
            widget.input.tv,
            'favorite-refresh-once-time',
            '${i18n('favorite_refresh_due')}: ${_date(_when)}',
            _busy ? null : () => unawaited(_timeInput()),
          ),
        if (widget.input.tv)
          Semantics(
            toggled: _enabled,
            child: TvOptionRow(
              key: const ValueKey('favorite-refresh-plan-enabled'),
              label: i18n('favorite_refresh_enable_plan'),
              current: _enabled,
              onTap: _busy ? null : () => setState(() => _enabled = !_enabled),
            ),
          )
        else
          SwitchListTile(
            key: const ValueKey('favorite-refresh-plan-enabled'),
            title: Text(i18n('favorite_refresh_enable_plan')),
            value: _enabled,
            onChanged: _busy ? null : (v) => setState(() => _enabled = v),
          ),
        Text(i18n('favorite_refresh_local_only')),
        Text(i18n('favorite_refresh_visible_only')),
      ],
    ),
  );
}
