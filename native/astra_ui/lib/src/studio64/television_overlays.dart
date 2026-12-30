part of 'framework.dart';

const _tvLinks = {
  '分类视图': 'refresh-name',
  '刷新计划': 'refresh-job-value',
  '定时刷新': 'refresh-time',
  '更多平台': 'platforms',
  '已关注分区': 'followed-areas',
  '保留数量': 'history-limit',
  '清空历史': 'clear-history',
  '手机输入': 'phone-input',
  '用手机输入': 'phone-input',
  '手机发送': 'wallpaper-send',
  '播放列表': 'iptv',
  '画面布局': 'multi-layout',
  '主辅叠加': 'multi-overlay',
  '弹幕范围': 'multi-danmaku',
  '帮助': 'multi-help',
  '关注': 'video-following',
  '稍后再看': 'video-later',
  '收藏夹': 'video-folders',
  '历史记录': 'video-history',
  '追番': 'anime',
  '追剧': 'series',
  '动态': 'video-dynamics',
  '推荐': 'video-recommended',
  '热门': 'video-popular',
  '打开播放器': 'music-player',
  '播放队列': 'music-queue',
  '播放模式': 'music-mode',
  '新建歌单': 'music-add',
  '导入歌单': 'music-import',
  '喜欢的音乐': 'music-list',
  '每日推荐': 'music-daily',
  '排行榜': 'music-ranking',
  '选择来源': 'music-source',
  '关注的音乐人': 'music-artists',
  '哔哩哔哩关注': 'music-follow',
  '最近播放': 'music-recent',
  '云端记录': 'music-cloud',
  '背景设置': 'wallpaper',
  '壁纸设置': 'wallpaper',
  '主题色': 'colors',
  '弹幕列表': 'chat',
  '弹幕屏蔽': 'room-shield',
  '批量管理关注': 'batch-follow',
  '观看历史上限': 'history-limit',
  '纯色与渐变': 'wallpaper-solid',
  '壁纸图库': 'wallpaper-library',
  '网络图片': 'wallpaper-api',
  '视频壁纸': 'wallpaper-video',
  '清除背景': 'wallpaper-clear',
  '显示参数': 'wallpaper-display',
  '自定义数量': 'custom-limit',
  '操作菜单': 'multi-actions',
  '更换房间': 'one',
  '画质': 'quality',
  '线路': 'line',
  '画面设置': 'multi-options',
  '布局方案': 'overlay-preset',
  '主画面': 'overlay-choice',
  '弹幕设置': 'room-danmaku',
  '录制': 'room-record',
  '直播工具': 'room-tools',
  '添加关键词': 'keyword',
  '关键词列表': 'delete-block',
  '醒目留言': 'super',
  '房间列表': 'room-list',
  '本房间音量增益': 'gain',
  '截取视频帧': 'screenshot',
  '开始轮播': 'rotation-order',
  '定时打开': 'appointment',
  '自定义时长': 'timer-number',
  '自定义位置': 'rewind-position',
  '批量选择': 'batch',
  '修改本地名称': 'area-name',
  '输入房间链接': 'add-queue',
  '从关注选择': 'one',
  '从历史选择': 'one',
  '合并关联组': 'relate-merge',
  '解除关联': 'relate-delete',
  '修改时间': 'edit-time-type',
  '取消定时': 'appointment-cancel',
  '按标签预设': 'automation-tags',
  '批量操作': 'automation-batch',
  '删除预设': 'automation-remove',
  '取消所选': 'automation-cancel',
  '设置标签': 'tags',
  '开播提醒': 'alert',
  '加入房间列表': 'add-queue',
  '房间备注': 'room-notes',
  '新建标签': 'tag-add',
  '选择本页房间': 'batch',
  '优先标签': 'tags-list',
  '次选标签': 'tags-list',
  '直播平台': 'platforms',
  '播放': 'video-player',
  '继续播放': 'video-player',
  '选择分集': 'video-parts',
  '评论': 'video-comments',
  '收藏': 'video-favorite',
  '创作者空间': 'video-space',
  '作品排序': 'video-order',
  '选集': 'video-parts',
  '视频详情': 'video-detail',
  '从本机历史移除': 'video-confirm',
  '加入歌单': 'music-save',
  '作者主页': 'music-author',
  '重命名': 'music-rename',
  '删除歌单': 'music-delete',
  '选择推荐来源': 'music-source',
  '清空最近播放': 'music-clear',
  '输入歌单链接': 'music-import-url',
  '新建歌单并加入': 'music-add',
  '音质': 'music-quality',
  '清空搜索': 'recent-clear',
  '换台': 'room-list',
};
const _tvDescriptions = {
  'first-run': '此工作台使用本地示例。真实直播内容来自相应平台，观看和使用请遵守平台规则。预览选择仅在本页生效。',
  'exit': '退出应用后将停止播放。下次打开时可以从观看历史继续。',
  'wallpaper-clear': '清除当前背景后，页面将恢复为系统主题背景。',
  'clear-history': '清空后，已记录的观看条目将从本机历史中移除。关注和分组保持原样。',
  'history-prune': '更早的观看记录将被移除，保留最近的条目。',
  'recent-clear': '已输入的历史关键词将从这台电视移除。',
  'area-delete': '分区会从关注列表移除，已关注的主播仍保留。',
  'multi-confirm': '保留其他画面，只更换指定的窗口。',
  'delete-block': '删除后，带有这个关键词的弹幕可以再次出现。',
  'relate-merge': '两组房间将合并到同一组，重复房间只保留一次。',
  'relate-delete': '保留其他关联和已关注的房间。',
  'appointment-cancel': '取消后，这台设备将不再按该计划打开房间。',
  'automation-remove': '删除后，这组房间开播时不会再自动打开。',
  'automation-cancel': '只影响本次选中项，其余预设继续生效。',
  'unfollow': '房间将从你的关注列表移除。',
  'alert': '只有当前选择的主播会继续显示开播提醒。',
  'follow-tags': '已选择的两个房间会一起加入户外分组。',
  'unfollow-season': '移出追番列表，保留观看进度。',
  'unfollow-creator': '这位创作者不再显示在你的关注动态中。',
  'music-delete': '只删除歌单和其中的排序，保留原曲。',
  'music-clear': '已听歌曲将从本机的最近播放列表移除。',
  'video-confirm': '只移除这条观看记录，保留其他历史。',
};

extension _TvOverlays on _Frame {
  String get tvScene =>
      b.id.startsWith('detail.tv') ? b.id.substring(9) : b.id.substring(6);
  String get tvRole => b.meta['layout'] ?? b.kind;
  String? tvLink(String name) {
    if (tvScene == 'song' && name == '创作者空间') return 'ui.tv.music-author';
    if (tvScene == 'video-actions' && name == '作者投稿')
      return 'ui.tv.video-space';
    if (tvScene == 'video-actions' && name == '相关推荐')
      return 'ui.tv.video-recommended';
    if (tvScene == 'video-areas' && name == '排行榜') return null;
    if (tvScene == 'music-search' && name == '清空历史') return null;
    if (_tvDestinations.containsKey(name)) return _tvDestinations[name];
    if (name == '取消关注')
      return 'ui.tv.' + (tvScene == 'area' ? 'area-delete' : 'unfollow');
    if (name == 'IPTV设置') return 'tv.shell.Iptv';
    if (name == '导入与备份') return 'tv.shell.Backup';
    if (name == '关于 PureLive') return 'tv.shell.About';
    if (name == '打开分区') return 'tv.route.AreaRooms';
    if (name == '前往登录') return 'tv.shell.SettingsAccount';
    if (name == '返回' ||
        name == '退出全屏' ||
        name == '关闭' ||
        name == '取消' ||
        name == '知道了')
      return 'back';
    if (tvScene == 'mode')
      return {
        '直播': 'tv.route.Initial',
        '视频': 'ui.tv.video-home',
        '音乐': 'ui.tv.music-now',
      }[name];
    if (tvScene == 'multi' && name == '全屏') return 'ui.tv.multi-full';
    if (tvScene == 'multi-actions' && ['画质', '线路'].contains(name))
      return name == '画质' ? 'ui.tv.multi-quality' : 'ui.tv.multi-line';
    if (tvScene == 'video-player' && name == '画质') return 'ui.tv.video-quality';
    if (tvScene == 'music-discover' && name == '动态')
      return 'ui.tv.music-dynamics';
    if (tvScene.startsWith('music-') && name == '播放全部')
      return 'ui.tv.music-player';
    if (tvScene == 'appointment' && name == '每天')
      return 'ui.tv.appointment-time';
    if (tvScene == 'edit-time-type') return 'ui.tv.edit-time';
    if (name == '平台显示') return 'tv.route.SettingsHotAreas';
    if (name == '筛选')
      return tvScene.contains('automation')
          ? 'ui.tv.automation-filter'
          : 'ui.tv.picker-key';
    final dest = _tvLinks[name];
    return dest == null || dest == tvScene ? null : 'ui.tv.' + dest;
  }

  Widget tvScenePage(BuildContext ctx) {
    if (tvScene == 'controls') return tvLive(ctx);
    if (const {
      'favorites',
      'popular',
      'areas',
      'search',
      'history',
      'settings',
      'appearance',
      'navigation',
      'playback',
      'danmaku',
      'accounts',
      'general',
      'danmaku-page',
      'section',
    }.contains(tvScene))
      return tvShell(ctx);
    if (const {
      'dialog',
      'confirm',
      'notice',
      'drawer',
      'form',
      'choice',
      'check',
      'help',
      'qr',
      'chat',
      'super',
      'comments',
      'state',
      'order',
    }.contains(tvRole))
      return tvOverlay(ctx);
    return tvMedia(ctx);
  }

  // Geometry shared by the TV wall's dialogs. The picker owns focus. Video
  // bounds and the active-cell edge never become remote targets.
  Widget _tvWallPreview(Rect panel) {
    final t = _tv64Tokens;
    final choice = values['choice'] as int? ?? 0;
    final layout = tvScene == 'multi-layout' ? choice : 0;
    final overlay = tvScene.contains('overlay') || layout == 5;
    Widget picture(int source, int slot, BoxFit fit) => ColoredBox(
      color: Colors.black,
      child: Image(
        key: ValueKey('tv-fit-$slot'),
        image: img(
          source < _stories.length ? _stories[source].$1 + '.jpg' : 'fly_1.jpg',
        ),
        fit: fit,
        gaplessPlayback: true,
      ),
    );
    if (!overlay || values['picked:启用主辅叠加'] == false) {
      final (rows, columns) = switch (layout) {
        1 => (2, 1),
        2 => (2, 2),
        3 => (2, 3),
        4 => (3, 3),
        _ => (1, 2),
      };
      final override = values['list:画面比例'] as int? ?? 0;
      final global = StudioVideoModes64.fitIndex(values['videoFitIndex']);
      Widget cell(int index) {
        final selected = index == 0 && tvScene == 'multi-options';
        final fit = selected && override > 0
            ? StudioVideoModes64.fitIndex(override - 1)
            : global;
        return Stack(
          fit: StackFit.expand,
          children: [
            picture(index, index, StudioVideoModes64.fits[fit]),
            if (selected && values['picked:画面边框'] != false)
              DecoratedBox(
                key: const ValueKey('tv-fit-border'),
                decoration: BoxDecoration(
                  border: Border.all(width: 2.2, color: t.accent),
                ),
              ),
            if (tvScene == 'multi-danmaku' &&
                (choice == 2 || choice == 1 && index == 0))
              Align(
                alignment: const Alignment(0, -.65),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xCC0A0E17),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 0.85,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: _tv64Txt(
                      '好清楚的画面！',
                      size: 18,
                      bold: true,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            if (index == 0 && values['paused'] == true)
              Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xCC0A0E17),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.24),
                      width: 1.0,
                    ),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(10),
                    child: Icon(
                      Icons.pause_rounded,
                      color: Colors.white,
                      size: 44,
                    ),
                  ),
                ),
              ),
          ],
        );
      }

      final grid = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int row = 0; row < rows; row++)
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int column = 0; column < columns; column++)
                    Expanded(child: cell(row * columns + column)),
                ],
              ),
            ),
        ],
      );
      if (tvScene != 'multi-layout') return grid;
      // All columns must remain visible while comparing grid layouts.
      final left = panel.center.dx < b.width / 2;
      return ColoredBox(
        color: Colors.black,
        child: Padding(
          padding: EdgeInsets.only(
            left: left ? panel.right + 24 : 24,
            right: left ? 24 : b.width - panel.left + 24,
          ),
          child: Center(
            child: AspectRatio(aspectRatio: b.width / b.height, child: grid),
          ),
        ),
      );
    }

    // Reserve the open panel's side. A right-hand auxiliary window stays
    // visible beside the drawer instead of being buried underneath it.
    const gap = 24.0;
    final left = panel.center.dx < b.width / 2;
    final safe = Rect.fromLTRB(
      left ? panel.right + gap : gap,
      gap,
      left ? b.width - gap : panel.left - gap,
      b.height - gap,
    );
    final main = tvScene == 'overlay-choice'
        ? choice
        : values['list:主画面'] as int? ?? 0;
    final second = values['list:辅画面'] as int? ?? (main == 0 ? 1 : 0);
    final auxiliary = [
      if (second != main) second,
      for (int i = 0; i < _stories.length; i++)
        if (i != main && i != second) i,
    ];
    final count = tvScene == 'overlay-preset'
        ? const [1, 4, 5][choice]
        : (values['list:辅画面数量'] as int? ?? 0) + 1;
    final fraction = tvScene == 'multi-overlay'
        ? ((values['list:大小'] as int? ?? 3) + 3) * .05
        : count == 1
        ? .30
        : .20;
    final corner = values['list:位置'] as int? ?? 1;
    final shape = values['list:形状'] as int? ?? 0;
    final width = math.min(
      b.width * fraction,
      safe.width * (count == 1 ? .91 : .44),
    );
    final height = shape == 2 ? width : width * 9 / 16;
    final radius = BorderRadius.circular(
      shape == 2
          ? width / 2
          : shape == 1
          ? 0
          : 16,
    );
    const positions = [
      Alignment.topLeft,
      Alignment.topRight,
      Alignment.bottomLeft,
      Alignment.bottomRight,
      Alignment.center,
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        picture(main, 0, BoxFit.cover),
        for (int i = 0; i < count; i++)
          Positioned.fromRect(
            rect: positions[count == 1 ? corner : i].inscribe(
              Size(width, height),
              safe,
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: values['picked:边框'] == false
                      ? null
                      : Border.all(color: t.accent, width: 2.2),
                ),
                child: picture(auxiliary[i], i + 1, BoxFit.cover),
              ),
            ),
          ),
      ],
    );
  }

  Widget tvOverlay(BuildContext ctx) {
    final t = _tv64Tokens;
    final kind = tvRole;
    final confirm = kind == 'confirm' || kind == 'notice';
    final small = confirm || kind == 'qr' || kind == 'help' || kind == 'state';
    final items = b.items;
    final chat = {'chat', 'super', 'comments'}.contains(kind);
    final form = kind == 'form';
    final viewing =
        {
          'room-list',
          'room-settings',
          'room-tools',
          'room-danmaku',
          'room-shield',
          'room-record',
          'rotation-time',
          'rewind-position',
          'keyword',
          'shared-overlay',
          'overlay-choice',
          'overlay-preset',
        }.contains(tvScene) ||
        tvScene.startsWith('multi') ||
        chat ||
        {
          'quality',
          'line',
          'timer',
          'rewind',
          'gain',
          'timer-number',
          'queue',
          'queue-item',
          'rotation-order',
          'delete-block',
          'video-parts',
          'video-quality',
          'video-actions',
        }.contains(tvScene);
    final size = Size(b.width, b.height);
    final geometry = PanelGeometry64.bounds(
      size,
      small
          ? PanelMode64.confirm
          : chat
          ? PanelMode64.conversation
          : PanelMode64.choice,
      preferredWidth: small ? 562 : 488,
      preferredHeight: small
          ? (kind == 'qr'
                ? 407
                : (tvScene == 'exit' ||
                          (confirm && b.record['backplate'] != null)
                      ? (b.scale > 1 ? 310 : 268)
                      : 316))
          : chat
          ? b.height
          : math.min(b.height, 138 + items.length * (form ? 102.0 : 72.0)),
      tv: true,
      left: widget.hand,
    );
    void close() => fire('back');
    final ended = values['result'] as String?;
    final selectionInHeader =
        kind == 'choice' &&
        (tvScene.startsWith('multi-') || tvScene.startsWith('overlay-'));
    final caption = kind == 'qr'
        ? '跨屏连接'
        : switch (kind) {
            'form' =>
              tvScene == 'text' || tvScene == 'keyboard'
                  ? '使用屏幕键盘或语音输入'
                  : '编辑内容',
            'check' => '多选',
            'choice' => tvScene == 'video-favorite' ? '可选多个收藏夹' : '选择一项',
            'chat' || 'super' => '当前直播间',
            'order' => '调整顺序',
            'comments' => '视频讨论',
            'drawer' => '快捷操作',
            _ => '',
          };
    final back = b.record['backplate'] as List?;
    final parent = widget.visit?.mediaOrigin;
    final plate =
        parent ??
        (back == null
            ? null
            : SurfaceSpec64([
                back.first + '--' + b.profile,
                b.width,
                b.height,
                b.dark,
                'page',
                '默认',
                'tv',
                '受保护',
              ], back.last));
    final background = Positioned.fill(
      child: IgnorePointer(
        child: ExcludeFocus(
          child:
              tvScene == 'video-quality' ||
                  tvScene == 'video-parts' ||
                  tvScene == 'music-queue' ||
                  tvScene == 'music-quality'
              ? photo(6)
              : plate != null && back != null
              ? ExcludeSemantics(
                  child: SurfaceFrame64(
                    key: ValueKey(plate.key),
                    spec: plate,
                    passive: true,
                    image: widget.image,
                    onAction: (_) {},
                    fontFamily: widget.fontFamily,
                    fontScale: widget.fontScale,
                    theme: widget.theme,
                    density: widget.density,
                    reduce: true,
                    hand: widget.hand,
                  ),
                )
              : viewing
              ? tvScene.startsWith('multi') || tvScene.contains('overlay')
                    ? _tvWallPreview(geometry)
                    : photo(tvScene.startsWith('video') ? 6 : 0)
              : ColoredBox(
                  color: t.canvas,
                  child: Padding(
                    padding: EdgeInsets.all(b.height * .07),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _tv64Txt(
                          tvScene.startsWith('music')
                              ? '我的音乐'
                              : tvScene.contains('history')
                              ? '观看历史'
                              : tvScene.contains('wallpaper')
                              ? '背景设置'
                              : '关注',
                          size: 27,
                          bold: true,
                          color: t.ink,
                          letterSpacing: -0.3,
                        ),
                        const SizedBox(height: 22),
                        Expanded(
                          child: tvGrid([0, 1, 2, 3, 4, 5, 6, 7], first: false),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
    Widget body;
    if (small) {
      final opts = kind == 'notice' ? items.reversed.toList() : items;
      final qr = kind == 'qr';
      final isDestructiveConfirm =
          confirm &&
          opts.length > 1 &&
          RegExp('删|移除|解除|取消|清|退出').hasMatch(opts.last);
      final desc =
          _tvDescriptions[tvScene] ??
          (qr
              ? b.items.first
              : kind == 'help'
              ? '方向键移动白色焦点框，确认键打开当前画面的操作。主音频跟随扬声器标记。'
              : tvScene == 'journal'
              ? '开启本地记录后可查看这个房间的观看时间。'
              : '平台授权必须在实际客户端完成。工作台只展示入口。');
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _tv64IconEmblem(
                t,
                qr
                    ? Icons.devices_rounded
                    : isDestructiveConfirm
                    ? Icons.warning_amber_rounded
                    : Icons.info_outline_rounded,
                size: 42,
                iconSize: 22,
                destructive: isDestructiveConfirm,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: _tv64Txt(
                  b.artwork,
                  size: 23,
                  bold: true,
                  color: t.ink,
                  lines: 2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          Expanded(
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (qr)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _tv64SquircleCard(
                          t: t,
                          radius: SurfaceScale64.card,
                          color: t.surfaceSecondary,
                          borderColor: t.accent.withValues(alpha: 0.36),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Icon(
                              Icons.qr_code_scanner_rounded,
                              size: 92,
                              color: t.accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  _tv64Txt(desc, size: 18.5, color: t.inkMuted, lines: 6),
                  if (qr || confirm) ...[
                    const SizedBox(height: 12),
                    _tv64Badge(
                      t,
                      qr ? '离线示意 · 未开启配对服务' : '本地预览 · 仅演示此选择',
                      accent: true,
                      fontSize: 14.5,
                      tabular: false,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: tvStrip([
              if (qr)
                tvKey(
                  'close',
                  '关闭',
                  null,
                  close,
                  fixed: true,
                  first: true,
                  active: true,
                )
              else
                for (final (i, label) in opts.indexed)
                  tvKey(
                    'safety:$i',
                    label,
                    null,
                    () {
                      if ((i == 0 && confirm) ||
                          label == '返回' ||
                          label == '知道了' ||
                          label == '关闭')
                        return close();
                      if (label == '前往登录') {
                        fire('tv.shell.SettingsAccount');
                        return;
                      }
                      update(() => values['result'] = label + ' · 演示结束');
                    },
                    first: i == 0,
                    fixed: true,
                    active: kind == 'notice' ? i == 1 : i == 0,
                    destructive:
                        i > 0 && RegExp('删|移除|解除|取消|清|退出').hasMatch(label),
                  ),
            ]),
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (caption.isNotEmpty)
                      _tv64Txt(
                        selectionInHeader
                            ? values['feedback'] ?? caption
                            : caption,
                        size: 15,
                        color: t.accent,
                        bold: true,
                        tabular: true,
                      ),
                    _tv64Txt(
                      tvScene == 'multi-actions' && values['paused'] == true
                          ? '画面 1 · 已暂停'
                          : b.artwork,
                      size: 22,
                      bold: true,
                      color: t.ink,
                      lines: 2,
                      tabular: true,
                    ),
                  ],
                ),
              ),
              tvKey(
                'leave',
                '返回',
                Icons.arrow_back_rounded,
                close,
                fixed: true,
              ),
            ],
          ),
          const SizedBox(height: 13),
          _tv64Divider(t),
          const SizedBox(height: 13),
          Expanded(child: chat ? tvChat() : tvRows(ctx, items)),
          if (!selectionInHeader && values['feedback'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: t.accentSoft,
                  shape: SurfaceScale64.squircle(
                    SurfaceScale64.control,
                    side: BorderSide(
                      color: t.accent.withValues(alpha: 0.36),
                      width: t.borderWidth,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: _tv64Txt(
                    values['feedback'],
                    size: 15.5,
                    bold: true,
                    color: t.onAccentSoft,
                    lines: 2,
                    tabular: true,
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return _tvKeys(
      Stack(
        children: [
          background,
          Positioned.fill(
            child: ColoredBox(
              color: const Color(
                0xFF050810,
              ).withValues(alpha: viewing ? 0.30 : 0.76),
            ),
          ),
          Positioned.fill(
            child: Semantics(
              label: '关闭',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: close,
              ),
            ),
          ),
          Positioned.fromRect(
            rect: geometry,
            child: SurfacePanel64(
              bounds: geometry,
              available: size,
              tv: true,
              child: Padding(
                padding: EdgeInsets.all(small ? 26 : 20),
                child: ended == null
                    ? body
                    : tvStatus(
                        ended,
                        Icons.check_circle_outline_rounded,
                        '示例操作未写入设备',
                        action: '返回',
                        run: close,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget tvChat() {
    final t = _tv64Tokens;
    final paid = tvRole == 'super', comments = tvRole == 'comments';
    final bool stopped = values['pause'] == true;
    const messages = [
      '这里是哪里呀？',
      '这条小路一直通到湖边吗？',
      '今天能看到日照金山吗？',
      '刚才掠过的是鹰？',
      '山风好大，注意保暖',
      '海拔多少？',
      '终于等到日落了！',
      '这座山上的雪真漂亮。',
    ];
    final count = paid ? 3 : messages.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!paid)
          tvStrip([
            for (final (i, item) in b.items.indexed)
              tvKey(
                'chat:' + item,
                item == '暂停滚动' && stopped ? '继续滚动' : item,
                null,
                () {
                  if (item == '返回') {
                    fire('back');
                    return;
                  }
                  if (item == '回到最新' && subpageScroll.hasClients)
                    subpageScroll.jumpTo(
                      subpageScroll.position.maxScrollExtent,
                    );
                  update(() {
                    values['chatOrder'] = i;
                    values['pause'] = item == '暂停滚动' && !stopped;
                  });
                },
                first: i == 0,
                active: comments && (values['chatOrder'] ?? 0) == i,
              ),
          ]),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.builder(
            controller: subpageScroll,
            itemCount: count,
            itemBuilder: (context, i) {
              final j = comments && values['chatOrder'] == 1
                  ? count - 1 - i
                  : i;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _TvTarget(
                  radius: SurfaceScale64.card,
                  invoke: () => update(() => values['feedback'] = messages[j]),
                  first: paid && i == 0,
                  child: _tv64SquircleCard(
                    t: t,
                    radius: SurfaceScale64.card,
                    color: paid
                        ? Color.alphaBlend(
                            t.accent.withValues(alpha: 0.16),
                            t.surfaceSecondary,
                          )
                        : t.surfaceSecondary,
                    borderColor: paid
                        ? t.accent.withValues(alpha: 0.48)
                        : t.cardHairline,
                    child: Padding(
                      padding: EdgeInsets.all(
                        comments && b.profile == 'fire' ? 12 : 15,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _tv64Avatar(j, radius: 14),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _tv64Txt(
                                  _stories[j].$3,
                                  bold: true,
                                  color: t.accent,
                                  size: 17,
                                ),
                              ),
                              if (comments)
                                _tv64Txt(
                                  '赞  ${[216, 118, 86, 65, 52, 31, 18, 6][j]}',
                                  size: 15.5,
                                  color: t.inkMuted,
                                  tabular: true,
                                ),
                              if (paid)
                                _tv64Badge(
                                  t,
                                  ['¥30', '¥50', '¥30'][i],
                                  accent: true,
                                  fontSize: 16,
                                  tabular: true,
                                ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          _tv64Txt(
                            messages[j],
                            size: 17.5,
                            color: t.ink,
                            lines: 4,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (paid) tvKey('close', '关闭', null, () => fire('back'), fixed: true),
      ],
    );
  }

  String? invalidField(String label, String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '请填写' + label;
    if (label.contains('时分') || label.contains('24 小时')) {
      if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(value))
        return '请使用 00:00 到 23:59 的时间';
    }
    if (label == '本地日期') {
      final date = DateTime.tryParse(value);
      if (date == null || date.toIso8601String().split('T').first != value)
        return '请填写有效日期，例如 2026-12-13';
    }
    if (label == '标签名称' && value.characters.length > 15) return '标签最多 15 个字';
    final limits = const {
      '播放秒数': (5, 86400),
      '分钟数': (1, 525600),
      '位置秒数': (0, 100),
      '保留数量': (1, 100000),
      '间隔分钟': (1, 525600),
      '倒计时秒数': (1, 86400),
    }[label];
    if (limits != null) {
      final n = int.tryParse(value);
      if (n == null || n < limits.$1 || n > limits.$2)
        return label + '须介于 ${limits.$1} 和 ${limits.$2} 之间';
    }
    return null;
  }

  Widget tvRows(BuildContext ctx, List<String> source) {
    final t = _tv64Tokens;
    final folders = tvScene == 'video-favorite';
    final form = tvRole == 'form',
        order = tvRole == 'order',
        select = tvRole == 'choice',
        multi = tvRole == 'check';
    final items = List<String>.from(values['sequence'] ?? source);
    final fields = {
      for (final item in source)
        if (form && item.contains('='))
          item.split('=').first: item.split('=').last,
    };
    final qty = items.length;
    final held = values['held'];
    void say(String note) => update(() => values['feedback'] = note);
    void save() => update(() => values['result'] = '已保存本次预览');
    String init(String key, String seed) =>
        values['input:' + key] ??
        (RegExp('^输入|^填写|^粘贴|^请输入|^主播、').hasMatch(seed) ? '' : seed);
    Widget line(int i, String option) {
      final name = option.split('=').first;
      final value = tvScene == 'shared-overlay' && name == '布局方案'
          ? const ['单角悬浮', '双角悬浮', '三角悬浮', '四角铺开'][values['list:辅画面数量'] ?? 0]
          : option.contains('=')
          ? option.split('=').last
          : '';
      final field = fields.containsKey(name);
      final check = multi && !['保存', '新建标签', '清空选择'].contains(name);
      final toggle = value == '开' || value == '关';
      final enabled = values['picked:' + name] ?? value == '开';
      final selected = folders
          ? (values['folder:' + name] ?? i == 0) as bool
          : check
          ? enabled
          : order
          ? held == name
          : select
          ? (values['choice'] ??
                    (tvScene == 'music-mode'
                        ? widget.visit?._preferences.tvRepeat
                        : 0) ??
                    0) ==
                i
          : false;
      final commit = {
        '保存',
        '确认',
        '创建',
        '添加',
        '跳转',
        '完成',
        '识别房间',
        '打开链接',
        '识别歌单',
        '应用',
        '保存顺序',
        '预览',
      }.contains(name);
      final incomplete =
          commit &&
          form &&
          {
            'music-import-url',
            'music-add',
            'music-rename',
            'keyboard',
            'text',
          }.contains(tvScene) &&
          fields.entries.any(
            (e) => invalidField(e.key, init(e.key, e.value)) != null,
          );
      final risk = RegExp('删除|退出|取消关注|移出|移除|清空|清除|取消定时|解除关联').hasMatch(name);
      if (field)
        return Padding(
          padding: const EdgeInsets.only(bottom: 16, top: 6),
          child: TextFormField(
            key: ValueKey(
              'field:' + name + (values['cleared'] ?? 0).toString(),
            ),
            initialValue: init(name, value),
            autofocus: i == 0,
            onChanged: (s) {
              values['input:' + name] = s;
              if (tvScene == 'music-import-url' ||
                  tvScene == 'music-add' ||
                  tvScene == 'music-rename' ||
                  tvScene == 'keyboard' ||
                  tvScene == 'text')
                update(() => values.remove('feedback'));
            },
            style: TextStyle(
              fontSize: 19,
              color: t.ink,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
            cursorColor: t.accent,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (s) {
              if (fields.length != 1) return;
              final error = invalidField(name, s);
              if (error != null) {
                say(error);
                return;
              }
              if (tvScene != 'music-import-url') save();
            },
            decoration: _tv64InputDecoration(
              t,
              labelText: name,
              hintText: value,
              radius: SurfaceScale64.control,
            ),
          ),
        );
      final list =
          _tvChoices[name] ??
          switch (name) {
            '音量增益' => ['0dB', '3dB', '6dB', '9dB'],
            '大小' when tvScene == 'multi-overlay' => [
              '15%',
              '20%',
              '25%',
              '30%',
              '35%',
              '40%',
              '45%',
            ],
            '音量' ||
            '播放器音量' ||
            '大小' ||
            '遮罩浓度' => List.generate(11, (i) => '${i * 10}%'),
            '模糊程度' => ['0', '2', '4', '8', '12'],
            '画面比例' =>
              b.id == 'ui.tv.multi-options'
                  ? StudioVideoModes64.wallLabels
                  : StudioVideoModes64.labels,
            '适配方式' => ['自动', '完整', '覆盖', '拉伸'],
            '弹幕字号' => ['14', '16', '18', '20', '24', '28'],
            '弹幕速度' => ['65 px/s', '95 px/s', '120', '150'],
            '位置' => ['左上角', '右上角', '左下角', '右下角'],
            '形状' => ['圆角', '直角', '圆形'],
            '主画面' || '辅画面' => ['画面1', '画面2', '画面3', '画面4'],
            '辅画面数量' => ['1', '2', '3', '4'],
            '描边宽度' => ['1.00 px', '1.50 px', '2.00 px'],
            _ => null,
          };
      final int choice =
          values['list:' + name] ??
          (list == null ? 0 : math.max(0, list.indexOf(value)));
      Future<void> press() async {
        if (toggle || check) {
          update(() => values['picked:' + name] = !enabled);
          return;
        }
        if (order && !commit) {
          if (held == null) {
            update(() => values['held'] = name);
            say('选择目标位置，再按确定放下');
            return;
          }
          items.remove(held);
          items.insert(i, held);
          update(() {
            values['sequence'] = items;
            values.remove('held');
          });
          say('已调整顺序');
          return;
        }
        if (name == '清空选择') {
          update(() => values.removeWhere((k, _) => k.startsWith('picked:')));
          return;
        }
        if (name == '清空备注') {
          update(() {
            values['input:备注内容'] = '';
            values['cleared'] = (values['cleared'] ?? 0) + 1;
          });
          return;
        }
        if (commit || (form && name == '筛选')) {
          for (final field in fields.entries) {
            final bad = invalidField(field.key, init(field.key, field.value));
            if (bad != null) {
              say(bad);
              return;
            }
          }
          if (held != null) {
            say('请先放下选中的房间');
            return;
          }
          save();
          return;
        }
        if (value.contains('需登录') ||
            value.contains('需大会员') ||
            name.contains('需音源支持')) {
          say('需要相应账号或音源支持');
          return;
        }
        if (list != null && value.isNotEmpty) {
          await tvPick(ctx, 'list:' + name, name, list, initial: choice);
          if (mounted &&
              tvScene == 'multi-overlay' &&
              (name == '主画面' || name == '辅画面')) {
            final selected = values['list:' + name] as int? ?? choice;
            final other = name == '主画面' ? '辅画面' : '主画面';
            final current = values['list:' + other] ?? (other == '主画面' ? 0 : 1);
            if (current == selected) setU('list:' + other, choice);
          }
          return;
        }
        final link = tvLink(name);
        if (link != null) {
          fire(link);
          return;
        }
        if (name == '恢复全局默认' || name == '恢复默认') {
          update(
            () => values.removeWhere(
              (k, _) =>
                  k.startsWith('picked:') ||
                  k.startsWith('list:') ||
                  k == 'choice',
            ),
          );
          say('已恢复默认');
          return;
        }
        if (folders) {
          update(() => values['folder:' + name] = !selected);
          say(selected ? '已从' + name + '移出' : '已加入' + name);
          return;
        }
        if (select) {
          if (tvScene == 'music-mode') widget.visit?._preferences.tvRepeat = i;
          update(() => values['choice'] = i);
          say('已选择 ' + name);
          return;
        }
        if (name == '暂停' || name == '暂停任务' || name == '暂停预设') {
          update(() => values['paused'] = !(values['paused'] ?? false));
          return;
        }
        if (risk) {
          if (await tvConfirm(ctx, name, '仅影响当前工作台示例。', name))
            say('已确认 · ' + name);
          return;
        }
        if (tvScene == 'room-list') {
          _openTvRoom(i);
          return;
        }
        if (tvScene == 'music-queue') {
          _playTvTrack(i);
          fire('ui.tv.music-player');
          return;
        }
        if (tvScene == 'video-parts') {
          widget.visit?._preferences.tvSegment = i;
          fire('ui.tv.video-player');
          return;
        }
        say(name + ' · 本地预览，实际执行待客户端接入');
      }

      return Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: tvKey(
          'option:' + name,
          name.startsWith('暂停') && values['paused'] == true
              ? '继续' + name.substring(2)
              : name,
          tvScene == 'mode'
              ? [
                  Icons.live_tv_rounded,
                  Icons.movie_outlined,
                  Icons.music_note_rounded,
                ][i]
              : check || folders
              ? ((folders ? selected : enabled)
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded)
              : select
              ? (selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded)
              : order && !commit
              ? Icons.drag_handle_rounded
              : commit
              ? incomplete
                    ? Icons.edit_outlined
                    : Icons.done_rounded
              : null,
          press,
          first:
              i ==
              (tvScene == 'music-queue'
                  ? _preferences.tvTrack
                  : 0),
          wide: true,
          prefix: tvScene == 'icon-picker' && !commit
              ? Icon(
                  const [
                    AstraIcons.heart,
                    Icons.favorite_rounded,
                    Icons.star_rounded,
                    AstraIcons.hotActive,
                    Icons.category_rounded,
                  ][i],
                  color: selected ? t.accent : t.inkMuted,
                )
              : null,
          toggle: toggle ? enabled : null,
          value: tvScene == 'mode' && selected
              ? '当前'
              : tvScene == 'music-queue'
              ? (i == _preferences.tvTrack
                    ? (_preferences.watch['tvPaused'] == true ? '已暂停' : '播放中')
                    : _trackTimes[i])
              : folders
              ? (selected ? '已收藏' : '加入')
              : toggle || value.isEmpty
              ? null
              : list == null ||
                    name == '画面比例' &&
                        value == '自动' &&
                        !values.containsKey('list:' + name)
              ? value
              : list[choice],
          active:
              selected ||
              (commit && !incomplete) ||
              (tvScene == 'music-queue' &&
                  i == _preferences.tvTrack),
          destructive: risk,
          fixed:
              toggle ||
              order ||
              check ||
              commit ||
              risk ||
              select ||
              name == '关闭' ||
              name == '返回',
        ),
      );
    }

    final list = [for (int i = 0; i < qty; i++) line(i, items[i])];
    return ListView(primary: false, children: list);
  }
}
