part of 'framework.dart';

const _tvCreators = [
  '林间的风',
  '阿海漫游记',
  '小北的厨房',
  '日落放映社',
  '耳朵电台',
  '小鹿在路上',
  '阿岚在路上',
  '风的方向',
];
const _trackTimes = ['05:00', '04:12', '03:48', '03:16', '04:08', '03:51'];
const _tvTunes = ['夏日海岸', '云朵的形状', '沿河慢行', '在路上', '城市晚风', '入夜'];
const _tvPosters = [
  '山野纪行',
  '小城烟火',
  '潮汐日记',
  '在路上',
  '晚风现场',
  '走过古城',
  '日落之前',
  '旅途手记',
];
const _tvTints = [
  0xff3a71df,
  0xff4ba6e0,
  0xff8b73da,
  0xff32ad97,
  0xffee776f,
  0xffde8947,
  0xffcaa653,
  0xff5056ad,
  0xff219999,
  0xffc84779,
  0xffa5afbf,
  0xff566584,
];

extension _TvMedia on _Frame {
  void _playTvTrack(int i) {
    _preferences.tvTrack = i;
    _preferences.watch['tvPaused'] = false;
    _preferences.watch['tvSeconds'] = 0;
  }

  static const _designOptions = [
    AstraIcons.heart,
    AstraIcons.hot,
    AstraIcons.area,
    Icons.star_border_rounded,
    Icons.link_rounded,
    AstraIcons.search,
    AstraIcons.recent,
    Icons.live_tv_rounded,
    AstraIcons.grid,
    AstraIcons.prefs,
  ];
  static const _customMarks = [
    Icons.favorite_rounded,
    Icons.star_rounded,
    AstraIcons.hotActive,
    Icons.category_rounded,
  ];
  IconData tvSymbol(String item) {
    final int? chosen = values['symbol:' + item];
    final index = const [
      '关注',
      '热门',
      '分区',
      '已关注分区',
      '链接播放',
      '搜索',
      '观看历史',
      '网络电视',
      '多画面',
      '设置',
    ].indexOf(item);
    return chosen == null || chosen == 0
        ? _designOptions[math.max(0, index)]
        : _customMarks[chosen - 1];
  }

  List<String> get tvSampleItems =>
      List<String>.from(values['tvMenu'] ?? b.items);
  Widget tvNavigationSample() {
    final t = _tv64Tokens;
    return _tv64SquircleCard(
      t: t,
      radius: SurfaceScale64.large,
      color: t.surface,
      borderColor: t.cardHairline,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          children: [
            SizedBox(
              width: 64,
              child: ListView(
                primary: false,
                children: [
                  for (final word in tvSampleItems)
                    if (values['visible:' + word] != false)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Builder(
                          builder: (_) {
                            final active =
                                word ==
                                (values['markActive'] ?? tvSampleItems.first);
                            return DecoratedBox(
                              decoration: ShapeDecoration(
                                color: active
                                    ? t.accentSoft
                                    : t.surfaceSecondary,
                                shape: SurfaceScale64.squircle(
                                  SurfaceScale64.control,
                                  side: BorderSide(
                                    color: active
                                        ? t.accent.withValues(alpha: 0.48)
                                        : t.cardHairline,
                                    width: active ? 1.1 : t.borderWidth,
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(13),
                                child: Icon(
                                  tvSymbol(word),
                                  size: 25,
                                  color: active ? t.accent : t.inkMuted,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                ],
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _tv64Txt('侧栏预览', size: 22, bold: true, color: t.ink),
                  const SizedBox(height: 15),
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: _tv64SquircleCard(
                      t: t,
                      radius: SurfaceScale64.card,
                      color: t.surfaceSecondary,
                      borderColor: t.cardHairline,
                      expand: true,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [photo(6), _tv64CinemaScrim()],
                      ),
                    ),
                  ),
                  const SizedBox(height: 15),
                  _tv64Txt(
                    tvRole == 'icons' ? '选择右侧的入口，更换对应图标。' : '选择一个入口，调整显示与顺序。',
                    size: 17.5,
                    lines: 3,
                    color: t.inkMuted,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
  Widget tvNavEntries(BuildContext context) {
    final list = tvSampleItems;
    Future<void> change(int i, String name) async {
      final icon = tvRole == 'icons';
      final visible = values['visible:' + name] != false;
      final options = icon
          ? ['默认图标', '爱心', '星星', '火焰', '形状']
          : [
              if (i > 0) '上移',
              if (i + 1 < list.length) '下移',
              if (!visible ||
                  list.where((k) => values['visible:' + k] != false).length > 1)
                visible ? '隐藏' : '显示',
            ];
      final selected = await shortChoice(
        context,
        name,
        options,
        icon ? values['symbol:' + name] ?? 0 : -1,
      );
      if (selected == null || !mounted) return;
      update(() {
        values['markActive'] = name;
        if (icon) {
          values['symbol:' + name] = selected;
          return;
        }
        final verb = options[selected];
        if (verb == '上移' || verb == '下移') {
          list.insert(i + (verb == '上移' ? -1 : 1), list.removeAt(i));
          values['tvMenu'] = list;
        } else {
          values['visible:' + name] = !visible;
        }
      });
    }

    return ListView(
      primary: false,
      children: [
        for (final (i, name) in list.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: tvKey(
              'setting:' + name,
              name,
              tvSymbol(name),
              () => change(i, name),
              first: i == 0,
              wide: true,
              value: tvRole == 'icons'
                  ? '更换图标'
                  : values['visible:' + name] == false
                  ? '已隐藏'
                  : '显示',
              fixed: true,
            ),
          ),
      ],
    );
  }

  Widget tvMedia(BuildContext ctx) {
    final t = _tv64Tokens;
    final role = tvRole, id = tvScene;
    final multi = role == 'multi' || role == 'full' || role == 'duo';
    final music = id.startsWith('music-'), wall = id.startsWith('wallpaper');
    final full =
        role == 'play' ||
        role == 'songplayer' ||
        role == 'wallpreview' ||
        role == 'full';
    final batch = role == 'batch';
    final single = role == 'one';
    final search = id == 'video-search' || id == 'music-search';
    final now = id == 'music-now';
    final String query =
        values['query'] ?? (b.stage == 'scroll1' && search ? '海' : '');
    final bool searchingPeople =
        id == 'video-search' && values['focus-title'] == 3;
    final people =
        role == 'people' ||
        id == 'video-mine' ||
        id == 'music-mine' ||
        searchingPeople;
    final artwork =
        role == 'cinema' ||
        (id == 'video-search' && (values['focus-title'] ?? 0) >= 4);
    final isVideoShelf = id.startsWith('video-') || artwork;
    final wideType = b.width >= 1550 ? 1.12 : 1.0;
    final collections = role == 'albums' || role == 'mini' || role == 'folders';
    final isCreator = role == 'creator' || id == 'music-author';
    final isDetail = role == 'detail' || id == 'music-album';

    final settings = {'wall', 'icons', 'list', 'platform'}.contains(role);
    final tracks = role == 'tracks' || role == 'iptv';

    final int start =
        values['page'] ?? (!search && b.stage.startsWith('scroll') ? 4 : 0);
    final options = [
      ...(b.meta['options'] as List? ?? []),
      if (role == 'episodes') start == 0 ? '第 19–36 集' : '第 1–18 集',
    ];
    final seen = Set<int>.from(values['checked'] ?? const <int>{});
    final int length = role == 'episodes'
        ? 18
        : id == 'music-import' || role == 'folders'
        ? 4
        : id == 'video-folder'
        ? (start == 0 ? 26 : 6)
        : tracks || music
        ? 6
        : 8;
    final playback = _preferences;
    final song = id == 'music-player' || now || id == 'music-mini';
    final int offset = song
        ? playback.tvTrack
        : values['image'] ?? (id == 'video-player' ? playback.tvSegment : 0);
    final duration = (id == 'music-player')
        ? [300, 252, 228, 196, 248, 231][offset % 6]
        : 300;
    final bool minimal = values['immersive'] == true;
    final bool video = id == 'video-player';
    final bool pause = (song ? playback.watch['tvPaused'] : values['pause']) == true;
    final pauseIndex = (music || video) && full ? options.indexOf('暂停') : -1;
    final firstControl = switch (id) {
      'video-recommended' => 1,
      'video-popular' => 2,
      _ => pauseIndex < 0 ? 0 : pauseIndex,
    };
    final int index = values['focus-title'] ?? firstControl;
    final int position = (song ? playback.watch['tvSeconds'] : values['seconds']) ?? 100;
    String clock(int seconds) =>
        (seconds ~/ 60).toString().padLeft(2, '0') +
        ':' +
        (seconds % 60).toString().padLeft(2, '0');
    final String? message = values['feedback'];
    const controls = {'下一张', '下一集', '上一集', '上一首', '下一首', '换一批', '刷新'};
    void say(String msg) => update(() => values['feedback'] = msg);
    void submitQuery(String term) => update(() {
      values['query'] = term;
      if (!music && (values['focus-title'] ?? 0) < 2) values['focus-title'] = 2;
      values['recent'] = [
        term,
        ...List<String>.from(values['recent'] ?? const [])
            .where((s) => s != term)
            .take(4),
      ];
    });
    void choose(int i, String word) async {
      if (word.startsWith('第 ') && role == 'episodes') {
        update(() => values['page'] = start == 0 ? 4 : 0);
        return;
      }
      if (search && word == '清空历史') {
        if (await tvConfirm(ctx, '清空最近搜索？', '只清除此页的搜索记录。', '清空') && mounted) {
          update(() => values['recent'] = <String>[]);
        }
        return;
      }
      if (search && (word == '最近搜索' || word == '热搜')) {
        update(() => values['query'] = '');
        return;
      }
      if (word == '移出列表' && id == 'video-later') {
        if (await tvConfirm(ctx, '从稍后再看移除？', '将移除列表第一项，其他视频保留。', '移除') &&
            mounted) {
          update(() => values['removed'] = true);
        }
        return;
      }
      if (word == '清除续播进度' && id == 'video-history') {
        if (await tvConfirm(ctx, '清除续播进度？', '保留观看历史，视频将从头播放。', '清除') &&
            mounted) {
          update(() => values['resetPosition'] = true);
        }
        return;
      }
      if (id == 'music-player' && word == '歌词') {
        update(() => values['lyrics'] = values['lyrics'] != true);
        return;
      }
      if (word == '点赞' || word == '喜欢' || word == '收藏专辑') {
        update(() => values[word] = values[word] != true);
        return;
      }
      if (word == '投币' ||
          word == '同步收藏夹' ||
          word == '同步' ||
          word == '查找歌词' ||
          word == '播放设置') {
        say('离线预览 · ' + word + '需在客户端操作');
        return;
      }
      if (id == 'music-cloud' && word == '删除记录') {
        if (await tvConfirm(ctx, '删除这条云端记录？', '仅演示移除第一项。', '删除') && mounted)
          update(() => values['removed'] = true);
        return;
      }
      if (word == '播放全部' && music) _playTvTrack(0);
      if (word == '切换声音') {
        update(() => values['audio'] = 1 - (values['audio'] ?? 0));
        return;
      }
      if (word == '暂停') {
        update(() {
          if (song) {
            playback.watch['tvPaused'] = !pause;
          } else {
            values['pause'] = !pause;
          }
        });
        return;
      }
      if (word == '沉浸预览') {
        update(() => values['immersive'] = true);
        return;
      }
      if (word == '反选' || word == '全选') {
        update(
          () => values['checked'] = {
            for (int j = 0; j < length; j++)
              if (word == '全选' || !seen.contains(j)) j,
          },
        );
        return;
      }
      if (video &&
          (word == '上一集' && offset == 0 || word == '下一集' && offset == 2)) {
        say(offset == 0 ? '已是第一段' : '已是最后一段');
        return;
      }
      if (controls.contains(word)) {
        final next =
            (offset + (word.startsWith('上') ? -1 : 1)) % (video ? 3 : length);
        update(() {
          if (song) return _playTvTrack(next);
          values['image'] = next;
          if (video) {
            playback.tvSegment = next;
            values['seconds'] = 0;
            values['pause'] = false;
          }
        });
        say('已切换到第 ${next + 1} 项');
        return;
      }
      if (word == '输入关键词') {
        final q = await tvText(ctx, '关键词', initial: query);
        if (mounted && q != null) submitQuery(q);
        return;
      }
      if (word == '取消所选') {
        if (seen.isEmpty) {
          say('请先选择项目');
          return;
        }
        fire('ui.tv.automation-cancel');
        return;
      }
      if (word == '清空历史' && music) {
        fire('ui.tv.music-clear');
        return;
      }
      if (word == '确认' || word == '确认导入') {
        say(seen.isEmpty ? '请先选择项目' : '已确认 ${seen.length} 项 · 本地示例');
        return;
      }
      if (word == '编辑关注') {
        fire('ui.tv.area');
        return;
      }
      if (word == '关注' && (single || batch)) {
        update(() => values['focus-title'] = i);
        return;
      }
      if (word == '倍速') {
        await tvPick(ctx, 'rate', '倍速', _speed64, initial: 2);
        return;
      }
      if (word == '弹幕') {
        update(() => dan = !dan);
        say(dan ? '弹幕已开启' : '弹幕已关闭');
        return;
      }
      if (word == '字幕') {
        update(() => values['subtitle'] = values['subtitle'] != true);
        return;
      }
      if (word == '设为壁纸') {
        say('已应用当前预览 · 仅在此画布展示');
        return;
      }
      if (word == '全屏' && id != 'multi') {
        update(() => values['immersive'] = true);
        return;
      }
      if (word == '后退 10 秒' || word == '快进 10 秒') {
        final secs = (position + (word.startsWith('后') ? -10 : 10))
            .clamp(0, duration);
        update(() {
          if (song) {
            playback.watch['tvSeconds'] = secs;
          } else {
            values['seconds'] = secs;
          }
        });
        return;
      }
      if (word == '全部播放') {
        fire('ui.tv.video-player');
        return;
      }
      if (word == '删除记录' && !music) {
        fire('ui.tv.video-confirm');
        return;
      }
      if (id == 'video-space' && word == '已关注') {
        fire('ui.tv.unfollow-creator');
        return;
      }
      if (id == 'video-season' && word == '追番') {
        fire('ui.tv.unfollow-season');
        return;
      }
      if (word == '取消追番') {
        fire('ui.tv.unfollow-season');
        return;
      }
      if (word == '手机输入') {
        fire('ui.tv.phone-input');
        return;
      }
      if (word == '热门' && id == 'video-popular') return;
      final link = tvLink(word);
      if (link != null && link != b.id) {
        fire(link);
        return;
      }
      update(() => values['focus-title'] = i);
      if (word == '暂停预设' || word == '启用预设') say('$word · 已选 ${seen.length} 项');
    }

    final recent = List<String>.from(values['recent'] ?? const []);
    final suggestions = music
        ? _tvTunes
        : people
        ? _tvCreators.take(6).toList()
        : _tvPosters.take(6).toList();
    Widget searchField() => tvKey(
      'tool:media:输入关键词',
      query.isEmpty ? (music ? '输入歌曲名搜索音乐' : '输入关键词搜索视频') : query,
      Icons.search_rounded,
      () => choose(0, '输入关键词'),
      wide: true,
      first: true,
      value: '按 OK 输入',
      fixed: true,
    );
    Widget suggestionsPanel() => ListView(
      primary: false,
      children: [
        if (recent.isNotEmpty) ...[
          _tv64Txt('最近搜索', size: 21, bold: true, color: t.ink),
          const SizedBox(height: 14),
          tvStrip([
            for (final term in recent)
              tvKey(
                'recent:' + term,
                term,
                Icons.history,
                () => submitQuery(term),
                fixed: true,
              ),
          ]),
          const SizedBox(height: 24),
        ],
        _tv64Txt('大家在搜', size: 21, bold: true, color: t.ink),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (_, box) => Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final (i, term) in suggestions.indexed)
                SizedBox(
                  width: (box.maxWidth - 30) / 3,
                  child: tvKey(
                    'suggestion:' + term,
                    term,
                    null,
                    () => submitQuery(term),
                    wide: true,
                    prefix: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: i < 3 ? t.accentSoft : t.surfaceSecondary,
                        shape: SurfaceScale64.squircle(
                          7,
                          side: BorderSide(
                            color: i < 3
                                ? t.accent.withValues(alpha: 0.40)
                                : t.cardHairline,
                            width: t.borderWidth,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        child: _tv64Txt(
                          '0${i + 1}',
                          bold: true,
                          size: 16,
                          color: i < 3 ? t.accent : t.inkMuted,
                          tabular: true,
                        ),
                      ),
                    ),
                    fixed: true,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    final bar = tvStrip([
      for (final (i, raw) in options.indexed)
        if (!(video &&
                (raw == '上一集' && offset == 0 || raw == '下一集' && offset == 2)) &&
            (!search ||
                (i > 0 &&
                    (raw != '清空历史' || recent.isNotEmpty) &&
                    (raw != '最近搜索' || query.isNotEmpty))))
          tvKey(
            'tool:media:' + raw.toString().split('=').first,
            raw == '追番' && id == 'video-season'
                ? '已追番'
                : raw == '暂停' && pause
                ? '继续播放'
                : values[raw] == true
                ? '已' + raw.toString()
                : raw.toString().split('=').first,
            null,
            () => choose(i, raw.toString().split('=').first),
            first: !now && !search && i == firstControl,
            floating: full,
            destructive: RegExp('删除|清空|清除|移出|取消追').hasMatch(raw.toString()),
            active:
                values[raw] == true ||
                (!search && !now && index == i) ||
                (id == 'video-search' && i == (index < 2 ? 2 : index)),
            fixed: RegExp('删除|清空|取消|确认|移除|登录|退出').hasMatch(raw.toString()),
          ),
    ]);
    final data = List<int>.generate(length, (i) => i);
    if (values['removed'] == true) data.remove(0);
    if (id == 'video-later' && index == 1) data.removeWhere((i) => i.isOdd);
    if (id == 'series' && index > 0)
      data.removeWhere((i) => i % (options.length - 1) != index - 1);
    int artIndex(int i) => id == 'music-mini'
        ? i
        : (i + start + (search ? 0 : index) + offset) % 8;
    String resultTitle(int i) {
      int j = artIndex(i);
      if (id == 'video-history' && i == 0) return '夏日海岸';
      if (role == 'iptv')
        return ['自然频道', '城市生活', '旅行纪实', '人文探索', '体育赛事', '音乐现场'][j % 6];
      if (role == 'areas')
        return ['户外旅行', '美食', '风景', '汽车', '音乐', '生活', '户外运动', '人文'][j];
      if (people) return _tvCreators[j];
      if (id == 'music-dynamics')
        return [
          '北辰 · 海岸之声',
          '晏舟 · 阵雨',
          '林栖 · 风向',
          '南川 · 城市慢行',
          '柏木 · 光年',
          '夕照 · 初夏',
        ][j % 6];
      if (role == 'albums' || role == 'mini')
        return ['海岸之声', '周末在山间', '喜欢的音乐', '睡前精选', '雨夜音乐会', '晚间曲目'][j % 6];
      if (music)
        return _tvTunes[(i + start + (search ? 0 : index) + offset) % 6];
      if (wall) return ['初雪', '炉火', '潮间带', '街角', '灯影', '落日', '海岸', '山谷'][j];
      if (role == 'episodes') return '第 ${i + (start == 0 ? 1 : 19)} 集';
      if (role == 'people' || single || batch && !music) return _stories[j].$3;
      if (role == 'folders') return ['稍后欣赏', '户外纪录片', '音乐现场', '风景合集'][j % 4];
      if (id == 'video-folder') {
        final pos = start == 0 ? i : i + 20;
        const titles = [
          ..._tvPosters,
          '在云端',
          '街角的面包房',
          '清晨的礁石',
          '穿过旧街',
          '周末的午后',
          '远处的塔',
          '海岛慢游',
          '重返山城',
          '林间雪道',
          '今日菜单',
          '冬日沙滩',
          '沿途小镇',
          '夜色里的餐厅',
          '暮色与灯火',
          '蓝色水屋',
          '山地遗迹',
          '雪峰小记',
          '晚餐时分',
        ];
        return (pos + 1).toString().padLeft(2, '0') + '   ' + titles[pos];
      }
      if (start != 0 && isVideoShelf)
        return [
          '林海深处',
          '小巷寻味',
          '南岸漫游',
          '老街影像',
          '午后小店',
          '古城剪影',
          '海边假日',
          '云上山城',
        ][j];
      return _tvPosters[j];
    }

    if (query.isNotEmpty)
      data.removeWhere((i) => !resultTitle(i).contains(query));
    void pick(int i) {
      if (role == 'one') {
        _openTvRoom(artIndex(i));
        return;
      }
      if (batch) {
        update(() {
          if (!seen.remove(i)) seen.add(i);
          values['checked'] = seen;
        });
        return;
      }
      if (wall) {
        fire(
          id == 'wallpaper-library'
              ? 'ui.tv.wallpaper-grid'
              : 'ui.tv.wallpaper-preview',
        );
        return;
      }
      if (role == 'areas') {
        fire('tv.route.AreaRooms');
        return;
      }
      if (role == 'iptv') {
        fire('tv.route.LivePlay');
        return;
      }
      if (role == 'folders') {
        fire('ui.tv.video-folder');
        return;
      }
      if (people) {
        fire(music ? 'ui.tv.music-author' : 'ui.tv.video-space');
        return;
      }
      if (id == 'music-playlists' || id == 'music-mini') {
        fire('ui.tv.music-list');
        return;
      }
      if (role == 'albums') {
        fire('ui.tv.music-album');
        return;
      }
      if (music) {
        final track = now ? i : _tvTunes.indexOf(resultTitle(i));
        if (track >= 0) _playTvTrack(track);
        fire('ui.tv.music-player');
        return;
      }
      fire(
        artwork
            ? 'ui.tv.video-season'
            : role == 'episodes' || role == 'detail'
            ? 'ui.tv.video-player'
            : 'ui.tv.video-detail',
      );
    }

    Widget poster(int i, int j, Widget art, Widget label) {
      final badge = collections
          ? '${(music ? [id == 'music-dynamics' ? 6 : 18, 32, 16, 25, 42, 9] : [26, 15, 8, 12])[i % (music ? 6 : 4)]} ${music ? "首" : "个视频"}'
          : artwork
          ? (j.isOdd ? '全 ${12 + j} 集' : '更新至 ${j + 2} 集')
          : [
              '12:35',
              '08:21',
              '18:30',
              '23:10',
              '05:29',
              '15:42',
              '24:31',
              '09:27',
            ][j];
      final hasProgress =
          (id == 'video-history' || id == 'video-later') &&
          values['resetPosition'] != true &&
          i.isEven;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                art,
                _tv64CinemaScrim(),
                Positioned(
                  right: 9,
                  bottom: hasProgress ? 11 : 9,
                  child: _tv64Badge(
                    t,
                    badge,
                    fontSize: 14.5 * wideType,
                    tabular: true,
                  ),
                ),
                if (hasProgress)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _tv64ProgressBar(
                      t,
                      value: .27 + i * .08,
                      height: 4,
                      overVideo: true,
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                label,
                if (!collections)
                  _tv64Txt(
                    artwork
                        ? '评分 ${(9 - j * .1).toStringAsFixed(1)}  ·  ${j.isEven ? "连载中" : "已完结"}'
                        : id == 'video-space'
                        ? '山野阿澈'
                        : _tvCreators[j],
                    size: 15.5 * wideType,
                    color: t.inkMuted,
                    tabular: artwork,
                  ),
              ],
            ),
          ),
        ],
      );
    }

    Widget queue() => Column(
      children: [
        Row(
          children: [
            _tv64Txt(
              '播放队列  ·  ${_tvTunes.length} 首',
              size: 21 * wideType,
              bold: true,
              color: t.ink,
              tabular: true,
            ),
            const Spacer(),
            _tv64Badge(
              t,
              ['列表循环', '单曲循环', '随机播放'][playback.tvRepeat],
              accent: true,
              icon: Icons.repeat_rounded,
              fontSize: 15.5 * wideType,
              tabular: false,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.separated(
            primary: false,
            itemCount: _tvTunes.length,
            separatorBuilder: (_, __) => const SizedBox(height: 7),
            itemBuilder: (_, i) {
              final current = i == offset;
              return _TvTarget(
                key: ValueKey('media-item:$i'),
                first: current,
                radius: 14,
                invoke: () => pick(i),
                child: _tv64SquircleCard(
                  t: t,
                  radius: 14,
                  color: current ? t.accentSoft : t.surface,
                  borderColor: current
                      ? t.accent.withValues(alpha: 0.48)
                      : t.cardHairline,
                  borderWidth: current ? 1.1 : t.borderWidth,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        if (current) ...[
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: t.accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const SizedBox(width: 3.5, height: 22),
                          ),
                          const SizedBox(width: 11),
                        ],
                        SizedBox(
                          width: 48,
                          child: _tv64Txt(
                            '0${i + 1}',
                            size: 17.5 * wideType,
                            bold: current,
                            color: current ? t.accent : t.inkSubtle,
                            tabular: true,
                          ),
                        ),
                        Expanded(
                          child: _tv64Txt(
                            _tvTunes[i],
                            bold: true,
                            size: 19.5 * wideType,
                            color: current ? t.onAccentSoft : t.ink,
                          ),
                        ),
                        if (current) ...[
                          const SizedBox(width: 12),
                          Icon(
                            pause ? Icons.pause_rounded : Icons.graphic_eq_rounded,
                            size: 21,
                            color: t.accent,
                          ),
                          const SizedBox(width: 7),
                          _tv64Txt(
                            pause ? '已暂停' : '播放中',
                            size: 16.5,
                            bold: true,
                            color: t.accent,
                          ),
                          const SizedBox(width: 28),
                        ],
                        SizedBox(
                          width: b.width * .18,
                          child: _tv64Txt(
                            '北辰',
                            size: 17 * wideType,
                            color: t.inkMuted,
                          ),
                        ),
                        _tv64Txt(
                          _trackTimes[i],
                          size: 17.5 * wideType,
                          color: current ? t.onAccentSoft : t.inkMuted,
                          tabular: true,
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
    );
    Widget mediaGrid() {
      final bool rows = tracks || single || batch || people || role == 'music';
      if (search && query.isEmpty) return suggestionsPanel();
      if (now) return queue();
      final count = rows
          ? 2
          : role == 'episodes'
          ? 6
          : collections && length == 6
          ? 3
          : artwork || collections
          ? 5
          : 4;
      return data.isEmpty
          ? tvStatus(
              '暂无匹配结果',
              Icons.search_rounded,
              '请更换关键词',
              action: '清空条件',
              first: !search,
              run: () => update(() => values['query'] = ''),
            )
          : LayoutBuilder(
              builder: (_, box) => GridView.builder(
                primary: false,
                itemCount: data.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: count,
                  crossAxisSpacing: 15,
                  mainAxisSpacing: 14,
                  mainAxisExtent: rows
                      ? 88
                      : role == 'episodes'
                      ? 69
                      : artwork
                      ? box.maxHeight * .86
                      : collections
                      ? math.min(
                          (box.maxWidth - 56) / count + 60,
                          (box.maxHeight - 16) / 2,
                        )
                      : isVideoShelf
                      ? (box.maxHeight - 14) / 2
                      : ((box.maxWidth - 45) / count * .56 + 60).clamp(
                          150.0,
                          258.0,
                        ),
                ),
                itemBuilder: (_, n) {
                  final i = data[n], j = artIndex(i);
                  final art = photo(id == 'music-dynamics' && j == 0 ? 6 : j);
                  final checked = seen.contains(i);
                  final label = _tv64Txt(
                    (id == 'music-ranking' ? '${i + 1}    ' : '') +
                        resultTitle(i),
                    bold: true,
                    size: 18.5 * wideType,
                    color: checked ? t.onAccentSoft : t.ink,
                    tabular: true,
                  );
                  return _TvTarget(
                    key: ValueKey('media-item:' + i.toString()),
                    first: options.isEmpty && n == 0,
                    invoke: () => pick(i),
                    radius: SurfaceScale64.card,
                    child: _tv64SquircleCard(
                      t: t,
                      radius: SurfaceScale64.card,
                      color: checked ? t.accentSoft : t.surface,
                      borderColor: checked
                          ? t.accent.withValues(alpha: 0.52)
                          : t.cardHairline,
                      borderWidth: checked ? 1.1 : t.borderWidth,
                      expand: true,
                      child: rows
                          ? Row(
                              children: [
                                if (batch)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 15,
                                    ),
                                    child: Icon(
                                      checked
                                          ? Icons.check_box_rounded
                                          : Icons
                                                .check_box_outline_blank_rounded,
                                      color: checked ? t.accent : t.inkMuted,
                                    ),
                                  ),
                                if (people || single || batch && !music)
                                  Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: _tv64Avatar(j, radius: 27),
                                  )
                                else
                                  SizedBox(width: 94, height: 88, child: art),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      label,
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          if (role == 'iptv') ...[
                                            _tv64LiveDot(t, size: 6.5),
                                            const SizedBox(width: 7),
                                          ],
                                          Expanded(
                                            child: _tv64Txt(
                                              people
                                                  ? '最新投稿 · ' + _tvPosters[j]
                                                  : music
                                                  ? (id == 'music-cloud'
                                                            ? '北辰   ·   已听 ${18 + 12 * i}%   ·   '
                                                            : '北辰   ·   ') +
                                                        _trackTimes[_tvTunes
                                                                    .indexOf(
                                                                      resultTitle(
                                                                        i,
                                                                      ),
                                                                    ) <
                                                                0
                                                            ? 0
                                                            : _tvTunes.indexOf(
                                                                resultTitle(i),
                                                              )]
                                                  : role == 'iptv'
                                                  ? '${i + 1}   ·   正在播出'
                                                  : _stories[j].$2,
                                              color: t.inkMuted,
                                              size: 15,
                                              tabular: true,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(right: 16),
                                  child: Icon(
                                    music
                                        ? Icons.music_note_rounded
                                        : Icons.chevron_right_rounded,
                                    color: checked ? t.accent : t.inkSubtle,
                                  ),
                                ),
                              ],
                            )
                          : role == 'episodes'
                          ? Center(child: label)
                          : isVideoShelf || collections
                          ? poster(i, j, art, label)
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [art, _tv64CinemaScrim()],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                    vertical: 11,
                                  ),
                                  child: label,
                                ),
                              ],
                            ),
                    ),
                  );
                },
              ),
            );
    }

    Widget splitVideo() {
      return Row(
        children: [
          for (int i = 0; i < 2; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Builder(
                  builder: (_) {
                    final activeAudio = (values['audio'] ?? 0) == i;
                    return _TvTarget(
                      radius: SurfaceScale64.card,
                      invoke: () => update(() => values['audio'] = i),
                      child: _tv64SquircleCard(
                        t: t,
                        radius: SurfaceScale64.card,
                        color: Colors.black,
                        borderColor: activeAudio
                            ? t.accent.withValues(alpha: 0.78)
                            : Colors.white.withValues(alpha: 0.16),
                        borderWidth: activeAudio ? 1.8 : 1.0,
                        expand: true,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            photo(i),
                            _tv64CinemaScrim(),
                            Positioned(
                              left: 14,
                              bottom: 14,
                              child: _tv64Badge(
                                t,
                                '画面 ${i + 1}',
                                accent: activeAudio,
                                icon: activeAudio
                                    ? Icons.volume_up_rounded
                                    : Icons.volume_off_rounded,
                                fontSize: 15,
                                tabular: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      );
    }

    if (full) {
      return _tvKeys(
        Stack(
          fit: StackFit.expand,
          children: [
            if (multi)
              splitVideo()
            else
              photo(offset + (video || music ? 6 : 0)),
            if (music || id == 'playback-state')
              const ColoredBox(color: Color(0xBD070A12)),
            if (!minimal) ...[
              _tv64CinemaScrim(fullPlayer: true),
              Padding(
                padding: EdgeInsets.all(b.width * .049),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    tvKey(
                      'back',
                      '返回',
                      Icons.arrow_back_rounded,
                      () => fire('back'),
                      fixed: true,
                      floating: true,
                      first: options.isEmpty,
                    ),
                    const Spacer(),
                    if (id == 'playback-state') ...[
                      _tv64Txt(
                        '主播暂未开播',
                        color: Colors.white,
                        bold: true,
                        size: 32,
                        letterSpacing: -0.3,
                      ),
                      const SizedBox(height: 8),
                      _tv64Txt(
                        '可以刷新状态，或选择其他直播间',
                        color: Colors.white.withValues(alpha: 0.78),
                        size: 18,
                      ),
                    ],
                    if (music) ...[
                      Row(
                        children: [
                          DecoratedBox(
                            decoration: ShapeDecoration(
                              shape: SurfaceScale64.squircle(24),
                              shadows: const [
                                BoxShadow(
                                  color: Color(0x88000000),
                                  blurRadius: 28,
                                  offset: Offset(0, 12),
                                ),
                              ],
                            ),
                            child: SizedBox.square(
                              dimension: b.height * .32,
                              child: _tv64SquircleCard(
                                t: t,
                                radius: 24,
                                color: Colors.black,
                                borderColor: Colors.white.withValues(
                                  alpha: 0.22,
                                ),
                                borderWidth: 1.1,
                                expand: true,
                                child: photo(offset + 6),
                              ),
                            ),
                          ),
                          const SizedBox(width: 36),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _tv64Txt(
                                  _tvTunes[offset % 6],
                                  size: 34,
                                  bold: true,
                                  color: Colors.white,
                                  letterSpacing: -0.4,
                                ),
                                const SizedBox(height: 9),
                                _tv64Txt(
                                  '北辰   ·   海岸之声',
                                  color: Colors.white.withValues(alpha: 0.78),
                                  size: 23,
                                ),
                                const SizedBox(height: 22),
                                _tv64Badge(
                                  t,
                                  values['lyrics'] == true
                                      ? '本地曲目暂无歌词'
                                      : pause
                                      ? '已暂停'
                                      : '正在播放',
                                  live: values['lyrics'] != true && !pause,
                                  fontSize: 16,
                                  tabular: false,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                    ],
                    if (message != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _tv64Badge(
                          t,
                          message,
                          fontSize: 16.5,
                          tabular: true,
                        ),
                      ),
                    if (values['subtitle'] == true)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _tv64Badge(
                            t,
                            '海岸线就在前方',
                            fontSize: 22,
                            tabular: false,
                          ),
                        ),
                      ),
                    if (id != 'playback-state' && !music)
                      _tv64Txt(
                        id == 'screenshot'
                            ? '截图完成 · 本地示例'
                            : video
                            ? '夏日海岸 · 第 ${offset % 3 + 1} 段'
                            : b.artwork,
                        size: 32,
                        color: Colors.white,
                        bold: true,
                        tabular: video,
                        letterSpacing: -0.35,
                        shadows: const [
                          Shadow(
                            color: Color(0x99000000),
                            blurRadius: 14,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                    if (music || video) ...[
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _tv64Txt(
                            clock(position),
                            size: 17,
                            bold: true,
                            color: Colors.white,
                            tabular: true,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _tv64ProgressBar(
                              t,
                              value: position / duration,
                              height: 6,
                              semanticsLabel: '播放进度',
                              semanticsValue: (position * 100 / duration)
                                  .round()
                                  .toString(),
                              overVideo: true,
                            ),
                          ),
                          const SizedBox(width: 16),
                          _tv64Txt(
                            clock(duration),
                            size: 17,
                            bold: true,
                            color: Colors.white.withValues(alpha: 0.84),
                            tabular: true,
                          ),
                        ],
                      ),
                    ],
                    if (options.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      bar,
                    ],
                  ],
                ),
              ),
            ] else
              InkWell(
                autofocus: true,
                onTap: () => update(() => values['immersive'] = false),
              ),
          ],
        ),
      );
    }
    final title = Row(
      children: [
        tvKey(
          'back',
          '返回',
          Icons.arrow_back_rounded,
          () => fire('back'),
          fixed: true,
        ),
        const SizedBox(width: 20),
        Expanded(
          child: _tv64Txt(
            b.artwork,
            size: 27,
            bold: true,
            color: t.ink,
            letterSpacing: -0.3,
          ),
        ),
        if (batch)
          _tv64Badge(t, '已选 ${seen.length} 项', accent: true, fontSize: 16.5),
        if (message != null) ...[
          if (batch) const SizedBox(width: 12),
          _tv64Badge(t, message, accent: true, fontSize: 15.5, tabular: true),
        ],
      ],
    );
    final specialized = role == 'colors' || role == 'matrix';
    return _tvKeys(
      Material(
        color: t.canvas,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: b.width * .05,
            vertical: b.height * .05,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title,
              const SizedBox(height: 21),
              if (specialized)
                Expanded(
                  child: GridView.count(
                    primary: false,
                    crossAxisCount: 4,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                    childAspectRatio: 2.0,
                    children: [
                      for (final (i, text) in b.items.indexed)
                        _TvTarget(
                          invoke: () {
                            if (text == '平台显示') {
                              fire('tv.route.SettingsHotAreas');
                              return;
                            }
                            update(() => values['focus-title'] = i);
                          },
                          first: i == 0,
                          child: _tv64SquircleCard(
                            t: t,
                            radius: SurfaceScale64.control,
                            color: index == i ? t.accentSoft : t.surface,
                            borderColor: index == i
                                ? t.accent.withValues(alpha: 0.56)
                                : t.cardHairline,
                            borderWidth: index == i ? 1.2 : t.borderWidth,
                            expand: true,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (role == 'colors')
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(_tvTints[i % 12]),
                                      border: Border.all(
                                        color: index == i
                                            ? Colors.white
                                            : Colors.white.withValues(
                                                alpha: 0.24,
                                              ),
                                        width: index == i ? 2.2 : 1.0,
                                      ),
                                    ),
                                    child: const SizedBox.square(dimension: 46),
                                  )
                                else if (i > 0 && i < 11)
                                  SizedBox.square(
                                    dimension: 39,
                                    child: siteMark(
                                      const [
                                        'bilibili',
                                        'douyu',
                                        'huya',
                                        'douyin',
                                        'kuaishou',
                                        'xiaohongshu',
                                        'cc',
                                        'twitch',
                                        'yy',
                                        'soop',
                                      ][i - 1],
                                    ),
                                  )
                                else
                                  Icon(
                                    i == 0
                                        ? Icons.apps_rounded
                                        : Icons.live_tv_rounded,
                                    size: 32,
                                    color: index == i ? t.accent : t.ink,
                                  ),
                                const SizedBox(height: 11),
                                _tv64Txt(
                                  (index == i ? '✓  ' : '') + text,
                                  size: 18.5,
                                  bold: true,
                                  color: index == i ? t.onAccentSoft : t.ink,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              else if (settings)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: wall
                            ? _tv64SquircleCard(
                                t: t,
                                radius: SurfaceScale64.card,
                                color: t.surface,
                                borderColor: t.cardHairline,
                                expand: true,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [photo(3), _tv64CinemaScrim()],
                                ),
                              )
                            : tvNavigationSample(),
                      ),
                      const SizedBox(width: 38),
                      Expanded(
                        child: wall ? tvRows(ctx, b.items) : tvNavEntries(ctx),
                      ),
                    ],
                  ),
                )
              else ...[
                if (search) ...[searchField(), const SizedBox(height: 14)],
                bar,
                const SizedBox(height: 18),
                if (query.isNotEmpty) ...[
                  _tv64Txt(
                    '正在查找 · ' + query,
                    size: 18,
                    bold: true,
                    color: t.accent,
                  ),
                  const SizedBox(height: 12),
                ],
                Expanded(
                  child: multi
                      ? splitVideo()
                      : isCreator || isDetail || role == 'episodes'
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: b.width * .24,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (isCreator)
                                    _tv64Avatar(1, radius: 54)
                                  else
                                    Flexible(
                                      child: LayoutBuilder(
                                        builder: (_, box) {
                                          final ratio = music ? 1.0 : 1.48;
                                          final height = math.min(
                                            box.maxWidth / ratio,
                                            box.maxHeight,
                                          );
                                          return SizedBox(
                                            width: height * ratio,
                                            height: height,
                                            child: _tv64SquircleCard(
                                              t: t,
                                              color: t.surfaceSecondary,
                                              expand: true,
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  photo(6),
                                                  _tv64CinemaScrim(),
                                                ],
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  const SizedBox(height: 17),
                                  _tv64Txt(
                                    isCreator
                                        ? (music ? '北辰' : '山野阿澈')
                                        : role == 'episodes'
                                        ? '穿越山海'
                                        : music
                                        ? '北辰 · 海岸之声'
                                        : '夏日海岸',
                                    size: 22,
                                    bold: true,
                                    color: t.ink,
                                  ),
                                  const SizedBox(height: 7),
                                  _tv64Txt(
                                    isCreator
                                        ? '创作者 · 最新投稿'
                                        : role == 'episodes'
                                        ? '第一季   ·   共 36 集'
                                        : music
                                        ? '音乐专辑   ·   6 首'
                                        : '旅行纪录片   ·   共 3 段',
                                    size: 16.5,
                                    color: t.inkMuted,
                                    tabular: true,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 24),
                            Expanded(child: mediaGrid()),
                          ],
                        )
                      : mediaGrid(),
                ),
                if (id == 'music-mini') ...[
                  const SizedBox(height: 14),
                  _tv64SquircleCard(
                    t: t,
                    radius: SurfaceScale64.card,
                    color: t.surfaceSecondary,
                    borderColor: t.cardHairline,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Expanded(
                            child: tvKey(
                              'mini-open',
                              _tvTunes[offset % 6] + '    ·    北辰',
                              Icons.music_note_rounded,
                              () => fire('ui.tv.music-player'),
                              wide: true,
                              fixed: true,
                            ),
                          ),
                          const SizedBox(width: 12),
                          tvKey(
                            'mini-toggle',
                            pause ? '继续播放' : '暂停',
                            pause
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                            () => choose(0, '暂停'),
                          ),
                          const SizedBox(width: 12),
                          tvKey(
                            'mini-next',
                            '下一首',
                            Icons.skip_next_rounded,
                            () => choose(0, '下一首'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
