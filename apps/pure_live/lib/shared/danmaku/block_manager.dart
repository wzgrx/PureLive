import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/danmaku/masked_blocks.dart';
import 'package:pure_live/shared/danmaku/setting_rows.dart';
import 'package:pure_live/shared/danmaku/user_mark_manager.dart';
import 'package:pure_live/shared/danmaku/user_marks.dart';

/// The longest keyword (3.x `KeywordBlockPage`'s field).
const int blockKeywordMaxLength = 40;

/// The longest entry for what is typed so far: a pattern (`/` first, D02.2
/// c1) may be up to [DanmakuBlockPattern.maxLength], a word stays at
/// [blockKeywordMaxLength].
int blockKeywordMaxLengthOf(String text) =>
    text.trimLeft().startsWith('/') ? DanmakuBlockPattern.maxLength : blockKeywordMaxLength;

/// What is wrong with [word] as a block word, said under the field; null
/// when it can be added (D02.2 c1: a `/…/` pattern is checked here, before
/// it reaches the list, and a bad one is not added). Shared by the block
/// list and the long-press panel's keyword page.
String? blockKeywordProblem(String word) => switch (DanmakuBlockPattern.check(word)) {
  null => null,
  DanmakuBlockPatternProblem.tooLong => i18n(
    'block_pattern_too_long',
    args: {'count': '${DanmakuBlockPattern.maxLength}'},
  ),
  DanmakuBlockPatternProblem.invalid => i18n('block_pattern_invalid'),
  DanmakuBlockPatternProblem.nestedRepeat => i18n('block_pattern_nested_repeat'),
  DanmakuBlockPatternProblem.tooSlow => i18n('block_pattern_too_slow'),
};

/// How long a removal can be undone (docs/A-界面设计/A08-弹幕界面/A08.1-弹幕列表和弹幕设置页 c15; a SnackBar's
/// own default).
const Duration blockUndoDuration = Duration(seconds: 4);

/// The block list (3.x `KeywordBlockPage`, docs/A-界面设计/A08-弹幕界面/A08.1-弹幕列表和弹幕设置页 c11–c16):
/// the keyword field and the blocked words, the blocked viewers, then the
/// platform's filter and the similarity filter ([showFilters]). Words and
/// viewers open separate counted lists, removed only by their ×, each removal undoable for
/// [blockUndoDuration]; a word already blocked is said under the field,
/// which keeps it; empty sections say what goes there. The live room's
/// "屏蔽管理" tab and the settings page "弹幕屏蔽" (U.12d, E4) use this
/// same component. The first one opened after [MaskedNameBlocks.cleanOnce]
/// removed masked names says so at the top, once (B01 c2).
///
/// D02.2: a word written `/…/` is a pattern, checked when it is added (a bad
/// one is said under the field and not added); "按内容屏蔽" holds the
/// emoticon-only and the length blocks, after the viewers; in a room the
/// first line says how many messages the blocks hid there
/// ([blockedCount]).
class DanmakuBlockManager extends ConsumerStatefulWidget {
  /// Creates the block list.
  const new({
    this.addKeyword,
    this.showFilters = true,
    this.padding = const EdgeInsets.only(bottom: 24),
    this.showUsers = false,
    this.blockedCount,
    super.key,
  });

  /// The room's "本场已屏蔽 N 条" (D02.2 c4); null outside a room.
  final ValueListenable<int>? blockedCount;

  /// Opens the blocked-user list once when this manager first appears
  /// (the settings route opened for users, U.12d).
  final bool showUsers;

  /// Blocks a word and says whether it was new; the room also takes the
  /// matching messages off its list. Null stores it directly.
  final Future<bool> Function(String word)? addKeyword;

  /// Shows the platform and similarity filters after the lists.
  final bool showFilters;

  /// Around the list.
  final EdgeInsets padding;

  @override
  ConsumerState<DanmakuBlockManager> createState() => _DanmakuBlockManagerState();
}

class _DanmakuBlockManagerState extends ConsumerState<DanmakuBlockManager> {
  final TextEditingController _input = TextEditingController();
  late final Stream<List<String>> _keywords;
  late final Stream<List<String>> _users;
  bool _entryDialogOpen = false;
  String? _error;

  /// The field's limit for what is typed ([blockKeywordMaxLengthOf]).
  int _limit = blockKeywordMaxLength;

  /// How many masked names the one-time cleanup removed, while its notice
  /// shows.
  int? _maskedCleaned;

  @override
  void initState() {
    super.initState();
    final store = ref.read(storeProvider);
    final lists = store.blockLists;
    _keywords = lists.watch(BlockKind.keyword);
    _users = lists.watch(BlockKind.user);
    if (widget.showUsers) unawaited(_revealUsers());
    unawaited(_takeMaskedNotice(store.meta));
  }

  Future<void> _takeMaskedNotice(MetaStore meta) async {
    final int? count;
    try {
      count = await MaskedNameBlocks.takeNotice(meta);
    } on Object {
      return;
    }
    if (count != null && mounted) setState(() => _maskedCleaned = count);
  }

  /// B01 c2: "已清理 N 个打码昵称的屏蔽", with × to put it away.
  Widget _maskedNotice(BuildContext context, int count) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: DecoratedBox(
        key: const ValueKey('block-masked-cleaned'),
        decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Icon(AppIcons.info, size: 20, color: scheme.onSecondaryContainer),
            ),
            Expanded(
              child: Text(
                i18n('danmaku_masked_blocks_cleaned', args: {'count': '$count'}),
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSecondaryContainer, height: 1.4),
              ),
            ),
            IconButton(
              key: const ValueKey('block-masked-cleaned-close'),
              tooltip: i18n('close'),
              onPressed: () => setState(() => _maskedCleaned = null),
              icon: Icon(AppIcons.close, size: 18, color: scheme.onSecondaryContainer),
            ),
          ],
        ),
      ),
    );
  }

  /// D02.2 c4: "本场已屏蔽 N 条", the room's first line, following the count
  /// (at most once a frame).
  Widget _sessionCount(BuildContext context, ValueListenable<int> count) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: ValueListenableBuilder<int>(
        valueListenable: count,
        builder: (context, value, _) => Text(
          i18n('danmaku_blocked_this_room', args: {'count': '$value'}),
          key: const ValueKey('block-session-count'),
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant).tabular,
        ),
      ),
    );
  }

  /// A route opened for users goes straight to that bounded list once.
  Future<void> _revealUsers() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
    await _manage(BlockKind.user);
  }

  Future<void> _manage(BlockKind kind) async {
    if (!mounted || _entryDialogOpen) return;
    _entryDialogOpen = true;
    try {
      await showAppDialog<void>(
        context: context,
        builder: (_) => _BlockEntriesDialog(kind: kind),
      );
    } finally {
      _entryDialogOpen = false;
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final word = _input.text.trim();
    if (word.isEmpty) {
      AppNavigator.toast(i18n('please_enter_keyword'));
      return;
    }
    if (blockKeywordProblem(word) case final problem?) {
      // D02.2 c1: kept in the field to be put right.
      setState(() => _error = problem);
      return;
    }
    final add = widget.addKeyword ?? (word) => ref.read(storeProvider).blockLists.add(BlockKind.keyword, word);
    final added = await add(word);
    if (!mounted) return;
    if (!added) {
      // c13: 3.x cleared the field and said nothing.
      setState(() => _error = i18n('keyword_already_blocked', args: {'word': word}));
      return;
    }
    _input.clear();
    setState(() {
      _error = null;
      _limit = blockKeywordMaxLength;
    });
  }

  Widget _entry(BlockKind kind, AsyncSnapshot<List<String>> snapshot) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      key: ValueKey('block-manage-${kind.name}'),
      leading: Icon(kind == BlockKind.keyword ? AppIcons.blockKeyword : AppIcons.blockUser),
      title: Text(
        !snapshot.hasData
            ? i18n(snapshot.hasError ? 'block_list_read_failed' : 'loading')
            : i18n(
                kind == BlockKind.keyword ? 'keyword_added_count' : 'blocked_danmaku_users',
                args: {'count': '${snapshot.data!.length}'},
              ),
      ),
      trailing: const Icon(AppIcons.navigate),
      onTap: () => unawaited(_manage(kind)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final settings = ref.read(storeProvider).settings;
    void set<T extends Object>(Setting<T> setting, T value) => unawaited(settings.set(setting, value));
    final markedCount = ref.watch(markedChatUsersProvider).value?.length ?? 0;
    final similarity = watchSetting(ref, Settings.enableDanmakuSimilarityFilter);
    final threshold = watchSetting(ref, Settings.danmakuSimilarityThreshold);
    final cache = watchSetting(ref, Settings.danmakuSimilarityCacheDuration);
    final size = watchSetting(ref, Settings.danmakuSimilarityMaxCacheSize);
    final blockLong = watchSetting(ref, Settings.blockLongDanmaku);
    final longLength = watchSetting(ref, Settings.blockLongDanmakuLength);
    // Only two counted entries live here; their rows are built on demand.
    return SingleChildScrollView(
      key: const ValueKey('live-play-block-list'),
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_maskedCleaned case final count?) _maskedNotice(context, count),
          if (widget.blockedCount case final count?) _sessionCount(context, count),
          ListTile(
            key: const ValueKey('user-mark-manage'),
            leading: const Text('★'),
            title: Text(i18n('user_mark_manager')),
            trailing: Text('$markedCount'),
            onTap: () => unawaited(showUserMarkManager(context)),
          ),
          // c11 (E3): adding comes first, with its counted list entry below.
          PanelGroupTitle(i18n('danmaku_keyword_block')),
          PanelCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('live-play-block-input'),
                        controller: _input,
                        maxLength: _limit,
                        // A01.4 c6: the count sits at the box's bottom-right
                        // corner, not inset like the text (which left it
                        // floating towards "添加").
                        buildCounter: (context, {required currentLength, required isFocused, maxLength}) =>
                            Transform.translate(
                              key: const ValueKey('live-play-block-counter'),
                              offset: Offset(Directionality.of(context) == TextDirection.rtl ? -14 : 14, 0),
                              child: Text(
                                '$currentLength/$maxLength',
                                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant).tabular,
                              ),
                            ),
                        textInputAction: TextInputAction.done,
                        onChanged: (text) {
                          // The count follows a pattern's longer limit.
                          final limit = blockKeywordMaxLengthOf(text);
                          if (_error == null && limit == _limit) return;
                          setState(() {
                            _error = null;
                            _limit = limit;
                          });
                        },
                        onSubmitted: (_) => unawaited(_add()),
                        decoration: InputDecoration(
                          hintText: i18n('please_enter_keyword'),
                          helperText: i18n('block_pattern_hint'),
                          helperMaxLines: 2,
                          errorText: _error,
                          errorMaxLines: 3,
                          filled: true,
                          fillColor: scheme.surface,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
                      child: FilledButton.icon(
                        key: const ValueKey('live-play-block-add'),
                        onPressed: () => unawaited(_add()),
                        icon: const Icon(AppIcons.add, size: 18),
                        label: Text(i18n('add')),
                      ),
                    ),
                  ],
                ),
              ),
              StreamBuilder<List<String>>(
                stream: _keywords,
                builder: (context, snapshot) => _entry(BlockKind.keyword, snapshot),
              ),
            ],
          ),
          PanelCard(
            children: [
              StreamBuilder<List<String>>(
                stream: _users,
                builder: (context, snapshot) => _entry(BlockKind.user, snapshot),
              ),
            ],
          ),
          if (widget.showFilters) ...[
            // D02.2 c3: off by default; the length greys out while off.
            PanelGroupTitle(i18n('danmaku_attribute_filter')),
            PanelCard(
              children: [
                SettingSwitchRow(
                  settingKey: 'coloredOnly',
                  title: i18n('danmaku_colored_only'),
                  subtitle: i18n('danmaku_colored_only_desc'),
                  value: watchSetting(ref, Settings.danmakuColoredOnly),
                  onChanged: (value) => set(Settings.danmakuColoredOnly, value),
                ),
                SettingCounterRow(
                  settingKey: 'minUserLevel',
                  title: i18n('danmaku_min_user_level'),
                  value: watchSetting(ref, Settings.danmakuMinUserLevel),
                  min: 0,
                  max: 999,
                  onChanged: (value) => set(Settings.danmakuMinUserLevel, value),
                ),
                SettingCounterRow(
                  settingKey: 'minFansLevel',
                  title: i18n('danmaku_min_fans_level'),
                  value: watchSetting(ref, Settings.danmakuMinFansLevel),
                  min: 0,
                  max: 999,
                  onChanged: (value) => set(Settings.danmakuMinFansLevel, value),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    i18n('danmaku_level_filter_desc'),
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            PanelGroupTitle(i18n('danmaku_content_block')),
            PanelCard(
              children: [
                SettingSwitchRow(
                  settingKey: 'blockEmoteOnly',
                  title: i18n('danmaku_block_emote_only'),
                  subtitle: i18n('danmaku_block_emote_only_desc'),
                  value: watchSetting(ref, Settings.blockEmoteOnlyDanmaku),
                  onChanged: (value) => set(Settings.blockEmoteOnlyDanmaku, value),
                ),
                SettingSwitchRow(
                  settingKey: 'blockLong',
                  title: i18n('danmaku_block_long'),
                  subtitle: i18n('danmaku_block_long_desc', args: {'count': '$longLength'}),
                  value: blockLong,
                  onChanged: (value) => set(Settings.blockLongDanmaku, value),
                ),
                SettingSliderRow(
                  settingKey: 'blockLongLength',
                  title: i18n('danmaku_block_long_length'),
                  value: longLength.clamp(10, 100).toDouble(),
                  min: 10,
                  max: 100,
                  divisions: 90,
                  display: i18n('danmaku_block_long_length_value', args: {'count': '$longLength'}),
                  onChanged: blockLong ? (value) => set(Settings.blockLongDanmakuLength, value.round()) : null,
                ),
                const SizedBox(height: 8),
              ],
            ),
            PanelGroupTitle(i18n('platform_danmaku_filter')),
            PanelCard(
              children: [
                SettingSwitchRow(
                  settingKey: 'douyuFilter',
                  title: i18n('douyu_suspected_automated_filter'),
                  subtitle: i18n('douyu_suspected_automated_filter_desc'),
                  value: watchSetting(ref, Settings.filterDouyuSuspectedAutomatedMessages),
                  onChanged: (value) => set(Settings.filterDouyuSuspectedAutomatedMessages, value),
                ),
              ],
            ),
            PanelGroupTitle(i18n('danmaku_similarity_filter')),
            PanelCard(
              children: [
                SettingSwitchRow(
                  settingKey: 'similarity',
                  title: i18n('danmaku_similarity_filter_enable'),
                  value: similarity,
                  onChanged: (value) => set(Settings.enableDanmakuSimilarityFilter, value),
                ),
                // c16: greyed out while the filter is off (3.x hid them).
                SettingSliderRow(
                  settingKey: 'similarityThreshold',
                  title: i18n('danmaku_similarity_threshold'),
                  value: threshold.clamp(50, 100).toDouble(),
                  min: 50,
                  max: 100,
                  divisions: 50,
                  display: '$threshold%',
                  onChanged: similarity ? (value) => set(Settings.danmakuSimilarityThreshold, value.round()) : null,
                ),
                SettingSliderRow(
                  settingKey: 'similarityCache',
                  title: i18n('danmaku_similarity_cache_duration'),
                  value: cache.clamp(1, 60).toDouble(),
                  min: 1,
                  max: 60,
                  divisions: 59,
                  display: i18n('danmaku_similarity_cache_seconds', args: {'seconds': '$cache'}),
                  onChanged: similarity ? (value) => set(Settings.danmakuSimilarityCacheDuration, value.round()) : null,
                ),
                SettingSliderRow(
                  settingKey: 'similaritySize',
                  title: i18n('danmaku_similarity_max_cache_size'),
                  value: size.clamp(20, 1000).toDouble(),
                  min: 20,
                  max: 1000,
                  divisions: 98,
                  display: '$size',
                  onChanged: similarity ? (value) => set(Settings.danmakuSimilarityMaxCacheSize, value.round()) : null,
                ),
                const SizedBox(height: 8),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A separate subscription and viewport for one kind of block entry.
class _BlockEntriesDialog extends ConsumerStatefulWidget {
  const new({required this.kind});
  final BlockKind kind;
  @override
  ConsumerState<_BlockEntriesDialog> createState() => _BlockEntriesDialogState();
}

class _BlockEntriesDialogState extends ConsumerState<_BlockEntriesDialog> {
  late Stream<List<String>> _entries = ref.read(storeProvider).blockLists.watch(widget.kind);
  final TextEditingController _query = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final GlobalKey<ScaffoldMessengerState> _messenger = GlobalKey<ScaffoldMessengerState>();
  final Set<String> _busy = {};
  String? _error;
  double _width = 0;

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _write(String value, Future<void> Function() action, {VoidCallback? done}) async {
    if (!mounted || !_busy.add(value)) return;
    setState(() => _error = null);
    try {
      await action();
      if (mounted) done?.call();
    } on Object {
      if (mounted) setState(() => _error = i18n('block_list_update_failed'));
    } finally {
      if (mounted) setState(() => _busy.remove(value));
    }
  }

  Future<void> _remove(String value, int index) {
    final lists = ref.read(storeProvider).blockLists;
    return _write(
      value,
      () => lists.remove(widget.kind, value),
      done: () {
        final messenger = _messenger.currentState;
        if (messenger == null) return;
        final toast = AppToast(
          i18n('shield_removed', args: {'value': value}),
          key: const ValueKey('block-undo-snack'),
          actionLabel: i18n('room_undo'),
          onAction: () => unawaited(_write(value, () => restoreBlockEntry(lists, widget.kind, value, index))),
        );
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            toast.snackBar(width: appToastWidth(_width), accessible: MediaQuery.accessibleNavigationOf(context)),
          );
      },
    );
  }

  void _filter(String _) {
    setState(() {});
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<String>>(
    stream: _entries,
    builder: (context, snapshot) {
      final all = snapshot.data ?? const <String>[];
      final query = _query.text.trim().toLowerCase();
      final rows = <({int index, String value})>[
        for (final (index, value) in all.indexed)
          if (query.isEmpty || value.toLowerCase().contains(query)) (index: index, value: value),
      ];
      final theme = Theme.of(context);
      return AppDialog(
        key: ValueKey('block-entry-dialog-${widget.kind.name}'),
        title: i18n(
          widget.kind == BlockKind.keyword ? 'keyword_added_count' : 'blocked_danmaku_users',
          args: {'count': snapshot.hasData ? '${all.length}' : '…'},
        ),
        wide: true,
        scrollable: false,
        content: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: LayoutBuilder(
            builder: (context, constraints) {
              _width = constraints.maxWidth;
              return ScaffoldMessenger(
                key: _messenger,
                child: Scaffold(
                  backgroundColor: theme.colorScheme.surfaceContainerHigh,
                  resizeToAvoidBottomInset: false,
                  body: CustomScrollView(
                    key: ValueKey('block-entry-list-${widget.kind.name}'),
                    controller: _scroll,
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              key: ValueKey('block-entry-search-${widget.kind.name}'),
                              controller: _query,
                              maxLength: 120,
                              textInputAction: TextInputAction.search,
                              onChanged: _filter,
                              decoration:
                                  dialogFieldDecoration(
                                    context,
                                    hint: i18n(
                                      widget.kind == BlockKind.keyword ? 'block_keywords_search' : 'block_users_search',
                                    ),
                                  ).copyWith(
                                    suffixIcon: query.isEmpty
                                        ? null
                                        : IconButton(
                                            tooltip: i18n('clear'),
                                            onPressed: () {
                                              _query.clear();
                                              _filter('');
                                            },
                                            icon: const Icon(AppIcons.close),
                                          ),
                                  ),
                            ),
                            if (snapshot.hasData)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Text(
                                  i18n(
                                    'block_search_count',
                                    args: {'shown': '${rows.length}', 'total': '${all.length}'},
                                  ),
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            if (_error != null || snapshot.hasError && snapshot.hasData)
                              Text(
                                _error ?? i18n('block_list_read_failed'),
                                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
                              ),
                          ],
                        ),
                      ),
                      if (!snapshot.hasData && snapshot.hasError)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: AppStatusView(
                            type: AppStatusType.error,
                            title: i18n('block_list_read_failed'),
                            buttonText: i18n('retry'),
                            onButtonPressed: () =>
                                setState(() => _entries = ref.read(storeProvider).blockLists.watch(widget.kind)),
                          ),
                        )
                      else if (!snapshot.hasData)
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (rows.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: AppStatusView(
                            key: ValueKey(
                              query.isEmpty
                                  ? (widget.kind == BlockKind.keyword ? 'block-keywords-empty' : 'block-users-empty')
                                  : 'block-search-empty',
                            ),
                            type: AppStatusType.empty,
                            title: i18n(
                              query.isNotEmpty
                                  ? 'block_search_no_matches'
                                  : (widget.kind == BlockKind.keyword
                                        ? 'empty_shield_title'
                                        : 'live_play_no_blocked_users'),
                            ),
                            subtitle: query.isEmpty && widget.kind == BlockKind.keyword
                                ? i18n('empty_shield_subtitle')
                                : null,
                          ),
                        )
                      else
                        SliverList.builder(
                          itemCount: rows.length,
                          itemBuilder: (context, index) {
                            final row = rows[index];
                            return ListTile(
                              key: ValueKey('block-entry-${widget.kind.name}-${row.value}'),
                              contentPadding: EdgeInsets.zero,
                              title: Tooltip(
                                message: row.value,
                                excludeFromSemantics: true,
                                child: Text(row.value, maxLines: 2, overflow: TextOverflow.ellipsis),
                              ),
                              trailing: IconButton(
                                key: ValueKey('block-entry-remove-${widget.kind.name}-${row.value}'),
                                constraints: const BoxConstraints(
                                  minWidth: kMinInteractiveDimension,
                                  minHeight: kMinInteractiveDimension,
                                ),
                                tooltip: '${i18n('click_to_remove')}: ${row.value}',
                                onPressed: _busy.contains(row.value)
                                    ? null
                                    : () => unawaited(_remove(row.value, row.index)),
                                icon: const Icon(AppIcons.chipRemove),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        actions: [DialogCancelButton(label: i18n('close'))],
      );
    },
  );
}

/// Undoes the removal of [value] from [kind]'s list: it goes back at
/// [index] (or the end, when the list got shorter meanwhile); nothing when
/// it is back already.
Future<void> restoreBlockEntry(BlockListStore lists, BlockKind kind, String value, int index) async {
  final current = await lists.list(kind);
  final folded = value.trim().toLowerCase();
  if (current.any((entry) => entry.toLowerCase() == folded)) return;
  await lists.replaceAll(kind, [...current]..insert(index.clamp(0, current.length), value));
}

/// A blocked word or viewer (U.2e c12): the label, and × to remove it (a
/// 40 × 48 target; the label itself does nothing, so a tap does not remove
/// by mistake). On a computer the × says "点击移除: 词" when hovered.
class BlockChip extends StatelessWidget {
  /// Creates the chip.
  const new({required this.label, required this.onRemove, this.icon, super.key});

  /// The word or the viewer's name.
  final String label;

  /// Before the label (a viewer).
  final IconData? icon;

  /// Removes it.
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: kMinInteractiveDimension,
      child: Stack(
        children: [
          Positioned.fill(
            top: 6,
            bottom: 6,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border.all(color: scheme.outlineVariant),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 12),
              if (icon != null) ...[Icon(icon, size: 16, color: scheme.primary), const SizedBox(width: 4)],
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.regular,
                ),
              ),
              Tooltip(
                message: '${i18n('click_to_remove')}: $label',
                child: InkResponse(
                  key: ValueKey('block-chip-remove-$label'),
                  radius: 20,
                  onTap: onRemove,
                  child: SizedBox(
                    width: 40,
                    height: kMinInteractiveDimension,
                    child: Icon(AppIcons.chipRemove, size: 18, color: scheme.onSurfaceVariant),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
