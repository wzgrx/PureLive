part of 'framework.dart';

bool _tvMatchesPlatform(int room, int platform) =>
    platform == 0 || room % _sites.length + 1 == platform;

const _tvShortcuts = [
  ('FavoriteAreas', '关注分区', Icons.bookmarks_outlined, 'ui.tv.followed-areas'),
  ('IPTV', '网络电视 (IPTV)', Icons.live_tv_rounded, 'ui.tv.iptv'),
  ('Multi', '多画面', Icons.grid_view_rounded, 'ui.tv.multi'),
];

/// Dedicated remote paths. Transient and destructive states retain fixed exits.
extension _TvDetail on _Frame {
  Widget _tvClock() => ExcludeFocus(
    child: StreamBuilder<String>(
      stream: Stream<String>.periodic(
        const Duration(seconds: 1),
        (_) => DateTime.now().toString().substring(0, 16),
      ).distinct(),
      initialData: DateTime.now().toString().substring(0, 16),
      builder: (_, time) => _tv64Txt(time.data!, size: 19, tabular: true),
    ),
  );

  void _openTvRoom(int index) {
    _preferences.watch['tvRoom'] = index % _stories.length;
    fire('tv.route.LivePlay');
  }

  Widget _tvRoomFilm(int room) {
    if (room == 0 || widget.media != null) return film();
    return Stack(
      fit: StackFit.expand,
      children: [
        photo(room),
        if (show && dan && b.stage != 'clean')
          Align(
            alignment: const Alignment(-.68, -.19),
            child: _tv64Txt('好清楚的画面！', color: Colors.white, shadows: const [
              Shadow(blurRadius: 6),
            ]),
          ),
      ],
    );
  }

  Widget tvBoundary(BuildContext ctx) {
    final t = _tv64Tokens;
    final item = b.id.substring('detail.tv'.length);
    if (item == 'Dual') return tvMedia(ctx);
    if (item == 'Proxy' || item == 'Return') return tvShell(ctx);
    if (item == 'Load' || item == 'Edge' || item == 'Long' || item == 'Empty') {
      final filters = b.items;
      final int picked = values['picked'] ?? 0;
      final platform = item == 'Edge' ? _tvPlatforms.indexOf(filters[picked]) : 0;
      final cols = b.profile == 'fire' ? 3 : 4;
      final waiting = item == 'Load';
      return _tvKeys(
        Material(
          color: t.canvas,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: b.width * .05,
              vertical: b.height * .05,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    tvKey(
                      'back',
                      '返回',
                      Icons.arrow_back_rounded,
                      () => fire('back'),
                      fixed: true,
                    ),
                    const SizedBox(width: 19),
                    Expanded(
                      child: _tv64Txt(
                        item == 'Empty' ? '关注' : b.artwork,
                        size: 27,
                        bold: true,
                        color: t.ink,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
                if (item == 'Empty')
                  Expanded(
                    child: tvStatus(
                      '还没有关注的主播',
                      AstraIcons.heart,
                      '找到喜欢的房间，关注后在这里查看。',
                      action: '搜索',
                      run: () => fire('tv.route.Search'),
                    ),
                  )
                else ...[
                  const SizedBox(height: 20),
                  tvStrip([
                    for (final (i, title) in filters.indexed)
                      tvKey(
                        'tab:' + title,
                        title,
                        null,
                        () => update(() => values['picked'] = i),
                        active: i == picked,
                        first: waiting && i == 0,
                      ),
                  ]),
                  const SizedBox(height: 16),
                  if (item == 'Long')
                    Padding(
                      padding: const EdgeInsets.only(bottom: 15),
                      child: _tv64SquircleCard(
                        t: t,
                        radius: SurfaceScale64.control,
                        color: t.surface,
                        borderColor: t.accent.withValues(alpha: 0.36),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: t.accent,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const SizedBox(width: 3.5, height: 24),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _tv64Txt(
                                  values['long'] ??
                                      '风起雪山，等日照金山 · 徒步穿越海拔四千米的山间步道，沿途记录晨光与云海',
                                  size: 19,
                                  bold: true,
                                  color: t.ink,
                                  lines: 2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: tvGrid(
                      [
                        for (int i = 0; i < _stories.length; i++)
                          if (_tvMatchesPlatform(i, platform)) i,
                      ],
                      cols: cols,
                      loading: waiting,
                      mode: item == 'Long' && picked == 2 ? 2 : 0,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    final updateNotice = item == 'Update',
        mode = item == 'Restore',
        single = item == 'Line',
        logs = item == 'Logs';
    final style = updateNotice || logs || item == 'Pair'
        ? PanelMode64.confirm
        : PanelMode64.choice;
    final size = Size(b.width, b.height);
    final rect = PanelGeometry64.bounds(
      size,
      style,
      tv: true,
      left: widget.hand,
      preferredWidth: 610,
      preferredHeight: single
          ? 295
          : logs
          ? 334
          : (b.profile == 'fire' ? 440 : 388) + (mode ? 68 : 0),
    );
    final hint = const {
      'Line': '当前直播源只有一个可用档位。换线路后可重新查看。',
      'Pair': '旧的配对已失效。在同一网络重新配对，或在电视上输入。',
      'Motion': '播放优先。退出正在观看的房间后，背景视频将恢复。',
      'Restore': '预览模式只影响当前工作区。返回后可重新选择。',
      'Logs': '分享已经结束。新建连接后，仅同一网络的手机可查看。',
      'Update': '优化电视端搜索与播放队列，修复弹窗返回时焦点丢失。',
    }[item]!;
    final badgeIcon = switch (item) {
      'Update' => Icons.system_update_alt_rounded,
      'Line' => AstraIcons.quality,
      'Pair' => Icons.devices_rounded,
      'Motion' => Icons.motion_photos_pause_rounded,
      'Restore' => Icons.tune_rounded,
      _ => Icons.article_outlined,
    };
    final items = logs
        ? ['重新生成连接', '关闭']
        : single
        ? ['返回直播']
        : mode
        ? [...b.items, '关闭']
        : b.items;
    void run(int i, String title) {
      if (title == '返回直播') {
        fire('tv.route.LivePlay');
        return;
      }
      if (title == '关闭' || title == '稍后' || title == '跳过这个构建') {
        fire('back');
        return;
      }
      if (title == '在电视上输入') {
        fire('ui.tv.keyboard');
        return;
      }
      if (title == '查看更新') {
        fire('tv.shell.VersionPage');
        return;
      }
      if (title == '显示参数') {
        fire('ui.tv.wallpaper-display');
        return;
      }
      if (title == '正在播放直播') {
        fire('tv.route.LivePlay');
        return;
      }
      if (title == '重新生成连接') {
        fire(logs ? 'ui.tv.phone-view' : 'ui.tv.phone-input');
        return;
      }
      update(() => values['selection'] = i);
    }

    return _tvKeys(
      Stack(
        fit: StackFit.expand,
        children: [
          photo(0),
          ColoredBox(
            color: const Color(
              0xFF050810,
            ).withValues(alpha: single || item == 'Motion' ? 0.36 : 0.72),
          ),
          Positioned.fromRect(
            rect: rect,
            child: SurfacePanel64(
              bounds: rect,
              available: size,
              tv: true,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _tv64IconEmblem(t, badgeIcon, size: 42, iconSize: 22),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _tv64Txt(
                                updateNotice ? '发现新版本 · 6.4 预览版' : b.artwork,
                                bold: true,
                                size: 23,
                                color: t.ink,
                                tabular: updateNotice,
                              ),
                              if (updateNotice) ...[
                                const SizedBox(height: 4),
                                _tv64Txt(
                                  '当前版本 6.3   ·   离线演示',
                                  size: 15.5,
                                  bold: true,
                                  color: t.accent,
                                  tabular: true,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (updateNotice) ...[
                      const SizedBox(height: 14),
                      _tv64Divider(t),
                    ],
                    const SizedBox(height: 12),
                    _tv64Txt(hint, size: 17, lines: 3, color: t.inkMuted),
                    if (single) ...[
                      const SizedBox(height: 14),
                      _tv64Badge(
                        t,
                        '原画 1080P60',
                        accent: true,
                        icon: Icons.done_rounded,
                        fontSize: 15,
                      ),
                    ],
                    const SizedBox(height: 14),
                    Expanded(
                      child: ListView(
                        primary: false,
                        children: [
                          for (final (i, word) in items.indexed)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: tvKey(
                                'detail:' + word,
                                word,
                                mode && i == (values['selection'] ?? 1)
                                    ? Icons.done_rounded
                                    : null,
                                () => run(i, word),
                                wide: true,
                                active:
                                    i ==
                                    (values['selection'] ??
                                        (mode || updateNotice ? 1 : 0)),
                                first: i == (mode || updateNotice ? 1 : 0),
                                fixed: true,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
