part of 'settings_catalog.dart';

void _addPlayerSettings(_Catalog c) {
  c
    // ---- D3: floating-window (PiP) danmaku subpage — all 15 entries iconed & 7 colliding titleKeys disambiguated ----
    ..section = SettingsSection.pipDanmaku
    ..subpage = null
    ..tier = SettingsTier.basic
    ..group = '_pip_switch'
    ..toggle(
      'pip_danmaku',
      'pip_danmaku_enable',
      Settings.enablePipDanmaku,
      AppIcons.settingsPipDanmaku,
      desc: 'pip_danmaku_desc',
      keywords: ['画中画', '小窗', 'PiP', '弹幕'],
    )
    ..toggle(
      'pip_captions',
      'pip_captions_enable',
      Settings.enablePipCaptions,
      AppIcons.localOverlay,
      desc: 'pip_captions_desc',
      keywords: ['画中画', '小窗', 'PiP', '字幕', '翻译'],
    )
    ..group = 'settings_group_style'
    ..toggle(
      'pip_danmaku_translate',
      'pip_danmaku_translate',
      Settings.enablePipDanmakuTranslate,
      AppIcons.settingsLanguage,
      desc: 'pip_danmaku_translate_desc',
      requires: _pipOn,
      keywords: ['画中画', '小窗', 'PiP', '弹幕', '翻译'],
    )
    ..slider(
      'pip_opacity',
      'settings_pip_danmaku_opacity',
      Settings.pipDanmakuOpacity,
      AppIcons.liquidGlassFrost,
      min: 0.1,
      max: 1,
      step: 0.05,
      format: _percent,
      requires: _pipOn,
      keywords: ['小窗', '透明', 'opacity', '弹幕'],
    )
    ..slider(
      'pip_speed',
      'settings_pip_danmaku_speed',
      Settings.pipDanmakuSpeed,
      AppIcons.recordQueue,
      min: 20,
      max: 400,
      step: 1,
      format: (value) => '${value.round()} px/s',
      requires: _pipOn,
      keywords: ['小窗', '速度', 'speed', '弹幕'],
    )
    ..slider(
      'pip_size',
      'settings_pip_danmaku_font_size',
      Settings.pipDanmakuFontSize,
      AppIcons.textSize,
      min: 8,
      max: 24,
      step: 0.5,
      format: (value) => '${value.toStringAsFixed(1)} px',
      requires: _pipOn,
      keywords: ['小窗', '字号', 'size', '弹幕'],
    )
    ..slider(
      'pip_weight',
      'settings_pip_danmaku_font_weight',
      Settings.pipDanmakuFontWeight,
      AppIcons.fontBodyLarge,
      min: 100,
      max: 900,
      step: 100,
      format: (value) => i18n(danmakuFontWeightNames[value.round()] ?? 'font_weight_normal'),
      requires: _pipOn,
      keywords: ['小窗', '粗细', 'weight', '弹幕'],
    )
    ..toggle(
      'pip_auto_scale',
      'pip_danmaku_auto_scale',
      Settings.pipDanmakuAutoScale,
      AppIcons.aspectRatio,
      desc: 'settings_pip_auto_scale_desc',
      requires: _pipOn,
      keywords: ['小窗', '缩放', '弹幕'],
    )
    ..toggle(
      'pip_no_emoji',
      'settings_pip_danmaku_no_emoji',
      Settings.pipDanmakuNoEmojiMode,
      AppIcons.danmakuUnavailable,
      requires: _pipOn,
      keywords: ['小窗', '表情', 'emoji', '弹幕'],
    )
    ..toggle(
      'pip_original_color',
      'pip_danmaku_original_color',
      Settings.pipDanmakuUseOriginalColor,
      AppIcons.dynamicColor,
      requires: _pipOn,
      keywords: ['小窗', '颜色', 'color', '弹幕'],
    )
    ..add(
      'pip_color',
      'pip_danmaku_color',
      (context, entry) => PipColorTile(entry: entry),
      settings: [Settings.pipDanmakuColor],
      keywords: ['小窗', '颜色', 'color', '弹幕'],
      searchIcon: AppIcons.themeColor,
    )
    ..group = 'settings_group_display_range'
    ..slider(
      'pip_area',
      'settings_pip_danmaku_area',
      Settings.pipDanmakuArea,
      AppIcons.portraitLayout,
      min: 0.1,
      max: 1,
      step: 0.05,
      format: _percent,
      requires: _pipOn,
      keywords: ['小窗', '区域', 'area', '弹幕'],
    )
    ..add(
      'pip_max_visible',
      'pip_danmaku_max_visible',
      (context, entry) => SettingCounterTile(
        entry: entry,
        setting: Settings.pipDanmakuMaxVisibleCount,
        icon: AppIcons.playbackInfo,
        min: 1,
        max: 20,
        requires: _pipOn(),
      ),
      settings: [Settings.pipDanmakuMaxVisibleCount],
      keywords: ['小窗', '数量', '弹幕'],
      searchIcon: AppIcons.playbackInfo,
    )
    ..slider(
      'pip_interval',
      'pip_danmaku_interval',
      Settings.pipDanmakuEmitInterval,
      AppIcons.recordInterval,
      min: 0.05,
      max: 2,
      step: 0.05,
      format: (value) => i18n('pip_danmaku_interval_seconds', args: {'seconds': value.toStringAsFixed(2)}),
      requires: _pipOn,
      keywords: ['小窗', '间隔', '弹幕'],
    )
    ..group = 'settings_group_smoothness'
    ..toggle(
      'pip_auto_fps',
      'settings_pip_fps_follow',
      Settings.pipDanmakuAutoFps,
      AppIcons.settingsRefreshRate,
      desc: 'pip_danmaku_fps_policy_desc',
      requires: _pipOn,
      keywords: ['小窗', '帧率', 'fps', '弹幕'],
    )
    ..add(
      'pip_fps',
      'settings_pip_danmaku_fps',
      (context, entry) => PipFpsTile(entry: entry),
      settings: [Settings.pipDanmakuFps],
      keywords: ['小窗', '帧率', 'fps', '弹幕'],
      searchIcon: AppIcons.settingsRefreshRate,
    )
    ..group = '_pip_reset'
    ..add(
      'pip_reset',
      'pip_danmaku_reset',
      (context, entry) => RestoreDefaultsTile(
        entry: entry,
        settings: pipDanmakuSettings,
        confirmTitle: 'pip_danmaku_reset',
        confirmMessage: 'pip_danmaku_reset_confirm',
      ),
      settings: pipDanmakuSettings,
      keywords: ['小窗', '默认', 'reset', '弹幕'],
      searchIcon: AppIcons.settingsRestoreDefaults,
    )
    // ---- D3 Tab 2: Decoder & Player Kernel (dead KernelTile ST-135 & redundant player_proxy_link ST-146 REMOVED!) ----
    ..section = SettingsSection.playerKernel
    ..tier = SettingsTier.basic
    ..group = 'settings_group_decode'
    ..toggle(
      'hardware_decoding',
      'enable_codec',
      Settings.enableCodec,
      AppIcons.settingsHardwareDecoding,
      desc: 'gpu_decode',
      requires: _hardwareDecodingFree,
      keywords: ['硬解', 'decode', 'GPU', '解码'],
    )
    ..toggle(
      'compat_mode',
      'compat_mode',
      Settings.playerCompatMode,
      AppIcons.settingsCompatMode,
      desc: 'settings_compat_mode_takeover',
      keywords: ['黑屏', 'MediaCodec', '卡顿', '兼容'],
      when: _android,
    )
    // Fixed ST-144: MT9655 TV native SurfaceView gated strictly to TV mode!
    ..add(
      'tv_native_surface_view',
      'tv_native_surface_view',
      (context, entry) => Tooltip(
        message: i18n('tv_native_surface_view_desc'),
        child: SettingToggleTile(entry: entry, setting: Settings.tvNativeSurfaceView, icon: AppIcons.castDevice),
      ),
      desc: 'tv_native_surface_view_summary',
      settings: [Settings.tvNativeSurfaceView],
      keywords: ['电视', 'SurfaceView', '硬解', '直通', '2K', 'MT9655'],
      when: _tv,
      searchIcon: AppIcons.castDevice,
    )
    ..toggle(
      'rtx_vsr',
      'enable_rtx_vsr',
      Settings.enableRtxVsr,
      AppIcons.settingsRtxVsr,
      desc: 'enable_rtx_vsr_subtitle',
      keywords: ['NVIDIA', 'RTX', '超分'],
      when: _windows,
    )
    ..group = 'settings_group_kernel'
    // Fixed ST-140: distinct window icon + explicit info button instead of hidden long-press!
    ..add(
      'standalone_mpv_window',
      'player_standalone_mpv_window',
      (context, entry) => Tooltip(
        message: i18n('player_standalone_mpv_window_hint'),
        child: Row(
          children: [
            Expanded(
              child: SettingToggleTile(
                entry: entry,
                setting: Settings.standaloneMpvWindow,
                icon: AppIcons.newPlayerWindow,
              ),
            ),
            IconButton(
              key: const ValueKey('settings-standalone-mpv-info'),
              tooltip: i18n('settings_standalone_mpv_info'),
              icon: Icon(AppIcons.info, size: AppIconSizes.md, color: Theme.of(context).colorScheme.onSurfaceVariant),
              onPressed: () => showAppDialog<void>(
                context: context,
                builder: (_) => AppDialog(
                  title: i18n('player_standalone_mpv_window'),
                  message: i18n('player_standalone_mpv_window_hint'),
                  actions: [DialogActionButton(label: i18n('got_it'), onPressed: () => Navigator.of(context).pop())],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
        ),
      ),
      desc: 'player_standalone_mpv_window_summary',
      settings: [Settings.standaloneMpvWindow],
      keywords: ['mpv', '独立窗口', 'standalone', 'window'],
      when: _desktopShell,
      searchIcon: AppIcons.newPlayerWindow,
    )
    ..toggle(
      'hard_stop',
      'force_destroy_player',
      Settings.useHardStopOnExit,
      AppIcons.settingsHardStop,
      desc: 'force_destroy_player_subtitle',
      keywords: ['停止', '释放', '进程', 'mpv'],
    )
    // ---- D3 Tab 2: MPV Low-Level Driver Options (Advanced, ST-147..ST-148) ----
    ..tier = SettingsTier.advanced
    ..group = 'mpv_advanced_settings'
    ..toggle(
      'custom_output',
      'custom_output_hwdec',
      Settings.customPlayerOutput,
      AppIcons.settingsCustomOutput,
      desc: 'settings_custom_output_takeover',
      requires: _customOutputFree,
      keywords: ['mpv', 'vo', 'ao', 'hwdec', '驱动'],
    )
    ..add(
      'video_output',
      'video_output_driver',
      (context, entry) => MpvOptionTile(entry: entry, kind: MpvOptionKind.video),
      settings: [Settings.videoOutputDriver],
      keywords: ['mpv', 'vo', '视频驱动'],
      opens: true,
      searchIcon: AppIcons.settingsVideoOutput,
    )
    ..add(
      'audio_output',
      'audio_output_driver',
      (context, entry) => MpvOptionTile(entry: entry, kind: MpvOptionKind.audio),
      settings: [Settings.audioOutputDriver],
      keywords: ['mpv', 'ao', '音频驱动'],
      opens: true,
      searchIcon: AppIcons.settingsAudioOutput,
    )
    ..add(
      'hardware_decoder',
      'hardware_decoder',
      (context, entry) => MpvOptionTile(entry: entry, kind: MpvOptionKind.decoder),
      settings: [Settings.videoHardwareDecoder],
      keywords: ['mpv', 'hwdec', '硬件解码器'],
      opens: true,
      searchIcon: AppIcons.settingsDecoder,
    )
    ..group = '_kernel_reset'
    ..add(
      'kernel_reset',
      'settings_restore_defaults',
      (context, entry) => RestoreDefaultsTile(
        entry: entry,
        settings: kernelSettings,
        confirmTitle: 'settings_kernel_reset_title',
        confirmMessage: 'settings_kernel_reset_confirm',
      ),
      desc: 'settings_kernel_reset_desc',
      settings: kernelSettings,
      keywords: ['默认', 'reset', 'mpv', '恢复'],
      searchIcon: AppIcons.settingsRestoreDefaults,
    );
}

/// Settings of the floating-window danmaku page, its switch included (its
/// restore, 3.x `pip_danmaku_reset_confirm`).
const List<Setting<Object>> pipDanmakuSettings = [
  Settings.enablePipDanmaku,
  Settings.enablePipDanmakuTranslate,
  Settings.enablePipCaptions,
  Settings.pipDanmakuAutoScale,
  Settings.pipDanmakuNoEmojiMode,
  Settings.pipDanmakuUseOriginalColor,
  Settings.pipDanmakuColor,
  Settings.pipDanmakuFontSize,
  Settings.pipDanmakuFontWeight,
  Settings.pipDanmakuSpeed,
  Settings.pipDanmakuOpacity,
  Settings.pipDanmakuArea,
  Settings.pipDanmakuMaxVisibleCount,
  Settings.pipDanmakuEmitInterval,
  Settings.pipDanmakuFps,
  Settings.pipDanmakuAutoFps,
];

/// Settings of the player page's restore: only that page (3.x also reset
/// the preferred qualities, U.6c P9).
const List<Setting<Object>> kernelSettings = [
  Settings.enableCodec,
  Settings.playerCompatMode,
  Settings.tvNativeSurfaceView,
  Settings.useHardStopOnExit,
  Settings.customPlayerOutput,
  Settings.standaloneMpvWindow,
  Settings.videoOutputDriver,
  Settings.audioOutputDriver,
  Settings.videoHardwareDecoder,
  Settings.enableRtxVsr,
];
