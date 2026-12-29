part of 'framework.dart';

/// Actual host rows, in reading order. Content (2) has its own editor and
/// deliberately has no drag receiver for navigation or toolbar actions.
const _zoneNames = ['页头栏目', '筛选工具', '房间卡片', '主导航'];

extension _RowZones on _Frame {
  bool get devicePanel => const {
    'route.RemoteSync',
    'route.PlaybackRemote',
    'route.ScreenMirror',
  }.contains(b.id);
  bool get journalPage =>
      b.id == 'route.History' || b.id == 'route.WatchJournal';
  bool get migrationPage =>
      const {'route.Mine', 'route.SignIn', 'route.UserManage'}.contains(b.id);
  bool get followImport => b.id == 'route.FollowBatch';
  bool get inlineSettings =>
      const {
        'route.SettingsAccount',
        'route.Toolbox',
        'route.SettingsDanmuShield',
        'route.DanmakuSettings',
        'route.SettingsHotAreas',
      }.contains(b.id) ||
      migrationPage ||
      followImport ||
      isCategoryDirectory ||
      b.id == 'ui.remote.dpad' ||
      b.id == 'ui.remote.receiver' ||
      devicePanel ||
      b.id == 'route.VersionHistory' ||
      b.id == 'route.VersionPage' ||
      b.id == 'route.Backup' ||
      b.id == 'route.About' ||
      b.id == 'route.Settings';
  bool get feedZones => isChannelPage;
  bool get roomNavigation => switch (b.id) {
    'route.Search' => searchRail,
    _ when b.kind == 'replay' =>
      b.id == 'route.ReplayArchives' &&
          widget.spec.id != 'ui.replay.creator' &&
          b.height >= 460,
    'route.Settings' => settingsRail,
    _ when journalPage => true,
    _ when inlineSettings => false,
    _ => !roomList || b.wide,
  };
  bool get hasLastLane => hasNavigation || isWall || b.id == 'ui.tv.music-mini';
  bool get hasNavigation =>
      bits.keys.any((k) => k.startsWith('nav:') || k.startsWith('tv:'));
  bool get nativeRoom => bits.keys.any((k) => k.startsWith('room:'));
  // A protected field can be a visible region without being a drag target.
  // Use the same labels as the host controls when both are present.
  List<String> functionalAreas() {
    if (b.id == 'translation.original') return ['原始设计稿', '缩放与平移'];
    if (isChannelPage ||
        searchHost ||
        inlineSettings ||
        journalPage ||
        b.kind == 'replay')
      return [for (int i = 0; i < (roomNavigation ? 4 : 3); i++) zoneTitle(i)];
    if (widget.spec.id == 'ui.account.web')
      return ['平台标识', '网页登录', '登录进度', '返回'];
    if (b.kind == 'kit') {
      return switch (b.id) {
        'kit.type' => ['标题与字重', '正文与注释', '语义色'],
        'kit.control' => ['按钮', '选择与切换', '输入与反馈'],
        'kit.nav' => ['导航样式', '目的地', '选中状态'],
        'kit.media' => ['媒体画面', '播放器控制', '当前状态'],
        'kit.chat' => ['消息分类', '弹幕示例', '互动区'],
        _ => ['状态提示', '说明文字', '恢复操作'],
      };
    }
    if (b.kind == 'export' && b.isBrowseExample)
      return [b.title, '导出范围', '选中内容', '确认'];
    if (b.kind == 'import' && b.isBrowseExample)
      return [b.title, '导入来源', '预览与冲突', '确认'];
    if (b.isBrowseExample && zoneTitle(0) == '任务标题') {
      return switch (b.id) {
        'ui.home.refresh' => ['刷新状态', '立即刷新', '已存视图与计划'],
        'ui.home.history-limit' => ['保留范围', '预设或自定', '确认数量'],
        'ui.home.manual-order' ||
        'ui.home.list-order' => ['排序范围', '房间与顺序', '移动与保存'],
        'ui.home.room-tags' ||
        'ui.home.tag-detail' => ['关注对象', '标签与成员', '编辑与应用'],
        'ui.home.cards' => ['样卡预览', '卡片尺寸', '恢复与应用'],
        'ui.home.appointment-time' => ['预约对象', '时段', '确认时间'],
        'ui.home.fallback' ||
        'ui.home.fallback-area' => ['默认直播间', '平台和分区', '后备选择'],
        'ui.home.history-filter' => ['观看范围', '时间与筛选', '应用条件'],
        'ui.home.presets' => ['已存方案', '范围与名称', '方案操作'],
        'ui.home.login-required' => ['账号状态', '登录说明', '取消与登录'],
        'ui.search.web-error' => ['搜索来源', '失败说明', '恢复与返回'],
        'ui.search.link' => ['链接来源', '识别结果', '打开与返回'],
        'ui.search.room-banner' => ['匹配房间', '主播信息', '进入直播间'],
        'ui.discover.custom-area' => ['平台与分区', '可用栏目', '保存顺序'],
        'detail.picarto' => ['主播身份', '直播状态', '简介与展开'],
        _ => [b.title, '任务内容', '返回'],
      };
    }
    if (b.id.startsWith('ui.tv.') && zoneTitle(0) == '任务标题') {
      final terms = (b.record['fields'] as List)
          .whereType<String>()
          .where((v) => v.length <= 14)
          .take(4);
      return [
        b.title,
        if (terms.isNotEmpty) terms.join('、') else '焦点列表',
        '遥控选择与返回',
      ];
    }
    if (b.id == 'route.Splash') return ['应用标识', '启动状态'];
    if (b.stage == 'lock' || b.scene == '0.locked') return ['锁定画面', '解锁'];
    if (b.scene == '0.edit') return ['完成与取消', '画面安全区', '可拖字幕', '位置复位'];
    if (b.scene == '2.permission') return ['服务范围', '用量说明', '允许与取消'];
    if (b.id == 'translation.companion')
      return ['主机发现', '连接历史', '手动配对', '握手状态'];
    if (b.id == 'translation.glossary') return ['术语范围', '检索', '词条与来源', '增删词条'];
    if (nativeRoom) {
      if (b.stage == 'full' ||
          b.stage == 'vertical' ||
          (b.width > b.height && !b.wide) ||
          b.tv)
        return [
          '房间标识',
          '画面上沿',
          '直播画面',
          '画面下沿',
          if (b.group == 'translation') '字幕安全区',
        ];
      return [...RoomPlan.zones.skip(1), if (b.group == 'translation') '字幕安全区'];
    }
    if (b.id == 'route.ArchivePlayer')
      return ['回放标题', '视频与字幕', '进度和倍速', '分集与退出'];
    if (isWall) return _wallRegions;
    if (b.kind == 'multi') return ['画面模式', '画面与声源', '选中画面操作', '选台列表'];
    if (b.id == 'route.QrScan' || b.kind == 'qr')
      return [b.title, '取景或二维码', '识别状态', '取消或手动输入'];
    if (b.kind == 'auth' ||
        b.kind == 'permission' ||
        b.kind == 'pin' ||
        b.kind == 'login' ||
        b.protected)
      return [b.title, '身份与范围', '验证或状态', '安全退出'];
    if (b.kind == 'wipe' ||
        b.kind == 'confirm' ||
        b.kind == 'prompt' ||
        b.kind == 'floatHelp' ||
        b.kind == 'quit')
      return [b.title, '影响范围', '取消与确认'];
    if (b.kind == 'stream' || b.kind == 'streams')
      return ['画面', '画质和线路标签', '单选列表', '线路说明与关闭'];
    if (b.kind == 'volume' ||
        b.kind == 'gain' ||
        b.kind == 'speed' ||
        b.kind == 'timer' ||
        b.kind == 'wallNumber')
      return [b.title, '数值与单位', '调节与预设', '返回或应用'];
    if (b.kind == 'chatPrefs') return ['外观、屏蔽、更多', '预览与规则', '选项和参数', '关闭'];
    if (b.kind == 'dates' ||
        b.kind == 'calendar' ||
        b.kind == 'clock' ||
        b.kind == 'time')
      return [b.title, '日期或时间选择', '当前值与约束', '返回或应用'];
    if (b.kind == 'edit' || b.kind == 'form' || b.kind == 'retry')
      return [b.title, '输入和校验', '取消与保存'];
    if (!itemEnabled && b.watchSample) {
      return switch (b.kind) {
        'vertical' ||
        'buffer' ||
        'status' ||
        'full' ||
        'failure' ||
        'offline' ||
        'entry' ||
        'voice' ||
        'audio' ||
        'hud' ||
        'locked' ||
        'swipe' ||
        'zoom' ||
        'diagnosis' ||
        'fly' ||
        'rocket' ||
        'gift' ||
        'window' => ['直播画面', b.title, '状态与返回'],
        'border' ||
        'markStyle' ||
        'localStyle' => [b.title, '样式预览', '颜色与选择', '关闭'],
        'quality' ||
        'line' ||
        'mode' ||
        'multiChoice' ||
        'collection' ||
        'external' ||
        'datePick' ||
        'sort' ||
        'direct' => [b.title, '可用选项', '当前选择', '关闭'],
        'seek' || 'archive' => ['回放画面', '进度时间轴', '分集', '返回'],
        'wallStyle' ||
        'scope' ||
        'presets' ||
        'detach' => ['主画面', '辅画面', b.title, '恢复或返回'],
        'mini' => ['小窗画面', '弹幕内容', '显示与恢复'],
        'coins' || 'quantity' => ['本地余额', '数量和消耗', '本机确认'],
        'filter' || 'prefer' => [b.title, '筛选条件', '应用与取消'],
        _ => [b.title, '内容和状态', '本页操作', '返回'],
      };
    }
    if (b.id.startsWith('setting.')) return ['设置分类', b.title, '可选值与说明', '返回'];
    if (b.id.startsWith('category.')) return [b.title, '设置分组', '本类选项', '导航'];
    if (b.id.startsWith('search.')) return ['搜索输入', b.title, '匹配条目', '定位设置'];
    if (b.stage == 'clean') return ['播放画面', '点按恢复操作'];
    if (b.stage == 'error' || b.stage == 'loading')
      return [b.title, '状态反馈', b.stage == 'error' ? '重试与返回' : '返回'];
    return [for (int i = 0; i < 4; i++) zoneTitle(i)];
  }

  String zoneTitle(int z) {
    if (widget.spec.id == 'ui.settings.search')
      return ['搜索页头', '搜索与筛选', '设置结果', '主导航'][z];
    if (migrationPage) return ['资料页头', '数据迁移', '说明与平台账号'][z];
    if (followImport) return ['批量关注', '输入与识别', '关注预览'][z];
    if (isCategoryDirectory) return categoryZones[z];
    if (roomList) return ['分区与平台', '关注与筛选', '房间卡片', '主导航'][z];
    if (channelAreas && feedZones) return ['页头栏目', '筛选工具', '分区卡片', '主导航'][z];
    if (feedZones) return _zoneNames[z];
    if (b.group == 'translation' && !nativeRoom) return b.captionZones[z];
    if (b.utility) return b.utilityZones[z];
    if (b.watchSample && !nativeRoom) return b.watchZones[z];
    if (b.isBrowseExample) {
      if (b.kind == 'menu') return ['菜单标题', '常用入口', '菜单动作', '返回'][z];
      if (b.kind == 'import' || b.kind == 'export')
        return ['导入范围', '批量操作', '房间与异常', '确认'][z];
      if (b.kind == 'choice' || b.kind == 'check' || b.kind == 'platforms')
        return ['筛选范围', '快捷操作', '可选项', '完成'][z];
      return ['任务标题', '操作栏', '内容与输入', '返回'][z];
    }
    if (nativeRoom) return RoomPlan.zones[z + 1];
    if (b.id.startsWith('detail.tv')) {
      if (b.id == 'detail.tvDual') return ['画面标识', '音频与布局', '双画面', '退出'][z];
      if ([
        'detail.tvLoad',
        'detail.tvLong',
        'detail.tvEmpty',
        'detail.tvEdge',
      ].contains(b.id))
        return ['页面名称', '平台与状态', '结果区', '返回'][z];
      return ['当前任务', '操作', '状态与说明', '返回'][z];
    }
    if (b.id.startsWith('ui.tv.')) {
      if (tvScene == 'controls') return ['画面上栏', '播放与选台', '直播画面', '返回'][z];
      if ({'areas', 'history', 'favorites', 'popular'}.contains(tvScene))
        return ['状态或平台', '筛选与排序', '房间卡片', '电视导航'][z];
      if (tvScene == 'search') return ['输入与来源', '检索范围', '搜索结果', '电视导航'][z];
      if (tvScene.startsWith('multi') || tvRole == 'multi')
        return ['画面身份', '布局与音频', '画面与当前窗口', '返回'][z];
      if (tvScene == 'music-search' || tvScene == 'video-search')
        return ['输入与来源', '搜索范围', '热门与结果', '返回'][z];
      if (tvScene == 'music-mini') return ['我的歌单', '歌单管理', '歌单列表', '迷你播放器'][z];
      if (tvScene == 'music-now') return ['正在播放', '播放控制', '播放队列', '返回'][z];
      if (tvScene == 'video-mine') return ['我的视频', '个人栏目', '关注的创作者', '返回'][z];
      if (tvScene.startsWith('music'))
        return ['音乐来源', '播放与收藏', '作品与队列', '返回'][z];
      if (tvScene.startsWith('video'))
        return ['视频来源', '播放与筛选', '分集与作品', '返回'][z];
      if (tvScene.startsWith('wallpaper'))
        return ['背景来源', '显示与应用', '背景预览', '返回'][z];
      if (tvRole == 'batch' || tvRole == 'one')
        return ['来源与范围', '筛选与选择', '候选与选中项', '返回'][z];
      if (tvRole == 'chat' || tvRole == 'super')
        return ['讨论标题', '阅读控制', '会话内容', '返回'][z];
      if (tvRole == 'settings' || tvRole == 'list')
        return ['设置分类', '当前分组', '设置项', '电视导航'][z];
      return ['任务标题', '可用操作', '选项与内容', '返回'][z];
    }
    if (b.tv) {
      if (b.id == 'tv.route.LivePlay')
        return ['画面上栏', '播放与选台', '直播画面', '返回'][z];
      if (b.id == 'tv.route.Search' || b.id == 'ui.tv.search')
        return ['输入与来源', '检索范围', '搜索结果', '电视导航'][z];
      if (b.id == 'tv.route.Initial' || b.id == 'tv.route.AreaRooms')
        return ['状态或平台', '筛选与排序', '房间卡片', '电视导航'][z];
      return ['类别与说明', '分组工具', '内容与选项', '电视导航'][z];
    }
    if (searchHost)
      return [
        searchInline ? '搜索与平台' : '搜索输入',
        searchInline ? '筛选工具' : '搜索范围',
        '结果与历史',
        '主导航',
      ][z];
    if (b.kind == 'lookup') return ['设置搜索', '搜索操作', '匹配与详情', '导航'][z];
    if (b.id == 'route.Settings') return ['设置页头', '常用设置', '设置分组', '主导航'][z];
    const areas = <String, List<String>>{
      'route.VideoCatalog': ['公开视频', '平台和排序', '视频列表', '导航'],
      'route.ReplayArchives': ['回放栏目', '平台与日期', '回放目录', '主导航'],
      'route.DouyuVod': ['斗鱼视频', '日期与排序', '视频与回放', '导航'],
      'route.HuyaArchives': ['虎牙回放', '日期与排序', '主播回放', '导航'],
      'route.Toolbox': ['工具箱页头', '常用工具', '链接与识别结果', '返回'],
      'route.SettingsDanmuShield': ['过滤列表', '规则工具', '屏蔽内容', '导航'],
      'route.DanmakuSettings': ['弹幕预览', '样式工具', '显示与过滤', '导航'],
      'route.SettingsHotAreas': ['平台顺序', '显示工具', '平台列表', '导航'],
      'route.SettingsAccount': ['账号概览', '平台范围', '平台列表', '返回'],
      'route.QrScan': ['扫码', '取景示例', '链接与结果', '返回'],
      'route.WebSearch': ['网页搜索', '常用查询', '匹配房间', '导航'],
      'route.VersionPage': ['更新页头', '版本与偏好', '检查与获取', '返回'],
      'route.SettingsTags': ['关注分组', '分组工具', '成员与顺序', '返回'],
      'route.RecordPage': ['录制页头', '管理与筛选', '录制清单', '主导航'],
      'route.Recorder': ['录制页头', '管理与筛选', '录制清单', '主导航'],
      'route.Logs': ['日志管理', '搜索与级别', '事件记录', '返回'],
      'route.Iptv': ['直播源', '导入与同步', '播放列表与节目单', '返回'],
      'route.Backup': ['备份与恢复', '保存与传输', '备份内容与记录', '返回'],
      'route.WebDavPage': ['云端存储', '同步方向', '备份内容', '导航'],
      'route.RemoteSync': ['同步页头', '设备连接', '内容与方向', '返回'],
      'route.PlaybackRemote': ['遥控页头', '设备连接', '播放与推送', '返回'],
      'route.ScreenMirror': ['镜像页头', '设备连接', '画面与显示', '返回'],
      'route.History': ['观看历史', '历史筛选', '观看记录', '主导航'],
      'route.WatchJournal': ['日志页头', '日志筛选', '统计与事件', '主导航'],
      'route.About': ['关于页头', '版本与更新', '项目信息', '返回'],
      'route.VersionHistory': ['历史页头', '版本列表', '内容与文件', '返回'],
    };
    if (areas.containsKey(b.id)) return areas[b.id]![z];
    if (b.record.containsKey('members'))
      return [b.title, '常用设置', '功能分组', '分类导航'][z];
    if (b.id.startsWith('setting.') || b.id.startsWith('category.'))
      return ['设置标题', '常用设置', '选项与说明', '导航'][z];
    if (isWall) return _wallRegions[z];
    return ['页头', '常用工具', '页面内容', '主导航'][z];
  }

  int nativeZone(String k) {
    if (b.id == 'ui.tv.music-mini' && k.startsWith('mini-')) return 3;
    if (b.id == 'route.Toolbox' && k.startsWith('setting:')) return 1;
    if (b.id == 'route.SettingsAccount' && k.startsWith('account:site:'))
      return 2;
    if (migrationPage && k.startsWith('setting:')) {
      return k == 'setting:route.SettingsAccount' ? 2 : 1;
    }
    if (journalPage) {
      if (k == 'button:direction') return 2;
      if (k == 'button:tools') return 0;
      if (k.startsWith('history:content') || k.startsWith('journal:content'))
        return 2;
      if (k.startsWith('history:') || k.startsWith('journal:')) return 1;
    }
    if (k.startsWith('release:')) return k.startsWith('release:detail') ? 2 : 1;
    if (devicePanel) {
      if (k == 'button:tools') return 0;
      if (k.startsWith('setting:') ||
          k.startsWith('button:transport') ||
          (k.startsWith('command:') &&
              !const {
                'command:find',
                'command:manual',
                'command:receiver',
              }.contains(k)))
        return 2;
    }
    if (b.id == 'route.About' && k.startsWith('about:')) {
      if (k.startsWith('about:project')) return 2;
      if (k.startsWith('about:update')) return 1;
      return 0;
    }
    if (inlineSettings && k == 'button:tools') return 0;
    if (searchHost &&
        searchInline &&
        k.startsWith('search:') &&
        !const {'search:直播间', 'search:主播', 'search:包含未开播'}.contains(k))
      return 0;
    if (isWall) {
      if (k.startsWith('choice:')) return 1;
      if (const {
        'button:rooms',
        'button:full',
        'button:transcript',
      }.contains(k))
        return 0;
      return 3;
    }
    if (b.id == 'tv.route.LivePlay' &&
        const {'tool:play', 'tool:refresh'}.contains(k))
      return 0;
    if (k.startsWith('nav:') || k.startsWith('tv:')) return 3;
    if (isRecordingShelf) {
      if (k.startsWith('tab:') ||
          k.startsWith('setting:') ||
          k.startsWith('choice:'))
        return 1;
      if (k.startsWith('tool:') || k == 'button:tools') return 0;
    }
    if (k == 'button:genres' ||
        k == 'button:catalogRefresh' ||
        b.kind == 'replay' && k == 'button:tools')
      return 0;
    if (k.startsWith('tab:') ||
        k.startsWith('menu:') ||
        k == 'button:menu' ||
        k == 'button:search' ||
        k.startsWith('browse:'))
      return 0;
    if (k.startsWith('button:transport')) return 2;
    if (k.startsWith('category:') ||
        k.startsWith('hit:') ||
        k.startsWith('setting:') ||
        k.startsWith('option:') ||
        k.startsWith('task:') ||
        k.startsWith('pick:') ||
        k.startsWith('chat:') ||
        k.startsWith('phrase:'))
      return 2;
    return 1;
  }

  int zoneOf(String k) {
    final z = placeOf(k).edge;
    if (z < 0 || z == 2 || z == 3 && !hasLastLane) return nativeZone(k);
    return z;
  }

  bool canPut(String k, int zone) =>
      itemEnabled &&
      bits.containsKey(k) &&
      !fixedHere(k) &&
      !nativeRoom &&
      (zone == 0 || zone == 1 || zone == 3 && hasLastLane) &&
      !k.startsWith('room:');
  int initialSide(String k) {
    if (b.id == 'route.Settings' && k == 'button:findSettings') return 0;
    if (inlineSettings && k == 'button:tools') return 2;
    if (isWall) return k.startsWith('choice:') ? 1 : 2;
    if (k == 'button:menu') return pref('head') == 1 ? 2 : 0;
    if (k == 'button:search') return pref('head') == 1 ? 0 : 2;
    if (k == 'button:filter' || k == 'button:areaFollow') return 0;
    if (k.startsWith('tab:')) return [1, 0, 2][pref('align')];
    return nativeZone(k) == 1 ? 2 : 1;
  }

  int alignOf(String k) =>
      placeOf(k).edge < 0 ? initialSide(k) : placeOf(k).align;
  int rankOf(String k) {
    final p = placeOf(k);
    if (p.edge >= 0 && p.order > 0) return p.order;
    if (k == 'button:menu' || k == 'button:filter' || k == 'button:areaFollow')
      return 120000;
    if (k.startsWith('tool:'))
      return 320000 + 20000 * layout.items.indexOf(k.split(':').last);
    if (k == 'button:batch') return 690000;
    if (k == 'button:tools' || k == 'button:search') return 840000;
    if (k.startsWith('tab:'))
      return 240000 + 60000 * ordered.indexOf(k.substring(4));
    if (k.startsWith('nav:'))
      return 240000 + 60000 * barItems.indexOf(k.substring(4));
    return 220000 + 5000 * bits.keys.toList().indexOf(k);
  }

  List<String> rowKeys(int z) {
    final row = bits.keys
        .where(
          (k) => zoneOf(k) == z && (!k.startsWith('menu:') || separated(k)),
        )
        .toList();
    row.sort((a, b) {
      final cmp = alignOf(a).compareTo(alignOf(b));
      if (cmp != 0) return cmp;
      final p = rankOf(a), q = rankOf(b);
      return p == q ? a.compareTo(b) : p.compareTo(q);
    });
    return row;
  }

  void dropInRow(
    String key,
    int zone,
    double fraction, {
    String? near,
    bool after = false,
  }) {
    if (!canPut(key, zone)) return;
    final current = zoneOf(key);
    if (key == near || near != null && fixedHere(near)) return;
    if (near != null &&
        current == zone &&
        key.split(':').first == near.split(':').first &&
        (key.startsWith('nav:') || key.startsWith('tab:')) &&
        !separated(key) &&
        !separated(near)) {
      reorderHere(
        key.startsWith('nav:') ? 'bar' : 'tabs',
        key.substring(4),
        near.substring(4),
      );
      return;
    }
    final side = zone == 3 && !isWall
        ? 1
        : near != null
        ? alignOf(near)
        : fraction < .33
        ? 0
        : fraction > .67
        ? 2
        : 1;
    final row = rowKeys(zone)
        .where((k) => k != key && alignOf(k) == side)
        .toList();
    final index = near == null ? -1 : row.indexOf(near);
    final pos = index < 0
        ? (fraction * row.length).round().clamp(0, row.length)
        : index + (after ? 1 : 0);
    final before = pos == 0 ? 0 : rankOf(row[pos - 1]);
    final next = pos >= row.length ? 1000000 : rankOf(row[pos]);
    // Only the grabbed source changes. Neighbours keep their inherited layout.
    mutateItem(
      () => writeItem(
        key,
        placeOf(key)
            .withChanges(edge: zone, align: side, order: (before + next) ~/ 2),
      ),
    );
  }

  Widget menuEntry(BuildContext ctx, String id, Widget child) =>
      GestureDetector(
        onLongPress: () => Navigator.pop(ctx, 'single:menu:' + id),
        child: child,
      );

  Widget grabBit(String id, Widget child) {
    if (!itemEnabled || !bits.containsKey(id) || fixedHere(id) || nativeRoom)
      return child;
    final spec = bits[id]!;
    return Builder(
      builder: (ctx) => DragTarget<_Grab64>(
        onWillAcceptWithDetails: (d) =>
            d.data.id == id ||
            canPut(d.data.id, zoneOf(id)) &&
                (!id.startsWith('menu:') || separated(id)),
        onAcceptWithDetails: (d) {
          // The innermost target owns a release on the source. Otherwise
          // the parent row consumes a stationary hold as a reorder.
          if (d.data.id == id) {
            openItems(id);
            return;
          }
          final obj = ctx.findRenderObject();
          if (obj is! RenderBox || !obj.hasSize) return;
          final point = obj.globalToLocal(d.offset);
          final f = zoneOf(id) == 3 && !isWall && sidePreferred
              ? point.dy / obj.size.height
              : point.dx / obj.size.width;
          dropInRow(
            d.data.id,
            zoneOf(id),
            f.clamp(0, 1),
            near: id,
            after: f > .5,
          );
        },
        builder: (context, moving, _) {
          final tokens = PureLiveTokens64.of(context);
          final dragHighlight = moving.any((other) => other?.id != id);
          return DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: ShapeDecoration(
              shape: SurfaceScale64.squircle(
                10,
                side: dragHighlight
                    ? BorderSide(
                        color: tokens.accent.withValues(alpha: 0.55),
                        width: 1.2,
                      )
                    : BorderSide.none,
              ),
              color: dragHighlight ? tokens.dropHighlight : null,
            ),
            child: LongPressDraggable<_Grab64>(
              data: (zone: 'item', id: id),
              maxSimultaneousDrags: 1,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              delay: const Duration(milliseconds: 300),
              onDragStarted: () => relocating.value = id,
              onDragEnd: (d) {
                if (!mounted) return;
                relocating.value = null;
                if (d.wasAccepted || !ctx.mounted) return;
                final box = ctx.findRenderObject();
                if (box is RenderBox &&
                    box.hasSize &&
                    (Offset.zero & box.size).contains(
                      box.globalToLocal(d.offset),
                    ))
                  openItems(id);
              },
              childWhenDragging: Opacity(opacity: .32, child: child),
              feedback: FractionalTranslation(
                translation: const Offset(-.5, -1.35),
                child: Material(
                  shape: SurfaceScale64.squircle(12),
                  color: tokens.accent,
                  elevation: 4,
                  shadowColor: const Color(0x3D091120),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 176),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Text(
                      spec.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: tokens.onAccent,
                      ),
                    ),
                  ),
                ),
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }

  Widget zoneHost(
    int z,
    Widget original, {
    bool vertical = false,
    bool embedded = false,
  }) {
    if (!itemEnabled || nativeRoom) return original;
    return Builder(
      builder: (ctx) {
        final moved = bits.keys.any(
          (k) => separated(k) && (zoneOf(k) == z || nativeZone(k) == z),
        );
        final extras = rowKeys(z).where(separated).toList();
        final replace =
            moved &&
            !vertical &&
            !embedded &&
            (isWall || z == 3 || feedZones && !(z == 1 && selecting));
        Widget body = original;
        if (replace) {
          body = zoneRow(z, rowKeys(z));
        } else if (vertical && z == 3 && moved) {
          body = Material(
            color: colors.surfaceContainerLow,
            child: SizedBox(
              width: b.width < 550 ? 67 : 78,
              child: ListView(
                primary: false,
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                children: [
                  IconButton(
                    tooltip: '编辑主导航',
                    icon: Image(image: img('brand.png'), width: 32, height: 32),
                    onPressed: () => customize(ctx, section: 2),
                  ),
                  for (final id in rowKeys(z)) rowButton(id, z, false),
                ],
              ),
            ),
          );
        } else if (!embedded && extras.isNotEmpty) {
          body = Flex(
            mainAxisSize: MainAxisSize.min,
            direction: Axis.vertical,
            children: [original, zoneRow(z, extras)],
          );
        }
        return DragTarget<_Grab64>(
          key: ValueKey('region-' + z.toString()),
          onWillAcceptWithDetails: (e) => canPut(e.data.id, z),
          onAcceptWithDetails: (e) {
            final box = ctx.findRenderObject();
            if (box is! RenderBox || !box.hasSize) return;
            final pos = box.globalToLocal(e.offset);
            final f = vertical
                ? pos.dy / box.size.height
                : pos.dx / box.size.width;
            dropInRow(e.data.id, z, f.clamp(0, 1));
          },
          builder: (c, hover, _) => ValueListenableBuilder<String?>(
            valueListenable: relocating,
            child: body,
            builder: (c, k, content) {
              final tokens = PureLiveTokens64.of(c);
              final active = k != null && canPut(k, z);
              return DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  color: hover.isNotEmpty
                      ? tokens.accent.withValues(alpha: 0.07)
                      : null,
                  border: !active
                      ? null
                      : vertical
                      ? Border(
                          right: BorderSide(color: tokens.accent, width: 1.8),
                        )
                      : Border(
                          bottom: BorderSide(
                            color: tokens.accent.withValues(
                              alpha: hover.isEmpty ? .26 : .92,
                            ),
                            width: hover.isEmpty ? 1.2 : 2.2,
                          ),
                        ),
                ),
                child: content,
              );
            },
          ),
        );
      },
    );
  }

  bool compactShortcut(String k, int z) =>
      (devicePanel && z == 0 && !b.wide) ||
      (isRecordingShelf && z == 3 && k.startsWith('setting:')) ||
      k.startsWith('button:') && k != 'button:filter' ||
      k.startsWith('tool:');

  Widget rowButton(String k, int z, bool roomy, {double followSpace = 0}) {
    final bit = bits[k]!, pos = placeOf(k);
    final iconOnly = compactShortcut(k, z);
    final nav = k.startsWith('nav:');
    final active =
        bit.active &&
        !(nav && z == 3 && hasSections && zoneOf('tab:' + currentId) == 3);
    final col = active ? colors.primary : colors.onSurfaceVariant;
    final tab = k.startsWith('tab:');
    final filter = k == 'button:filter';
    final title = filter
        ? (sourceIndex < 0 ? '全部平台' : _platformTitles[sourceIndex])
        : nav
        ? _barShort[k.substring(4)] ?? bit.label
        : bit.label;
    final i = tab ? sections.keys.toList().indexOf(k.substring(4)) : -1;
    final group = pos.group;
    final gap = pos.edge < 0 ? 0.0 : _spacing[pos.gap].toDouble();
    final paint = group == 0
        ? Colors.transparent
        : [
            colors.primary,
            colors.secondary,
            colors.tertiary,
            colors.primary,
          ][group - 1].withValues(alpha: .09);
    if (k == 'button:areaFollow' && z == 1) {
      return Builder(
        builder: (btnCtx) => Padding(
          padding: EdgeInsets.symmetric(horizontal: gap / 2),
          child: grabBit(
            k,
            DecoratedBox(
              decoration: BoxDecoration(
                color: paint,
                borderRadius: BorderRadius.circular(20),
              ),
              child: areaFollowButton(btnCtx, followSpace - gap),
            ),
          ),
        ),
      );
    }
    return Builder(
      builder: (btnCtx) {
        final tokens = PureLiveTokens64.of(btnCtx);
        final btnShape = SurfaceScale64.squircle(
          z == 3 ? 20 : 12,
          side: z == 3 && active
              ? BorderSide(
                  color: tokens.accent.withValues(
                    alpha: tokens.isDark ? 0.34 : 0.24,
                  ),
                  width: 0.8,
                )
              : BorderSide.none,
        );
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: gap / 2),
          child: grabBit(
            k,
            Semantics(
              button: true,
              selected: active,
              label: bit.label,
              child: Tooltip(
                message: bit.label,
                child: Material(
                  color: z == 3 && active ? tokens.accentSoft : paint,
                  shape: btnShape,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: bit.run,
                    customBorder: btnShape,
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: 44,
                        minWidth: 44,
                      ),
                      alignment: Alignment.center,
                      padding: EdgeInsets.symmetric(
                        horizontal: iconOnly
                            ? 4
                            : roomy
                            ? 10
                            : 6,
                      ),
                      child: z == 3 && tab
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (popular)
                                  mark(i, 18)
                                else
                                  Icon(
                                    switch (k) {
                                      'tab:active' => AstraIcons.rec,
                                      'tab:files' => Icons.folder_outlined,
                                      'tab:live' => Icons.sensors_rounded,
                                      'tab:rerun' => Icons.replay_rounded,
                                      'tab:offline' => Icons.bedtime_outlined,
                                      'tab:saved' => Icons.bookmarks_outlined,
                                      _ => Icons.view_day_outlined,
                                    },
                                    size: 19,
                                    color: col,
                                  ),
                                if (showNames)
                                  txt(title, bold: active, size: 11, color: col),
                              ],
                            )
                          : nav
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                destinationGlyph(
                                  k.substring(4),
                                  active: active,
                                  size: 19,
                                ),
                                if (z == 3 && showNames)
                                  txt(title, bold: active, size: 11, color: col),
                              ],
                            )
                          : iconOnly
                          ? Icon(bit.icon, size: 20, color: col)
                          : Container(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: active
                                        ? tokens.accent
                                        : Colors.transparent,
                                    width: 2.8,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (tab &&
                                      popular &&
                                      roomy &&
                                      pref('marks') == 0) ...[
                                    mark(i, 15),
                                    const SizedBox(width: 4),
                                  ],
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 121,
                                    ),
                                    child: txt(
                                      title,
                                      size: z == 0 ? 15 : 13,
                                      bold: active || filter,
                                      color: col,
                                    ),
                                  ),
                                  if (tab &&
                                      following &&
                                      roomy &&
                                      pref('counts') == 0) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      countFor(i).toString(),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: col,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (filter)
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                    ),
                                ],
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget zoneRow(int z, List<String> keys) => Builder(
    builder: (rowCtx) {
      final footer = z == 3 && !isWall;
      final tokens = PureLiveTokens64.of(rowCtx);
      final cfg = InteractionConfig64.of(rowCtx);
      final inner = LayoutBuilder(
        builder: (ctx, c) {
          final width = c.maxWidth - (footer ? 12 : 8);
          final roomy = width >= keys.length * 69 && widget.fontScale <= 1.16;
          final packs = [
            for (int n = 0; n < 3; n++)
              keys.where((k) => alignOf(k) == n).toList(),
          ];
          final followSpace = roomList && z == 1
              ? width -
                    keys.where((k) => k != 'button:areaFollow').fold<double>(
                      0,
                      (total, k) {
                        final pos = placeOf(k);
                        return total +
                            (compactShortcut(k, z) ? 44 : 69) +
                            (pos.edge < 0 ? 0 : _spacing[pos.gap]);
                      },
                    )
              : 0.0;
          Widget list(List<String> items) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final k in items)
                rowButton(k, z, roomy, followSpace: followSpace),
            ],
          );
          final equal =
              footer &&
              keys.length <= (width / 64).floor() &&
              widget.fontScale < 1.2 &&
              keys.every(
                (k) =>
                    alignOf(k) == 1 &&
                    placeOf(k).gap <= 2 &&
                    (k.startsWith('nav:') || k.startsWith('tab:')),
              );
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: footer ? 6 : 4,
              vertical: footer
                  ? 5
                  : roomList && z == 1
                  ? 1.5
                  : 1,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: roomList && z == 1 ? (b.desktop ? 40 : 48) : 44,
              ),
              child: equal
                  ? Row(
                      children: [
                        for (final k in keys)
                          Expanded(child: rowButton(k, z, false)),
                      ],
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      primary: false,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: width),
                        child: IntrinsicWidth(
                          child: Row(
                            children: [
                              list(packs[0]),
                              const Spacer(),
                              list(packs[1]),
                              const Spacer(),
                              list(packs[2]),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
          );
        },
      );
      if (footer) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
          child: LiquidGlassSurface64(
            borderRadius: 28,
            useSquircle: true,
            blurSigma: 12,
            frost: 0.55,
            enabled: cfg.materiality != MaterialityTier64.solidContrast,
            allowLiveBackdrop: cfg.materiality == MaterialityTier64.liquidGlass,
            tintColor: tokens.navCapsuleFill,
            borderColor: tokens.glassBorder,
            shadows: tokens.softShadows,
            child: inner,
          ),
        );
      }
      return Material(
        color: z == 1 ? tokens.canvas : tokens.surface,
        child: inner,
      );
    },
  );
}
