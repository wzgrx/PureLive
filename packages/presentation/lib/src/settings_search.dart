part of '../astra_presentation.dart';

typedef _SettingItem=({String id,String label,String tags});
typedef _SettingHit=({int score,_SettingsArea area,Widget row});

String _searchKey(String value)=>value.toLowerCase().replaceAll(RegExp(r'[\s_·/—-]+'),'');

// Search the titles used by previous releases as well as the labels now
// shown on screen. Map to rows that actually exist on this host. Opening
// a match preserves its normal interaction (no synthetic toggle callbacks).
const _previousLabels=<String,String>{
  '语言':'language',
  '主题色':'theme_color',
  '主题强调色':'theme_color',
  '深色模式使用纯黑背景':'pure_black',
  '系统强调色':'dynamic_color',
  '显示启动画面':'splash',
  '加载样式':'loading_style search.loading_color',
  '背景设置':'custom_background',
  '房间卡片':'room_card search.card_presets search.card_show_avatar search.card_show_anchor '
      'search.card_show_duration search.card_text_scroll search.card_show_platform '
      'search.card_show_audience search.card_show_replay search.card_size search.card_layout search.card_radius',
  '应用字体':'app_font search.font_import_local',
  '弹幕字体':'search.video_danmaku_font',
  '文字缩放':'text_scale',
  '底栏磨砂效果':'liquid_glass',
  '磨砂强度':'liquid_glass_frost',
  '卡片横向间距':'cross_spacing',
  '卡片纵向间距':'main_spacing',
  '分页设置':'page_settings page_size_selector page_goto page_size_options page_default_size',
  '关注分页与刷新':'favorite_paging_mode favorite_page_size auto_refresh refresh_interval refresh_on_resume '
      'refresh_concurrency refresh_on_start refresh_on_reselect refresh_on_page_change refresh_on_category_change',
  'enableMultiView':'multiview',
  'mirror':'video_mirror',
  'livePlayDesktopSplitPickers':'live_play_desktop_split_pickers',
  'showCellularWarning':'show_cellular_warning',
  'keepOn':'screen_keep_on',
  'B 站优先原画源':'bilibili_raw',
  '首选画质':'prefer_resolution',
  '移动网络首选画质':'prefer_resolution_cellular',
  '优先视频编码':'preferred_codec',
  'livePlayPickersInVideo':'live_play_pickers_in_video',
  'detailedLines':'playback_line_details',
  'livePlayRewind':'live_play_rewind',
  '单场磁盘缓存预算':'live_play_rewind_storage',
  '播放信息显示':'playback_hud search.hud_mode search.hud_clock search.hud_speed search.hud_separate '
      'search.hud_position search.hud_font search.hud_size search.hud_color',
  '竖屏直播和全屏方向':'portrait portrait_detect portrait_height portrait_layout portrait_fullscreen '
      'portrait_display portrait_swipe portrait_pip portrait_chat_layout portrait_danmaku portrait_remember '
      'portrait_diagnostics portrait_reset',
  'allowAudioMixing':'audio_mixing',
  'enableAsmrSleepMode':'asmr_sleep',
  '自动助眠播放时长':'asmr_minutes',
  'enableBackgroundPlay':'background_play',
  'backgroundAudioOnly':'background_audio_only',
  'backgroundPauseDanmaku':'background_pause_danmaku',
  'floatPlay':'float_play',
  'autoPip':'auto_pip',
  'pipPause':'pause_on_pip_close',
  '小窗大小与位置':'float_window_size',
  '小窗弹幕样式和密度':'pip_danmaku pip_opacity pip_speed pip_size pip_weight pip_auto_scale '
      'pip_no_emoji pip_original_color pip_color pip_area pip_max_visible pip_interval pip_auto_fps pip_fps pip_reset',
  '优先硬件解码':'hardware_decoding',
  '退出直播间时彻底释放播放器':'hard_stop',
  '兼容模式':'compat_mode',
  'RTX 视频超分辨率':'rtx_vsr',
  '独立 mpv 窗口':'standalone_mpv_window',
  '自定义输出与硬件加速':'custom_output',
  '显示弹幕':'danmaku_show',
  '在画面上显示飞行弹幕':'danmaku_on_video',
  '在聊天列表显示昵称':'danmaku_show_names',
  '在聊天列表显示礼物':'danmaku_show_gifts',
  '用人民币估算礼物价值':'danmaku_gift_yuan',
  '飞行弹幕显示礼物':'danmaku_fly_gifts',
  '显示区域':'danmaku_area',
  '弹幕字号':'danmaku_font_size',
  '弹幕速度':'danmaku_speed',
  '弹幕透明度':'danmaku_opacity',
  '弹幕描边':'danmaku_stroke',
  'YouTube 显示全部聊天':'youtube_all_chat',
  '本地互动':'search.local_interaction_entry search.local_enable search.local_profile search.local_growth '
      'search.local_overlay search.local_badge search.local_level search.local_replay search.local_gift_fx '
      'search.local_style search.local_phrases search.local_packs',
  '开播提醒':'live_alert live_alert_tags live_alert_background',
  '平台账号':'search.accounts',
  '本地观看记录':'local_watch_journal',
  '平台显示与排序':'platform_list',
  '首选直播平台':'prefer_platform',
  '观看数据与排行口径':'audience audience_heat audience_online audience_platforms audience_heat_only audience_info',
  'showUnplayableInDiscover':'show_unplayable',
  '自动换台与轮播':'auto_switch_live_follows auto_switch_probe_all auto_switch_candidate_limit auto_switch_fallback',
  'IPTV 播放列表':'search.iptv_sources_link search.iptv_epg_guide',
  '同步全部网络来源':'search.iptv_sync_sources',
  'WebDAV 云端备份':'search.connect_webdav search.connect_webdav_auto',
  '本机备份管理':'search.local_backup_entry search.backup_dir_search',
  '局域网设备同步':'search.connect_lan_sync search.connect_tv_sync',
  '观看历史上限':'history_limit',
  '网络与代理':'app_proxy player_proxy',
  'detectClipboardRooms':'clipboard_rooms',
  '下载目录':'download_directory',
  '恢复默认下载目录':'download_reset',
  '检查与安装更新':'search.auto_update search.online_update_entry',
};

final _settingsById={for(final address in lookupDirectory) address.id:address};
final _legacyIds=<String,List<String>>{
  for (final entry in _previousLabels.entries)
    entry.key:[for (final id in entry.value.split(' ')) id.contains('.')?id:'setting.'+id],
};

String _alsoKnownAs(BuildContext context,String key) {
  final ids=_legacyIds[key];
  if (ids==null) return '';
  final words=<String>[];
  for (final id in ids) {
    final x=_settingsById[id];
    if (x==null) continue;
    words.addAll([x.title,x.displayTitle(context),x.group,ClientWords.of(context,x.group),...x.terms]);
  }
  return words.join(' ');
}

/// Search targets use stable control keys, including aliases from prior
/// versions. Resolving a result never changes the setting.
const _recordTargets=<String,String>{
  'search.rec_default_quality':'default_quality',
  'search.rec_pinyin_folder':'recorder_folder_naming_strategy',
  'search.rec_danmaku':'recorder_record_danmaku',
  'search.rec_directory':'recordSavePath',
  'search.rec_size_limit':'enableCacheLimit',
  'search.rec_size_cap':'maxCacheMB',
  'search.rec_used_space':'used',
  'search.rec_clear_all':'clear',
  'search.rec_prefer_best_stream':'recorder_prefer_best_stream',
  'search.rec_rw_timeout':'recorder_rw_timeout',
  'search.rec_queue_size':'recorder_thread_queue_size',
  'search.rec_segment_duration':'segmentTime',
  'search.rec_max_tasks':'maxTaskCount',
  'search.rec_auto_reconnect':'autoReconnect',
  'search.rec_max_retries':'max_retry_count',
  'search.rec_retry_delay':'retry_delay',
  'search.rec_enable_polling':'enable_polling',
  'search.rec_check_interval':'live_check_interval',
  'search.rec_enable_backoff':'enable_backoff',
  'search.rec_max_check_interval':'max_check_interval',
  'search.rec_auto_start_boot':'auto_start_on_boot',
  'setting.record_danmaku_gifts':'recordDanmakuGifts',
};
const _recordAliases=<String,String>{
  'default_quality':'默认录制画质',
  'recorder_folder_naming_strategy':'使用拼音命名主播文件夹',
  'segmentTime':'分段录制 临时分段时长',
  'maxTaskCount':'最大同时录制任务数',
  'recordSavePath':'保存位置 录制目录',
  'enableCacheLimit':'超过上限时自动清理旧录制',
  'maxCacheMB':'录制总容量上限',
  'used':'已发现的录制文件',
  'clear':'清理已完成的录制',
  'recorder_record_danmaku':'同时保存弹幕',
  'recorder_prefer_best_stream':'录制时优先选流',
  'live_check_interval':'开播检查间隔',
  'max_check_interval':'最长等待时间',
  'retry_delay':'重试等待时间 重试间隔',
  'enable_backoff':'连续失败后逐步延长等待',
  'auto_start_on_boot':'启动应用时继续等待和中断的任务',
};
const _recordExtras=<_SettingItem>[
  (id:'remuxMP4',label:'完成后尝试转封装为 MP4',tags:'保存MP4 封装格式 转换 remux'),
  (id:'clipLimitMB',label:'单个文件上限',tags:'录制大小限制 单文件大小 限制分段'),
];

const _translationSearchItems = <_SettingItem>[
  (
    id: 'translation.main',
    label: '实时字幕与翻译',
    tags: '翻译 字幕 translate caption subtitle CC 双语 实时翻译 静音门控',
  ),
  (
    id: 'translation.offline_models',
    label: '离线模型管理',
    tags: '离线模型 PureLive AI ONNX Silero VAD Zipformer MarianMT 本机离线 护栏',
  ),
  (
    id: 'translation.companion',
    label: '局域网翻译主机 (Companion)',
    tags: 'Companion 局域网 翻译主机 配对 二维码 TLS 扫码',
  ),
  (
    id: 'translation.glossary',
    label: '术语表管理',
    tags: '术语表 glossary 词典 分房间 主播 全局 专有名词',
  ),
  (
    id: 'translation.cloud_budget',
    label: '云端服务商、测速与预算熔断',
    tags: 'API Key DeepL OpenAI DeepSeek Qwen Gemini 测速 预算 熔断 WebDAV 隔离',
  ),
];

const _pageTargets=<String,(_SettingsArea,String)>{
  'search.font_size_title_large':(_SettingsArea.appearance,'fontSizeTitleLarge'),
  'search.font_size_title_medium':(_SettingsArea.appearance,'fontSizeTitleMedium'),
  'search.font_size_body_large':(_SettingsArea.appearance,'fontSizeBodyLarge'),
  'search.font_size_body_medium':(_SettingsArea.appearance,'fontSizeBodyMedium'),
  'search.font_size_body_small':(_SettingsArea.appearance,'fontSizeBodySmall'),
  'search.player_kernel_entry':(_SettingsArea.playback,'hardware'),
  'setting.fullscreen_default':(_SettingsArea.playback,'enableFullScreenDefault'),
  'setting.background_guide':(_SettingsArea.playback,'enableBackgroundPlay'),
  'setting.global_mute':(_SettingsArea.playback,'profileVolume'),
  'setting.live_play_long_press_switch':(_SettingsArea.playback,'livePlayLongPressSwitchRoom'),
  'setting.live_play_right_edge_switch':(_SettingsArea.playback,'livePlayRightEdgeSwitchRoom'),
  'setting.reset_room_playback':(_SettingsArea.playback,'clearRoomChoices'),
};

const _wallLinks={
  'search.bg_pick_image':'local','search.bg_pick_color':'color','search.bg_fit':'fit',
  'search.bg_mask':'mask','search.bg_clear':'clear',
};

extension _DeepSettings on _ClientState {
  List<_SettingHit> _findSettings(BuildContext ctx,String query) {
    final hits=<_SettingHit>[];
    final full=_searchKey(query);
    if(full.isEmpty) return hits;
    final words=query.split(RegExp(r'\s+')).map(_searchKey).where((v)=>v.isNotEmpty).toSet();
    void add(_SettingsArea area,String path,IconData icon,_SettingItem item,VoidCallback open) {
      final label=ClientWords.of(ctx,item.label,role:item.id);
      final caption=ClientWords.path(ctx,path);
      final titles={_searchKey(item.label),_searchKey(label)};
      final aliases={...item.tags.split(' ').map(_searchKey),_searchKey(item.id)};
      final group=_searchKey(path+' '+area.title+' '+caption+' '+ClientWords.of(ctx,area.title));
      final corpus={...titles,...aliases,group,_searchKey(item.tags)};
      final score=titles.contains(full)?0:aliases.contains(full) && full.length>=3?1:
          titles.any((s)=>s.contains(full))?2:
          aliases.any((s)=>s.contains(full))?3:
          words.every((word)=>corpus.any((entry)=>entry.contains(word)))?4:-1;
      if(score<0) return;
      hits.add((score:score,area:area,row:ListTile(
        key:ValueKey('setting.'+item.id),leading:Icon(icon),title:Text(label),
        subtitle:Text(caption),trailing:const Icon(Icons.chevron_right),
        selected:score<=1,selectedTileColor:Theme.of(ctx).colorScheme.primaryContainer,
        selectedColor:Theme.of(ctx).colorScheme.onPrimaryContainer,
        onTap:() { FocusScope.of(ctx).unfocus(); open(); },
      )));
    }
    final isAiFlavor =
        _translationFor(s).flavor == TranslationBuildFlavor.pureLiveAi;
    for (final item in _translationSearchItems) {
      // P2-1: Standard build must not expose unavailable offline-model search entry.
      if (item.id == 'translation.offline_models' && !isAiFlavor) continue;
      add(
        _SettingsArea.chat,
        '弹幕设置 › 实时字幕与翻译',
        Icons.subtitles_outlined,
        item,
        () {
          if (item.id == 'translation.glossary') {
            unawaited(_openGlossaryPage(ctx, s));
          } else if (item.id == 'translation.companion') {
            unawaited(_openCompanionPairingPage(ctx, s));
          } else {
            unawaited(
              _openTranslationSettings(
                ctx,
                s,
                onChanged: () {
                  _updateView(() {});
                },
              ),
            );
          }
        },
      );
    }
    if(s.recorder.owner) {
      for(final extra in _recordExtras) {
        add(_SettingsArea.capture,'录制设置',AstraIcons.rec,extra,
            ()=>_openRecordOptions(ctx,s,target:extra.id));
      }
      for(final address in lookupDirectory) {
        final control=_recordTargets[address.id];
        if(control==null) continue;
        if(s.recorder.storage==null && const {'recordSavePath','recorder_folder_naming_strategy',
            'maxCacheMB','enableCacheLimit','used','clear'}.contains(control)) continue;
        add(_SettingsArea.capture,address.path,AstraIcons.rec,
            (id:address.id,label:address.title,tags:[...address.terms,control,address.group,?_recordAliases[control]].join(' ')),
            ()=>_openRecordOptions(ctx,s,target:control));
      }
    }
    for(final address in lookupDirectory) {
      void link(_SettingsArea area,VoidCallback run) {
        add(area,address.path,area.icon,(id:address.id,label:address.title,
            tags:[...address.terms,address.group].join(' ')),run);
      }
      final route=_pageTargets[address.id];
      if(route!=null) {
        if(route.$2=='livePlayRightEdgeSwitchRoom' && s.screen==null) continue;
        if(route.$2=='enableBackgroundPlay' && !const {'android','ios'}.contains(s.operatingSystem)) continue;
        link(route.$1,()=>Navigator.push(ctx,MaterialPageRoute<void>(
            builder:(_)=>_SettingsDetail(destination:route))));
        continue;
      }
      final wall=_wallLinks[address.id];
      if(wall!=null) {
        link(_SettingsArea.appearance,()=>_wallpaperSettings(ctx,target:wall));
        continue;
      }
      switch(address.id) {
        case 'setting.tags':
          if(store is TagLibrary) link(_SettingsArea.platforms,()=>_manageLabels(ctx,s,work));
        case 'setting.background_guide_checks':
          if(s.alerts case final BackgroundAccess access) link(_SettingsArea.playback,()=>
              Navigator.push(ctx,MaterialPageRoute<void>(builder:(_)=>_BackgroundCheck(access,store))));
        case 'search.douyu_renew':
          if(s.accountSites.containsKey('douyu')) link(_SettingsArea.accounts,()=>s.manageSite(ctx,'douyu'));
        case 'search.video_danmaku_font':
          link(_SettingsArea.chat,()=>Navigator.push(ctx,MaterialPageRoute<void>(
              builder:(_)=>_FontManager(s,true,(){if(mounted) _updateView((){});}))));
        case 'search.video_block_list':
          link(_SettingsArea.chat,()=>Navigator.push(ctx,MaterialPageRoute<void>(builder:(_)=>_Shield(s))));
        case 'search.pip_danmaku_entry':
          if(s.window.canFloat || _dock.available) link(_SettingsArea.playback,() async {
            await _openPipAppearance(ctx,store);
            if(mounted) { _refreshMini(); _updateView((){}); }
          });
        case 'search.playback_remote':
          link(_SettingsArea.remote,()=>s.showRemote(ctx));
        case 'search.connect_screen_mirror':
          if(s.showMirror case final open?) link(_SettingsArea.remote,()=>open(ctx));
        case 'search.about_entry':
          link(_SettingsArea.about,()=>Navigator.push(ctx,MaterialPageRoute<void>(
              builder:(_)=>const _SettingsDetail(destination:(_SettingsArea.about,'about')))));
      }
    }
    return hits;
  }

  Future<void> _wallpaperSettings(BuildContext ctx,{String? target}) async {
    final saved=await Navigator.of(ctx,rootNavigator:true).push<bool>(
        MaterialPageRoute(builder:(_)=>_BackgroundPage(s,target:target)));
    if(saved==true && mounted) _updateView(()=>background=s.wallpapers.current());
  }
}

/// Mount the selected control even when it is below the first viewport.
/// Scrolling is one-shot so editing a switch does not reset a user's scroll.
class _SettingTarget extends StatefulWidget {
  const _SettingTarget({required super.key,required this.child,this.hint});
  final Widget child;
  final String? hint;
  @override
  State<_SettingTarget> createState()=>_SettingTargetState();
}

class _SettingTargetState extends State<_SettingTarget> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if(mounted) Scrollable.ensureVisible(context,alignment:.28);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette=Theme.of(context).colorScheme;
    return Semantics(container:true,child:Material(
      color:palette.primaryContainer.withValues(alpha:.45),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14),
        side:BorderSide(color:palette.primary)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        widget.child,
        if(widget.hint case final text?) Padding(padding:const EdgeInsets.fromLTRB(16,0,16,12),
            child:Text(text,style:Theme.of(context).textTheme.bodySmall)),
      ])));
  }
}
