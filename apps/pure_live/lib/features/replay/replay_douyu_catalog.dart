import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/vod.dart';
import 'package:pure_live/features/replay/replay_media_card.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/rooms/archive/archive_player_page.dart';
import 'package:pure_live/shared/rooms/archive/archive_time.dart';

/// Douyu VOD recommendations, search, author catalog and watch history
/// consolidated onto the shared responsive 2–5 column [ReplayMediaCard] grid
/// and [AppChip] controls (`BR-103`–`BR-104`).
class ReplayDouyuCatalogView extends ConsumerStatefulWidget {
  /// Optional route argument is a search term or official video URL.
  const new({required this.route, super.key});

  /// The route arguments.
  final RouteArgs route;

  @override
  ConsumerState<ReplayDouyuCatalogView> createState() => _ReplayDouyuCatalogViewState();
}

class _ReplayDouyuCatalogViewState extends ConsumerState<ReplayDouyuCatalogView> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  CancelToken? _cancel;
  int _generation = 0;
  int _page = 0;
  bool _busy = false;
  bool _more = false;
  bool _replay = true;
  bool _history = false;
  String _query = '';
  String _author = '';
  String _authorName = '';
  Object? _error;
  List<DouyuVodVideo> _videos = const [];
  Map<String, Duration> _positions = const {};

  @override
  void initState() {
    super.initState();
    final argument = widget.route.arguments;
    if (argument is String) _search.text = argument;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(argument is String && argument.trim().isNotEmpty ? _submit() : _load(reset: true)),
    );
  }

  @override
  void dispose() {
    _generation++;
    _cancel?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (!mounted || (_busy && !reset)) return;
    if (reset) {
      _generation++;
      _cancel?.cancel();
      _page = 0;
      _videos = const [];
      _positions = const {};
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
    final generation = _generation;
    final cancel = _cancel = CancelToken();
    final page = _page + 1;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      List<DouyuVodVideo> videos;
      var more = false;
      if (_history) {
        final entries = await ref.read(douyuVodProgressProvider).list();
        videos = [for (final entry in entries) entry.video];
        if (mounted && generation == _generation) {
          _positions = {for (final entry in entries) entry.video.id: entry.position};
        }
      } else {
        final source = ref.read(douyuVodProvider);
        final DouyuVodPage result;
        if (_author.isNotEmpty) {
          result = await source.author(_author, replay: _replay, page: page, cancel: cancel);
        } else if (_query.isNotEmpty) {
          result = await source.search(_query, replay: _replay, page: page, cancel: cancel);
        } else {
          result = await source.home(cancel: cancel);
        }
        videos = result.videos;
        more = result.hasMore;
      }
      if (!mounted || generation != _generation) return;
      final unique = {for (final video in _videos) video.id: video};
      for (final video in videos) {
        unique[video.id] = video;
      }
      setState(() {
        _videos = unique.values.toList();
        _page = page;
        _more = more;
      });
    } on Object catch (error) {
      if (mounted && generation == _generation) setState(() => _error = error);
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final text = _search.text.trim();
    final id = text.contains('://') || RegExp(r'^[A-Za-z0-9]{16}$').hasMatch(text)
        ? DouyuVodApi.idFromText(text)
        : null;
    if (id != null) {
      await _play(DouyuVodVideo(id: id, title: id));
      return;
    }
    _query = text;
    _author = '';
    _history = false;
    await _load(reset: true);
  }

  Future<void> _play(DouyuVodVideo video) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => ArchivePlayerPage(videoId: video.id)));
    if (mounted && _history) await _load(reset: true);
  }

  void _authorOf(DouyuVodVideo video) {
    _author = video.authorId;
    _authorName = video.authorName;
    _query = '';
    _history = false;
    unawaited(_load(reset: true));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final styles = context.textStyles;
    final fieldBorder = OutlineInputBorder(
      borderRadius: AppRadii.pill,
      borderSide: BorderSide(color: tokens.borderSubtle),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(i18n('douyu_vod_title')),
        actions: [
          IconButton(
            key: const ValueKey('vod-home'),
            tooltip: i18n('douyu_vod_recommendations'),
            onPressed: () {
              _query = '';
              _author = '';
              _history = false;
              _search.clear();
              unawaited(_load(reset: true));
            },
            icon: const Icon(AppIcons.vodHome),
          ),
          IconButton(
            key: const ValueKey('vod-history'),
            tooltip: i18n('douyu_vod_history'),
            onPressed: () {
              _history = true;
              _author = '';
              unawaited(_load(reset: true));
            },
            icon: const Icon(AppIcons.watchHistory),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, AppSpacing.xs),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: TextField(
                  key: const ValueKey('vod-search'),
                  controller: _search,
                  maxLength: 240,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => unawaited(_submit()),
                  style: styles.t14,
                  decoration: InputDecoration(
                    isDense: true,
                    counterText: '',
                    filled: true,
                    fillColor: tokens.surface2,
                    hintText: i18n('douyu_vod_search_hint'),
                    hintStyle: styles.t14.copyWith(color: tokens.inkSecondary),
                    prefixIcon: Icon(AppIcons.search, size: 18, color: tokens.inkSecondary),
                    suffixIcon: IconButton(
                      tooltip: i18n('douyu_vod_search'),
                      onPressed: () => unawaited(_submit()),
                      icon: const Icon(AppIcons.forward, size: 18),
                    ),
                    border: fieldBorder,
                    enabledBorder: fieldBorder,
                    focusedBorder: OutlineInputBorder(
                      borderRadius: AppRadii.pill,
                      borderSide: BorderSide(color: scheme.primary, width: 1.5),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 10),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
              child: Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!_history && _author.isEmpty && _query.isEmpty)
                    Text(i18n('douyu_vod_recommendations'), style: styles.t14.emphasis),
                  if (!_history && (_author.isNotEmpty || _query.isNotEmpty)) ...[
                    AppChip(
                      label: i18n('douyu_vod_replays'),
                      selected: _replay,
                      onSelected: () {
                        _replay = true;
                        unawaited(_load(reset: true));
                      },
                    ),
                    AppChip(
                      label: i18n('douyu_vod_videos'),
                      selected: !_replay,
                      onSelected: () {
                        _replay = false;
                        unawaited(_load(reset: true));
                      },
                    ),
                  ],
                  if (_author.isNotEmpty)
                    AppChip(
                      label: _authorName.isEmpty ? _author : _authorName,
                      selected: true,
                      showCheckmark: false,
                      leading: const Icon(AppIcons.close, size: 14),
                      onSelected: () {
                        _author = '';
                        unawaited(_load(reset: true));
                      },
                    ),
                  if (_history) Text(i18n('douyu_vod_history'), style: styles.t14.emphasis),
                  if (_history)
                    TextButton(
                      onPressed: () async {
                        if (await showAppConfirmDialog(
                          context: context,
                          title: i18n('douyu_vod_clear_history'),
                          message: i18n('douyu_vod_clear_history_hint'),
                          confirmLabel: i18n('clear'),
                        )) {
                          await ref.read(douyuVodProgressProvider).clear();
                          if (mounted) await _load(reset: true);
                        }
                      },
                      child: Text(i18n('douyu_vod_clear_history')),
                    ),
                ],
              ),
            ),
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            if (_error != null)
              StatusBanner(
                kind: StatusBannerKind.error,
                text: i18n(_error is NeedsLogin ? 'douyu_vod_login' : 'douyu_vod_load_failed'),
                actions: [
                  (
                    key: const ValueKey('vod-error-retry'),
                    label: i18n('retry'),
                    onPressed: () => unawaited(_load(reset: _page == 0)),
                  ),
                ],
              ),
            Expanded(
              child: _videos.isEmpty && !_busy && _error == null
                  ? AppStatusView(
                      type: AppStatusType.empty,
                      icon: AppIcons.noResults,
                      title: i18n('video_catalog_empty'),
                      subtitle: i18n('douyu_vod_empty'),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        const spacing = AppSpacing.sm;
                        final columns = mediaGridColumns(constraints.maxWidth);
                        final tileWidth = (constraints.maxWidth - spacing * (columns + 1)) / columns;
                        final extent = mediaCardExtent(context, tileWidth: tileWidth, hasTrailingAction: true);
                        return CustomScrollView(
                          controller: _scroll,
                          physics: const PureLiveBoundedScrollPhysics(),
                          slivers: [
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(spacing, AppSpacing.xs, spacing, AppSpacing.sm),
                              sliver: SliverGrid.builder(
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: spacing,
                                  mainAxisSpacing: spacing,
                                  mainAxisExtent: extent,
                                ),
                                itemCount: _videos.length,
                                itemBuilder: (context, index) {
                                  final video = _videos[index];
                                  final pos = _positions[video.id] ?? Duration.zero;
                                  return ReplayMediaCard(
                                    key: ValueKey('vod-video-${video.id}'),
                                    title: video.title,
                                    cover: video.cover,
                                    duration: video.duration,
                                    resumeLabel: pos > Duration.zero
                                        ? i18n('douyu_vod_resume_at', args: {'time': vodTime(pos)})
                                        : null,
                                    subtitle: video.authorName,
                                    onTap: () => unawaited(_play(video)),
                                    trailingIcon: video.authorId.isEmpty ? null : AppIcons.vodCatalog,
                                    trailingTooltip: video.authorId.isEmpty ? null : i18n('douyu_vod_author'),
                                    onTrailingTap: video.authorId.isEmpty ? null : () => _authorOf(video),
                                  );
                                },
                              ),
                            ),
                            if (_more)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                                  child: Center(
                                    child: OutlinedButton(
                                      onPressed: _busy ? null : () => unawaited(_load()),
                                      child: Text(i18n('douyu_vod_more')),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
