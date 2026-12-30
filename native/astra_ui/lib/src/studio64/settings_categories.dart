part of 'framework.dart';

/// Settings have their own identity even when the displayed labels coincide.
/// Resolve platform and dependency metadata before choosing a control.
extension _CategoryView64 on _Frame {
  // The recording and local-interaction hosts share the list renderer but
  // keep their own editing rules, titles and navigation.
  bool get isCategoryDirectory =>
      b.id.startsWith('category.') || b.id.startsWith('subpage.');
  bool get _splitDirectory =>
      b.width >= 746 && widget.fontScale * b.scale <= 1.4;
  List<String> get categoryZones => [
    '设置页头',
    if (_splitDirectory)
      values['hasLocalFilter'] == true ? '分类与筛选' : '分类目录'
    else if (values['hasLocalFilter'] == true)
      '本页筛选'
    else
      '快捷操作',
    b.title,
    '返回',
  ];

  IconData _categoryIcon(
    String id,
    String group,
    IconData fallback,
  ) => switch (id) {
    'setting.theme_mode' => Icons.brightness_6_outlined,
    'setting.pure_black' => Icons.dark_mode_outlined,
    'setting.theme_color' => Icons.palette_outlined,
    'setting.dynamic_color' => Icons.colorize_outlined,
    'setting.language' || 'setting.twitch_languages' => Icons.language_rounded,
    'setting.ui_mode' => Icons.devices_rounded,
    'setting.app_font' => Icons.font_download_outlined,
    'setting.text_scale' || 'setting.font_sizes' => Icons.format_size_rounded,
    'setting.room_card' ||
    'setting.refresh_covers' => Icons.photo_library_outlined,
    'setting.page_scroll_top' => Icons.vertical_align_top_rounded,
    'setting.liquid_glass' ||
    'setting.liquid_glass_frost' => Icons.water_drop_outlined,
    'setting.custom_background' => Icons.wallpaper_rounded,
    'setting.loading_style' => Icons.animation_rounded,
    'setting.cross_spacing' => Icons.swap_horiz_rounded,
    'setting.main_spacing' => Icons.swap_vert_rounded,
    'setting.multiview' => AstraIcons.grid,
    'setting.home_menus' => Icons.reorder_rounded,
    'setting.home_bottom_bar_wide' => Icons.tablet_mac_rounded,
    'setting.navigation_auto_hide' => Icons.visibility_off_outlined,
    'setting.navigation_desktop_labels' => Icons.view_sidebar_outlined,
    'setting.navigation_mobile_labels' ||
    'setting.home_bottom_bar_compact' => Icons.call_to_action_outlined,
    'setting.favorite_paging_mode' => AstraIcons.heart,
    'setting.favorite_page_size' => Icons.numbers_rounded,
    'setting.page_size_selector' => Icons.view_list_outlined,
    'setting.page_goto' => Icons.last_page_rounded,
    'setting.page_size_options' => Icons.format_list_numbered_rounded,
    'setting.page_default_size' => Icons.table_rows_outlined,
    'setting.platform_list' => Icons.layers_outlined,
    'setting.tags' => Icons.sell_outlined,
    'setting.audience' => Icons.groups_outlined,
    'setting.show_unplayable' => Icons.lock_outline_rounded,
    'setting.prefer_resolution' => AstraIcons.quality,
    'setting.prefer_resolution_cellular' ||
    'setting.show_cellular_warning' => Icons.cell_tower_rounded,
    'setting.preferred_codec' ||
    'setting.hardware_decoding' => Icons.memory_rounded,
    'setting.video_fit' => AstraIcons.fit,
    'setting.global_mute' => Icons.volume_off_outlined,
    'setting.volume_boost' => Icons.graphic_eq_rounded,
    'setting.fullscreen_default' => AstraIcons.full,
    'setting.screen_keep_on' => Icons.light_mode_outlined,
    'setting.playback_line_details' => AstraIcons.line,
    'setting.playback_hud' => Icons.info_outline_rounded,
    'setting.video_mirror' => Icons.flip_rounded,
    'setting.portrait_detect' => AstraIcons.frameScan,
    'setting.portrait_height' => Icons.height_rounded,
    'setting.portrait_layout' => Icons.dashboard_outlined,
    'setting.portrait_fullscreen' => AstraIcons.orientation,
    'setting.portrait_chat_layout' => AstraIcons.discussion,
    'setting.portrait_danmaku' => AstraIcons.dan,
    'setting.portrait_remember' => Icons.bookmark_border_rounded,
    'setting.portrait_diagnostics' => Icons.monitor_heart_outlined,
    'setting.portrait_swipe' => Icons.swipe_vertical_rounded,
    'setting.portrait_pip' || 'setting.pause_on_pip_close' => AstraIcons.pip,
    'setting.portrait_display' => AstraIcons.fit,
    'setting.refresh_rate' => Icons.monitor_heart_outlined,
    'setting.match_video_frame_rate' => Icons.movie_outlined,
    'setting.splash' => Icons.rocket_launch_outlined,
    'setting.startup' => Icons.power_settings_new_rounded,
    'setting.new_window' => Icons.open_in_new_rounded,
    'setting.remember_window_geometry' => Icons.history_rounded,
    'setting.close_window' => Icons.exit_to_app_rounded,
    'setting.asmr_sleep' || 'setting.asmr_minutes' => Icons.bedtime_outlined,
    'setting.app_proxy' => Icons.language_rounded,
    'setting.player_proxy' => Icons.hub_outlined,
    'setting.diagnostics_entry' => Icons.troubleshoot_rounded,
    'setting.clipboard_rooms' => Icons.content_paste_rounded,
    'setting.cache_size' => Icons.storage_rounded,
    'setting.local_watch_journal' => AstraIcons.recent,
    _ => switch (group) {
      '播放行为设置' => AstraIcons.play,
      '音频设置' => Icons.volume_up_outlined,
      '后台播放设置' || '离开应用时' => Icons.headphones_rounded,
      '开播提醒' || '开播检测' => Icons.notifications_outlined,
      '小窗' || '小窗弹幕' => AstraIcons.pip,
      '自动切房与偏好' => AstraIcons.switchRoom,
      '画质设置' || '高级画质与单房间记忆' => AstraIcons.quality,
      '内核' || '解码' || 'MPV 高级设置' => Icons.memory_rounded,
      '竖屏直播适配' || '识别与普通页布局' => AstraIcons.orientation,
      '直播回看与时移' => Icons.history_rounded,
      '直播间界面与手势' => Icons.touch_app_outlined,
      '关注列表' || '刷新触发时机与并发' || '自动重连' => AstraIcons.refresh,
      '开播检测设置' || '定时退出' => Icons.timer_outlined,
      '启动' || '窗口' => Icons.web_asset_rounded,
      '下载' || '录制文件' => Icons.folder_open_outlined,
      '本地备份' => Icons.save_outlined,
      '云端同步' => Icons.cloud_sync_outlined,
      '局域网互联与遥控' || '播放遥控' => Icons.settings_remote_outlined,
      '屏幕共享' => Icons.screen_share_outlined,
      _ => fallback,
    },
  };

  // Use the action's identity in both its list row and its draggable chip.
  // A section emblem belongs to the index; repeating it for every setting
  // made enable, style, schedule and storage operations indistinguishable.
  IconData _rowIcon(String id, String group, IconData fallback) => switch (id) {
    'setting.danmaku_show' => AstraIcons.dan,
    'setting.danmaku_on_video' => Icons.subtitles_outlined,
    'search.video_danmaku_font' => Icons.font_download_outlined,
    'search.video_block_list' => Icons.shield_outlined,
    'search.local_interaction_entry' => AstraIcons.localTools,
    'setting.danmaku_area' || 'setting.pip_area' => Icons.aspect_ratio_rounded,
    'setting.danmaku_opacity' || 'setting.pip_opacity' => Icons.opacity_rounded,
    'setting.danmaku_speed' || 'setting.pip_speed' => Icons.speed_rounded,
    'setting.danmaku_font_size' ||
    'setting.danmaku_list_font_size' ||
    'setting.pip_size' => Icons.format_size_rounded,
    'setting.danmaku_font_weight' ||
    'setting.pip_weight' => Icons.format_bold_rounded,
    'setting.danmaku_stroke' => Icons.border_outer_rounded,
    'setting.danmaku_stroke_width' => Icons.line_weight_rounded,
    'setting.danmaku_no_emoji' ||
    'setting.pip_no_emoji' => Icons.text_fields_rounded,
    'setting.collapse_repeated' => Icons.filter_none_rounded,
    'setting.repeat_window' || 'setting.pip_interval' => Icons.timer_outlined,
    'setting.danmaku_list_style' => AstraIcons.rows,
    'setting.danmaku_list_spacing' => Icons.format_line_spacing_rounded,
    'setting.danmaku_show_names' => Icons.person_outline_rounded,
    'setting.danmaku_show_gifts' ||
    'setting.danmaku_fly_gifts' ||
    'setting.record_danmaku_gifts' => Icons.card_giftcard_rounded,
    'setting.danmaku_valuable_gifts' => Icons.diamond_outlined,
    'setting.danmaku_gift_yuan' => Icons.currency_yuan_rounded,
    'setting.danmaku_fullscreen_super_chat' => Icons.mark_chat_unread_outlined,
    'setting.danmaku_membership_cards' => Icons.badge_outlined,
    'setting.danmaku_scroll_enabled' => Icons.view_carousel_outlined,
    'setting.danmaku_reverse' => Icons.swap_horiz_rounded,
    'setting.danmaku_top_enabled' => Icons.vertical_align_top_rounded,
    'setting.danmaku_bottom_enabled' => Icons.vertical_align_bottom_rounded,
    'setting.danmaku_list_enabled' => Icons.list_alt_rounded,
    'setting.danmaku_fixed_seconds' => Icons.schedule_rounded,
    'setting.danmaku_list_rows' => Icons.table_rows_outlined,
    'setting.danmaku_top' => Icons.padding_outlined,
    'setting.danmaku_bottom' => Icons.space_bar_rounded,
    'setting.danmaku_paused' => Icons.pause_circle_outline_rounded,
    'setting.danmaku_tap' => Icons.touch_app_outlined,
    'setting.danmaku_long_press' => Icons.pan_tool_alt_outlined,
    'setting.danmaku_hold_on_press' => Icons.front_hand_outlined,
    'setting.danmaku_auto_fps' || 'setting.pip_auto_fps' => Icons.sync_rounded,
    'setting.danmaku_fps' || 'setting.pip_fps' => Icons.monitor_heart_outlined,
    'setting.danmaku_max_visible' ||
    'setting.pip_max_visible' => Icons.numbers_rounded,
    'setting.youtube_all_chat' => AstraIcons.discussion,
    'setting.pip_danmaku' => AstraIcons.pip,
    'setting.pip_auto_scale' => Icons.fit_screen_outlined,
    'setting.pip_original_color' => Icons.palette_outlined,
    'setting.pip_color' => Icons.colorize_rounded,
    'search.rec_default_quality' => AstraIcons.quality,
    'search.rec_pinyin_folder' => Icons.sort_by_alpha_rounded,
    'search.rec_danmaku' => AstraIcons.dan,
    'search.rec_directory' ||
    'search.backup_dir_search' => Icons.folder_open_outlined,
    'search.rec_size_limit' => Icons.storage_rounded,
    'search.rec_size_cap' => Icons.data_usage_rounded,
    'search.rec_used_space' => Icons.pie_chart_outline_rounded,
    'search.rec_prefer_best_stream' => Icons.hd_outlined,
    'search.rec_rw_timeout' => Icons.timer_outlined,
    'search.rec_queue_size' => Icons.queue_outlined,
    'search.rec_segment_duration' => Icons.content_cut_rounded,
    'search.rec_max_tasks' => Icons.filter_none_rounded,
    'search.rec_auto_reconnect' => Icons.sync_rounded,
    'search.rec_max_retries' => Icons.replay_rounded,
    'search.rec_retry_delay' => Icons.hourglass_empty_rounded,
    'search.rec_enable_polling' => Icons.notifications_outlined,
    'search.rec_check_interval' => Icons.schedule_rounded,
    'search.rec_enable_backoff' => Icons.trending_up_rounded,
    'search.rec_max_check_interval' => Icons.timer_outlined,
    'search.rec_auto_start_boot' => Icons.power_settings_new_rounded,
    'search.douyu_renew' => AstraIcons.refresh,
    'search.iptv_sync_sources' => Icons.sync_rounded,
    'search.iptv_epg_guide' => Icons.calendar_month_outlined,
    'search.connect_webdav_auto' => Icons.update_rounded,
    'search.connect_lan_sync' => Icons.devices_rounded,
    'search.connect_tv_sync' => Icons.tv_rounded,
    'search.auto_update' => Icons.update_rounded,
    'search.online_update_entry' => Icons.system_update_alt_rounded,
    'search.version_history_entry' => Icons.history_rounded,
    'setting.audience_heat' => Icons.local_fire_department_outlined,
    'setting.audience_online' => Icons.groups_outlined,
    'setting.audience_platforms' => Icons.tune_rounded,
    'setting.audience_heat_only' => Icons.bar_chart_rounded,
    'setting.audience_info' => Icons.info_outline_rounded,
    'setting.background_guide_checks' => Icons.fact_check_outlined,
    'setting.background_audio_only' => AstraIcons.listen,
    'setting.background_pause_danmaku' => AstraIcons.dan,
    'setting.diagnostics_logs' => Icons.article_outlined,
    'setting.diagnostics_config_preview' => Icons.data_object_rounded,
    _ => _categoryIcon(id, group, fallback),
  };

  Widget categoryView(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final data = b.record['directory'] as Map;
    final keys = (b.record['members'] as List).cast<String>();
    final subpage = b.id.startsWith('subpage.');
    const closePip = 'setting.pause_on_pip_close';
    const guide = 'setting.background_guide';
    final parent = data[keys.first]['fields'].first as String;
    final area = _options64.indexOf(parent);
    final split = _splitDirectory;
    final dedicated = isCategoryDirectory;
    final landscape = b.height < 500;
    final apple = {'mac', 'ios', 'iosland', 'ipad'}.contains(b.profile);
    final groups = <String, List<String>>{};
    final filter = settingsSearch.text.trim().toLowerCase();
    Map config(String id) => id.startsWith('search.')
        ? _lookupConfig64(id, data[id])
        : data[id]['config'];
    String title(String id) => apple
        ? config(id)['appleTitle'] ?? data[id]['title']
        : data[id]['title'];
    String hint(String id) => adaptSettingHelp64(
      id,
      apple
          ? config(id)['appleHelp'] ?? config(id)['help'] ?? ''
          : config(id)['help'] ?? '',
      desktop: b.desktop,
    );
    dynamic selected(String id) => id == 'search.auto_update'
        ? autoUpdatePreview
        : readSetting64(id, config(id)['initial']);
    String bucket(String id) {
      final labels = data[id]['fields'] as List;
      if (id == 'setting.background_guide_checks' && b.profile == 'pad')
        return '这台平板';
      if (b.id == 'subpage.audience') {
        if (id == 'setting.audience_platforms') return '平台选择';
        if (id == 'setting.audience_heat_only' || id == 'setting.audience_info')
          return '数据说明';
      }
      if (subpage && labels.length > 3) return labels[2];
      if (id == closePip) return '小窗';
      if (b.id == 'category.general') {
        if (id == 'setting.local_watch_journal') return '观看历史';
        if (id == 'setting.diagnostics_entry') return '诊断与配置';
        if (id == 'setting.app_proxy' || id == 'setting.player_proxy')
          return '网络代理';
        if (const {
          'setting.close_window',
          'setting.new_window',
          'setting.menu_bar_icon',
        }.contains(id))
          return '窗口';
      }
      if (b.id == 'route.LocalInteraction') {
        return switch (id) {
          'search.local_enable' ||
          'search.local_profile' ||
          'search.local_growth' => '本地用户',
          'search.local_style' ||
          'search.local_phrases' ||
          'search.local_packs' => '样式与资源',
          _ => '互动规则',
        };
      }
      return switch (id) {
        'search.account_bilibili' ||
        'search.account_douyu' ||
        'search.account_huya' ||
        'search.account_douyin' ||
        'search.account_kuaishou' ||
        'search.account_yy' ||
        'search.account_xiaohongshu' => '国内平台',
        'search.account_soop' || 'search.account_twitch' => '海外平台',
        'setting.live_alert' => '开播提醒',
        'setting.kernel_reset' => '内核',
        'search.douyu_renew' => '播放地址',
        'setting.danmaku_show' || 'setting.danmaku_on_video' => '弹幕显示',
        'search.connect_screen_mirror' => '屏幕共享',
        'search.playback_remote' => '播放遥控',
        _ => labels.elementAtOrNull(1) ?? parent,
      };
    }

    // iOS exposes the PiP close preference, but has no Android background
    // permission guide to host it. Preserve the same preference and editor ID.
    final inlineClose =
        b.id == 'category.playback' &&
        !keys.contains(closePip) &&
        settingVisible64(closePip, data[closePip]) &&
        !settingVisible64(guide, data[guide]);
    final available = [
      for (final id in keys)
        if (settingVisible64(id, data[id])) ...[
          id,
          if (id == 'setting.system_pip' && inlineClose) closePip,
        ],
    ];
    // Keep shortcuts available even while a filter hides their source rows.
    final showFilter = dedicated
        ? available.length > 8 || split && available.length > 1
        : available.length > 8 || split;
    if (dedicated) values['hasLocalFilter'] = showFilter;
    for (final id in available) {
      if (b.id == 'route.LocalInteraction' &&
          id == 'search.local_profile' &&
          filter.isEmpty)
        continue;
      final group = settingSection64(bucket(id));
      if (filter.isNotEmpty &&
          ![
            title(id),
            hint(id),
            group,
            _lookupTags64[id] ?? '',
          ].join(' ').toLowerCase().contains(filter))
        continue;
      (groups[group] ??= []).add(id);
    }
    // Keep account providers adjacent, with playback-specific behaviour
    // after both lists irrespective of the source directory order.
    if (b.id == 'category.accounts') {
      final playback = groups.remove('播放地址');
      if (playback != null) groups['播放地址'] = playback;
    }
    // A fixed scroll offset cuts through different rows on phone and desktop.
    // Anchor the second viewport on the same setting as the earlier releases.
    final anchor = b.stage == 'scroll1'
        ? switch (b.id) {
            'category.general' => 'setting.auto_exit',
            'category.appearance' => 'setting.language',
            'category.playback' => 'setting.video_fit',
            'category.platforms' => 'setting.auto_refresh',
            'category.accounts' => 'search.account_soop',
            'category.backupSync' => 'search.backup_dir_search',
            'category.iptv' => 'search.iptv_epg_guide',
            'category.danmaku' => 'setting.danmaku_opacity',
            'category.recording' => 'search.rec_rw_timeout',
            'subpage.portrait' => 'setting.portrait_display',
            _ => null,
          }
        : null;

    // When the entire list fits, signal the original scroll target without
    // adding dead space, hiding the first row or implying an active switch.
    final focusTarget =
        filter.isEmpty &&
            const {
              'category.accounts',
              'category.backupSync',
              'category.iptv',
            }.contains(b.id)
        ? anchor
        : null;
    Widget tile(String id) {
      final cfg = config(id);
      final mode = cfg['kind'];
      final value = selected(id);
      final requirements = cfg['needs'] as Map? ?? const {};
      final missing = requirements.keys
          .where(
            (k) =>
                settingVisible64(k, data[k]) && selected(k) != requirements[k],
          )
          .toList();
      final ok = missing.isEmpty;
      final disabled = ok
          ? ''
          : (requirements[missing.first] == true ? '先开启' : '先关闭') +
                '「' +
                title(missing.first) +
                '」';
      final warning = mode == 'confirm' && id != 'search.iptv_sync_sources';
      final site = cfg['site'];
      final name = title(id);
      final helper = ok ? hint(id) : disabled;
      final toggle = mode == 'toggle', radio = mode == 'radio';
      final fallback = warning
          ? Icons.delete_outline_rounded
          : radio
          ? Icons.radio_button_checked_rounded
          : toggle
          ? Icons.toggle_on_outlined
          : _icons64[area];
      final icon = dedicated && !warning
          ? _rowIcon(id, bucket(id), _icons64[area])
          : fallback;
      final on = (toggle || radio) && value == true;
      void act() {
        if (!ok) {
          fire(missing.first);
          return;
        }
        if (toggle) {
          if (id == 'search.auto_update') {
            toggleUpdatePreview();
            return;
          }
          update(() => writeSetting64(id, !on));
        } else if (radio) {
          update(() {
            for (final k in keys) {
              if (config(k)['field'] == cfg['field']) {
                writeSetting64(k, k == id);
              }
            }
          });
        } else if (mode == 'link') {
          fire(cfg['to']);
        } else if (mode != 'status') {
          fire(id);
        }
      }

      if (dedicated && ok && id == 'setting.theme_mode') {
        final inline = buildInlineThemeModeRow64(
          context,
          tileKey: ValueKey('category-item-' + id),
          value: (value ?? '跟随系统').toString(),
          onChanged: (v) => update(() => writeSetting64(id, v)),
          compact: landscape,
        );
        return individual('option:' + id, name, icon, act, inline, words: true);
      }
      if (dedicated && ok && id == 'setting.text_scale') {
        final inline = buildInlineTextScaleRow64(
          context,
          tileKey: ValueKey('category-item-' + id),
          value: parseSettingNum64(value, 100),
          onChanged: (v) => update(() => writeSetting64(id, v)),
          compact: landscape,
        );
        return individual('option:' + id, name, icon, act, inline, words: true);
      }
      final explanation = helper.isNotEmpty && (site == null || !ok)
          ? helper
          : '';
      final unit = (cfg['unit'] ?? '').toString();
      final label = mode == 'slider'
          ? value.toString() + (unit == '%' || unit == 'sp' || unit == 'dp' || unit.isEmpty ? unit : ' ' + unit)
          : value is String
          ? value
          : '';
      // Value text moves below the title when a large type scale would make
      // the trailing column compete with the setting's name. Keep the switch.
      final large = dedicated && widget.fontScale * b.scale > 1.2;
      final inlineValue = large && label.isNotEmpty && !toggle && !radio;
      final hintLines = [
        if (inlineValue) label,
        if (explanation.isNotEmpty) explanation,
      ];
      final subtitle = hintLines.isEmpty
          ? null
          : dedicated
          ? Text(
              hintLines.join('\n'),
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: ok ? t64.inkMuted : t64.accent,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            )
          : txt(
              explanation,
              size: 12,
              color: ok ? t64.inkMuted : t64.accent,
              lines: 3,
            );
      final trailing = switch (mode) {
        'toggle' => Switch.adaptive(
          value: on,
          onChanged: ok ? (_) => act() : null,
        ),
        'radio' => Icon(
          on ? Icons.check_circle_rounded : Icons.circle_outlined,
          size: 20,
          color: on ? t64.accent : t64.inkSubtle,
        ),
        _ => Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (id == 'setting.theme_color' && label != '' && b.width >= 360)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: optionMark(id, cfg, label),
              ),
            if (!inlineValue && label != '')
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: b.width < 420 ? 86 : 140),
                child: _s64TabText(
                  label,
                  size: 12.5,
                  lines: 2,
                  color: t64.inkMuted,
                  align: TextAlign.end,
                ),
              ),
            if (mode != 'status')
              Padding(
                padding: const EdgeInsets.only(left: 2),
                child: Icon(
                  const {'choice', 'segments'}.contains(mode)
                      ? Icons.keyboard_arrow_down_rounded
                      : Icons.chevron_right_rounded,
                  size: 18,
                  color: t64.inkSubtle,
                ),
              ),
          ],
        ),
      };
      final row = ListTile(
        key: dedicated ? ValueKey('category-item-' + id) : null,
        tileColor: id == focusTarget ? t64.accentSoft : null,
        dense: landscape || dedicated,
        minTileHeight: dedicated ? (subtitle == null ? 52 : 64) : null,
        minVerticalPadding: dedicated ? 8 : null,
        horizontalTitleGap: dedicated ? 10 : null,
        onTap: mode == 'status' ? null : act,
        contentPadding: EdgeInsets.symmetric(
          horizontal: landscape ? 12 : 16,
          vertical: dedicated ? 0 : 3,
        ),
        leading: site != null
            ? siteMark(site)
            : warning
            ? Icon(icon, color: t64.danger, size: 20)
            : dedicated && (!large || split)
            ? Icon(icon, color: ok ? t64.accent : t64.inkSubtle, size: 20)
            : null,
        title: Text(
          name,
          maxLines: dedicated ? null : 3,
          overflow: dedicated ? TextOverflow.clip : TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            height: 1.4,
            fontWeight: site != null ? FontWeight.w600 : FontWeight.w500,
            color: warning
                ? t64.danger
                : ok
                ? t64.ink
                : t64.inkMuted,
          ),
        ),

        subtitle: subtitle,
        trailing: trailing,
      );
      if (!ok ||
          mode == 'status' ||
          mode == 'confirm' ||
          radio ||
          id == 'setting.overlay_permission')
        return row;
      return individual(
        'option:' + id,
        name,
        icon,
        act,
        row,
        active: on,
        words: true,
      );
    }

    final options = <String, Widget>{};
    final visible = <String, List<String>>{};
    if (dedicated) {
      for (final id in available) {
        if (separated('option:' + id)) options[id] = tile(id);
      }
      for (final e in groups.entries) {
        for (final id in e.value) {
          options.putIfAbsent(id, () => tile(id));
          final key = 'option:' + id;
          if (separated(key) && bits.containsKey(key)) continue;
          (visible[e.key] ??= []).add(id);
        }
      }
    }
    if (anchor != null &&
        options.containsKey(anchor) &&
        values['rowAligned'] != true) {
      values['rowAligned'] = true;
      final target = GlobalKey();
      options[anchor] = KeyedSubtree(key: target, child: options[anchor]!);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final targetContext = target.currentContext;
        if (!mounted || targetContext == null) return;
        Scrollable.ensureVisible(targetContext, alignment: .14);
      });
    }
    void query(String _) {
      if (subpageScroll.hasClients) subpageScroll.jumpTo(0);
      update(() {});
    }

    void clear() {
      settingsSearch.clear();
      query('');
    }

    Widget groupList() {
      final source = dedicated ? visible : groups;
      final foldAdvanced = dedicated && !subpage && filter.isEmpty;
      final basicMap = <String, List<String>>{};
      final advMap = <String, List<String>>{};
      for (final e in source.entries) {
        for (final id in e.value) {
          final dst = foldAdvanced && isAdvancedSetting64(b.id, id)
              ? advMap
              : basicMap;
          (dst[e.key] ??= []).add(id);
        }
      }
      final advCount = advMap.values.fold<int>(0, (s, l) => s + l.length);
      final advExpanded =
          values['adv:' + b.id] == true ||
          (anchor != null && isAdvancedSetting64(b.id, anchor));
      Widget pillarSlot(String id) => buildCategoryPillarSlot64(
        context,
        categoryId: id,
        readSetting: readSetting64,
        writeSetting: (k, v) => update(() => writeSetting64(k, v)),
        onCustomizeSlots: () => fire('route.LivePlay'),
      );
      List<Widget> renderBuckets(Map<String, List<String>> map) => [
        for (final e in map.entries) ...[
          _s64Heading(context, e.key),
          _s64Group(
            context,
            [
              for (final id in e.value) ...[
                options[id] ?? tile(id),
                if (b.id == 'category.danmaku' && id == 'setting.pip_danmaku')
                  ...buildPipExtraTiles64(
                    pipEnabled: selected('setting.pip_danmaku') == true,
                    dedicated: dedicated,
                    landscape: landscape,
                    accent: t64.accent,
                    ink: t64.ink,
                    inkMuted: t64.inkMuted,
                    inkSubtle: t64.inkSubtle,
                    readValue: readSetting64,
                    onChanged: (k, v) => update(() => writeSetting64(k, v)),
                  ),
              ],
            ],
            dividerIndent: dedicated ? 50 : 16,
          ),
        ],
      ];
      return ListView(
        key: dedicated ? const ValueKey('category-body') : null,
        controller: subpageScroll,
        primary: false,
        padding: EdgeInsets.fromLTRB(inset, 4, inset, 24),
        children: [
          if (dedicated &&
              filter.isEmpty &&
              (b.id == 'category.danmaku' || b.id == 'subpage.diagnostics'))
            pillarSlot(b.id),
          if (b.id == 'route.RecordSettings' && filter.isEmpty)
            _s64Group(context, [
              setting(
                '录制中心',
                to: 'route.Recorder',
                icon: AstraIcons.rec,
                hint: '查看任务与已保存的文件',
              ),
            ]),
          if (b.id == 'route.LocalInteraction' && filter.isEmpty)
            _s64Group(context, [
              ListTile(
                leading: face(0, radius: 18),
                title: txt('山野旅人', bold: true, color: t64.ink),
                subtitle: txt('本地身份 · 仅自己可见', size: 12, color: t64.inkMuted),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: t64.inkSubtle,
                ),
                onTap: () => fire('ui.chat.nickname'),
              ),
            ]),
          if (available.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: _s64Group(context, [
                ListTile(
                  key: const ValueKey('category-back'),
                  leading: Icon(_icons64[area], color: t64.accent),
                  title: txt('此设备没有适用的选项', bold: true, lines: 2, color: t64.ink),
                  subtitle: txt(
                    '返回' + parent + '查看本机可用的设置',
                    lines: 2,
                    size: 12,
                    color: t64.inkMuted,
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: t64.inkSubtle,
                  ),
                  onTap: () => fire('category.' + _areas64[area]),
                ),
              ]),
            )
          else if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 28),
              child: Center(
                child: dedicated
                    ? _s64Card(
                        context,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 26,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              DecoratedBox(
                                decoration: ShapeDecoration(
                                  color: t64.accentSoft,
                                  shape: SurfaceScale64.squircle(14),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Icon(
                                    AstraIcons.emptySearch,
                                    size: 28,
                                    color: t64.accent,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              txt('没有匹配的设置', bold: true, size: 16, color: t64.ink),
                              const SizedBox(height: 4),
                              TextButton(
                                onPressed: clear,
                                child: const Text('查看全部设置'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : txt('没有匹配的设置', color: t64.inkMuted),
              ),
            )
          else if (dedicated && visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: txt('匹配项已移至快捷位置', color: t64.inkMuted),
              ),
            )
          else ...[
            ...renderBuckets(basicMap),
            if (dedicated &&
                filter.isEmpty &&
                (b.id == 'category.appearance' || b.id == 'category.playback')) ...[
              _s64Heading(
                context,
                b.id == 'category.appearance'
                    ? '质感、动效与单手可达 · 6.4'
                    : '列表密度与直播间快捷槽 · 6.4',
              ),
              pillarSlot(b.id),
            ],
            if (advCount > 0)
              SettingsDisclosure64(
                toggleKey: ValueKey('category-advanced-toggle-' + b.id),
                count: advCount,
                expanded: advExpanded,
                onToggle: () => update(() => values['adv:' + b.id] = !advExpanded),
                children: renderBuckets(advMap),
              ),
          ],
          if (dedicated && !subpage && _moreSettings64[area] != null) ...[
            () {
              final tiles = buildCategoryMoreTiles64(
                shortcuts: _moreSettings64[area]!,
                data: data,
                filter: filter,
                fallbackIcon: _icons64[area],
                dedicated: dedicated,
                landscape: landscape,
                accent: t64.accent,
                ink: t64.ink,
                inkSubtle: t64.inkSubtle,
                onOpen: fire,
              );
              if (tiles.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _s64Heading(context, '常用入口'),
                  _s64Group(context, tiles, dividerIndent: 50),
                ],
              );
            }(),
          ],
        ],
      );
    }

    final filterField = Padding(
      padding: EdgeInsets.fromLTRB(inset, 8, inset, 2),
      child: TextField(
        key: dedicated ? const ValueKey('category-filter') : null,
        controller: settingsSearch,
        focusNode: settingsFocus,
        onChanged: query,
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: 14, color: t64.ink),
        decoration: _s64SearchDecoration(
          context,
          hintText: '筛选本页设置',
          radius: 22,
          prefixIcon: Icon(AstraIcons.search, size: 18, color: t64.inkMuted),
          suffixIcon: filter.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空筛选',
                  onPressed: clear,
                  icon: Icon(Icons.close_rounded, size: 17, color: t64.inkMuted),
                ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
        ),
      ),
    );
    final GlobalKey? activeLink = dedicated && split
        ? values['activeCategoryLink'] ??= GlobalKey()
        : null;
    if (activeLink != null && values['categoryAligned'] != true) {
      values['categoryAligned'] = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final anchor = activeLink.currentContext;
        if (!mounted || anchor == null) return;
        Scrollable.ensureVisible(
          anchor,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      });
    }
    Widget section(int i) {
      final id = 'category.' + _areas64[i];
      void open() {
        if (dedicated && b.id == id) {
          clear();
          settingsFocus.unfocus();
        } else {
          fire(id);
        }
      }

      final selected = i == area;
      final railHeight = b.desktop ? 36.0 : 44.0;
      final row = Padding(
        padding: const EdgeInsets.symmetric(vertical: 1.5),
        child: ListTile(
          key: dedicated ? ValueKey('category-link-' + _areas64[i]) : null,
          dense: true,
          minTileHeight: dedicated ? railHeight : null,
          visualDensity: b.desktop
              ? const VisualDensity(vertical: -3.0)
              : VisualDensity.compact,
          minLeadingWidth: 20,
          horizontalTitleGap: 10,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
          selected: selected,
          selectedTileColor: t64.accentSoft,
          shape: SurfaceScale64.squircle(10),
          leading: Icon(
            _icons64[i],
            size: 18,
            color: selected ? t64.accent : t64.inkMuted,
          ),
          title: txt(
            _options64[i],
            size: 13.5,
            bold: selected,
            color: selected ? t64.onAccentSoft : t64.ink,
            lines: 1,
          ),
          onTap: open,
        ),
      );
      return dedicated
          ? individual(
              'button:' + id,
              _options64[i],
              _icons64[i],
              open,
              selected ? KeyedSubtree(key: activeLink, child: row) : row,
              active: selected,
            )
          : row;
    }

    List<Widget> sectionGroup(int g) {
      final railHeight = b.desktop ? 36.0 : 44.0;
      Widget directRow(TopLevelSettingDirect64 d) => buildTopLevelDirectRow64(
        context,
        d,
        keyPrefix: 'category-direct',
        rail: true,
        compact: true,
        railRowHeight: railHeight,
        desktop: b.desktop,
        showBadge: false,
        onTap: () => fire(d.targetRoute),
      );
      final links = <Widget>[
        for (final d in topLevelDirectSettings64)
          if (d.groupIndex == g && d.afterCategoryIndex == -1) directRow(d),
      ];
      for (final i in _groups64[g]) {
        final w = section(i);
        if (!dedicated || !separated('button:category.' + _areas64[i]))
          links.add(w);
        for (final d in topLevelDirectSettings64)
          if (d.groupIndex == g && d.afterCategoryIndex == i)
            links.add(directRow(d));
      }
      if (links.isEmpty) return [];
      return [
        if (dedicated)
          Padding(
            padding: EdgeInsets.fromLTRB(10, g == 0 ? 6 : 11, 8, 3),
            child: txt(
              _orgNames[g],
              bold: true,
              size: 11.5,
              color: t64.inkSubtle,
            ),
          )
        else
          const SizedBox(height: 8),
        ...links,
      ];
    }

    Widget sidebar() {
      final groups = [
        for (int g = 0; g < _groups64.length; g++) ...sectionGroup(g),
      ];
      const padding = EdgeInsets.fromLTRB(12, 4, 12, 20);
      if (!dedicated)
        return Column(
          children: [
            filterField,
            Expanded(
              child: ListView(
                primary: false,
                padding: padding,
                children: groups,
              ),
            ),
          ],
        );
      final shortcuts = rowKeys(1).where(separated).toList();
      return zoneHost(
        1,
        Column(
          children: [
            if (showFilter) filterField,
            if (shortcuts.isNotEmpty) zoneRow(1, shortcuts),
            Expanded(
              child: SingleChildScrollView(
                key: const ValueKey('category-index'),
                primary: false,
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: groups,
                ),
              ),
            ),
          ],
        ),
        embedded: true,
      );
    }

    Widget quickBar() => zoneHost(
      1,
      showFilter
          ? filterField
          : ValueListenableBuilder<String?>(
              valueListenable: relocating,
              builder: (_, id, _) => id != null && canPut(id, 1)
                  ? SizedBox(
                      height: 44,
                      child: Center(
                        child: txt('移至快捷操作', size: 13, color: colors.primary),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
    );
    Widget list = groupList();
    if (dedicated) {
      if (split) {
        list = Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 820 + 2 * inset),
            child: list,
          ),
        );
      }
      list = zoneHost(2, list);
    }
    final body = split
        ? Row(
            children: [
              SizedBox(
                width: landscape
                    ? 225
                    : (b.desktop ? 252.0 : math.min(280.0, b.width * .28)),
                child: sidebar(),
              ),
              VerticalDivider(width: 1, thickness: 0.75, color: t64.hairline),
              Expanded(child: list),
            ],
          )
        : Column(
            children: [
              if (dedicated) quickBar() else if (showFilter) filterField,
              Expanded(child: list),
            ],
          );
    return CallbackShortcuts(
      bindings: {
        if (showFilter)
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              settingsFocus.requestFocus,
        if (showFilter)
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
              settingsFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (filter.isNotEmpty) {
            settingsSearch.clear();
            query('');
          } else if (settingsFocus.hasFocus) {
            settingsFocus.unfocus();
          } else {
            fire('back');
          }
        },
      },
      child: frame(context, b.title, body, hasToolRegion: dedicated),
    );
  }
}
