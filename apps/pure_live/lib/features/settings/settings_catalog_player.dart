part of 'settings_catalog.dart';

void _addPlayerSettings(_Catalog c) {
  c
    // ---- floating-window danmaku (U.6c c14; the page has a preview) ----
    ..section = SettingsSection.pipDanmaku
    ..group = '_pip_switch'
    ..toggle('pip_danmaku', 'pip_danmaku_enable', Settings.enablePipDanmaku, null, keywords: ['画中画', '小窗', 'PiP', '弹幕'])
    ..group = 'settings_group_style'
    ..slider(
      'pip_opacity',
      'opacity',
      Settings.pipDanmakuOpacity,
      null,
      min: 0.1,
      max: 1,
      step: 0.05,
      format: _percent,
      requires: _pipOn,
      keywords: ['小窗', '透明', 'opacity'],
    )
    ..slider(
      'pip_speed',
      'speed',
      Settings.pipDanmakuSpeed,
      null,
      min: 20,
      max: 400,
      step: 1,
      format: (value) => '${value.round()} px/s',
      requires: _pipOn,
      keywords: ['小窗', '速度', 'speed'],
    )
    ..slider(
      'pip_size',
      'font_size',
      Settings.pipDanmakuFontSize,
      null,
      min: 8,
      max: 24,
      step: 0.5,
      format: (value) => '${value.toStringAsFixed(1)} px',
      requires: _pipOn,
      keywords: ['小窗', '字号', 'size'],
    )
    ..slider(
      'pip_weight',
      'font_weight',
      Settings.pipDanmakuFontWeight,
      null,
      min: 100,
      max: 900,
      step: 100,
      format: (value) => i18n(danmakuFontWeightNames[value.round()] ?? 'font_weight_normal'),
      requires: _pipOn,
      keywords: ['小窗', '粗细', 'weight'],
    )
    ..toggle(
      'pip_auto_scale',
      'pip_danmaku_auto_scale',
      Settings.pipDanmakuAutoScale,
      null,
      desc: 'settings_pip_auto_scale_desc',
      requires: _pipOn,
      keywords: ['小窗', '缩放'],
    )
    ..toggle(
      'pip_no_emoji',
      'danmaku_no_emoji',
      Settings.pipDanmakuNoEmojiMode,
      null,
      requires: _pipOn,
      keywords: ['小窗', '表情', 'emoji'],
    )
    ..toggle(
      'pip_original_color',
      'pip_danmaku_original_color',
      Settings.pipDanmakuUseOriginalColor,
      null,
      requires: _pipOn,
      keywords: ['小窗', '颜色', 'color'],
    )
    ..add(
      'pip_color',
      'pip_danmaku_color',
      (context, entry) => PipColorTile(entry: entry),
      settings: [Settings.pipDanmakuColor],
      keywords: ['小窗', '颜色', 'color'],
    )
    ..group = 'settings_group_display_range'
    ..slider(
      'pip_area',
      'danmaku_area',
      Settings.pipDanmakuArea,
      null,
      min: 0.1,
      max: 1,
      step: 0.05,
      format: _percent,
      requires: _pipOn,
      keywords: ['小窗', '区域', 'area'],
    )
    ..add(
      'pip_max_visible',
      'pip_danmaku_max_visible',
      (context, entry) => SettingCounterTile(
        entry: entry,
        setting: Settings.pipDanmakuMaxVisibleCount,
        min: 1,
        max: 20,
        requires: _pipOn(),
      ),
      settings: [Settings.pipDanmakuMaxVisibleCount],
      keywords: ['小窗', '数量'],
    )
    ..slider(
      'pip_interval',
      'pip_danmaku_interval',
      Settings.pipDanmakuEmitInterval,
      null,
      min: 0.05,
      max: 2,
      step: 0.05,
      format: (value) => i18n('pip_danmaku_interval_seconds', args: {'seconds': value.toStringAsFixed(2)}),
      requires: _pipOn,
      keywords: ['小窗', '间隔'],
    )
    ..group = 'settings_group_smoothness'
    ..toggle(
      'pip_auto_fps',
      'settings_pip_fps_follow',
      Settings.pipDanmakuAutoFps,
      null,
      desc: 'pip_danmaku_fps_policy_desc',
      requires: _pipOn,
      keywords: ['小窗', '帧率', 'fps'],
    )
    ..add(
      'pip_fps',
      'danmaku_fps',
      (context, entry) => PipFpsTile(entry: entry),
      settings: [Settings.pipDanmakuFps],
      keywords: ['小窗', '帧率', 'fps'],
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
      keywords: ['小窗', '默认', 'reset'],
    )
    // ---- player (U.6c c9–c11) ----
    ..section = SettingsSection.playerKernel
    ..group = 'settings_group_kernel'
    ..add(
      'kernel',
      'kernel_switch',
      (context, entry) => KernelTile(entry: entry),
      desc: 'kernel_switch_subtitle',
      keywords: ['mpv', '播放器', '内核'],
    )
    ..add(
      'standalone_mpv_window',
      'player_standalone_mpv_window',
      (context, entry) => Tooltip(
        message: i18n('player_standalone_mpv_window_hint'),
        child: SettingToggleTile(
          entry: entry,
          setting: Settings.standaloneMpvWindow,
          icon: AppIcons.settingsCustomOutput,
        ),
      ),
      desc: 'player_standalone_mpv_window_summary',
      settings: [Settings.standaloneMpvWindow],
      keywords: ['mpv', '独立窗口', 'standalone', 'window'],
      when: _desktopShell,
    )
    ..toggle(
      'hard_stop',
      'force_destroy_player',
      Settings.useHardStopOnExit,
      AppIcons.settingsHardStop,
      desc: 'force_destroy_player_subtitle',
    )
    ..group = 'settings_group_decode'
    ..toggle(
      'hardware_decoding',
      'enable_codec',
      Settings.enableCodec,
      AppIcons.settingsHardwareDecoding,
      desc: 'gpu_decode',
      requires: _hardwareDecodingFree,
      keywords: ['硬解', 'decode', 'GPU'],
    )
    ..toggle(
      'compat_mode',
      'compat_mode',
      Settings.playerCompatMode,
      AppIcons.settingsCompatMode,
      desc: 'settings_compat_mode_takeover',
      keywords: ['黑屏', 'MediaCodec', '卡顿'],
      when: _android,
    )
    ..add(
      'tv_native_surface_view',
      'tv_native_surface_view',
      (context, entry) => Tooltip(
        message: i18n('tv_native_surface_view_desc'),
        child: SettingToggleTile(
          entry: entry,
          setting: Settings.tvNativeSurfaceView,
          icon: AppIcons.settingsHardwareDecoding,
        ),
      ),
      desc: 'tv_native_surface_view_summary',
      settings: [Settings.tvNativeSurfaceView],
      keywords: ['电视', 'SurfaceView', '硬解', '直通', '2K', 'MT9655'],
      when: _android,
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
    ..group = 'settings_group_network'
    ..add(
      'player_proxy_link',
      'network_proxy',
      (context, entry) => PlayerProxyLinkTile(entry: entry),
      desc: 'settings_player_proxy_link_desc',
      settings: [Settings.enableProxy],
      keywords: ['代理', 'proxy'],
      opens: true,
    )
    ..group = 'mpv_advanced_settings'
    ..toggle(
      'custom_output',
      'custom_output_hwdec',
      Settings.customPlayerOutput,
      AppIcons.settingsCustomOutput,
      desc: 'settings_custom_output_takeover',
      requires: _customOutputFree,
      keywords: ['mpv', 'vo', 'ao', 'hwdec'],
    )
    ..add(
      'video_output',
      'video_output_driver',
      (context, entry) => MpvOptionTile(entry: entry, kind: MpvOptionKind.video),
      settings: [Settings.videoOutputDriver],
      keywords: ['mpv', 'vo'],
      opens: true,
    )
    ..add(
      'audio_output',
      'audio_output_driver',
      (context, entry) => MpvOptionTile(entry: entry, kind: MpvOptionKind.audio),
      settings: [Settings.audioOutputDriver],
      keywords: ['mpv', 'ao'],
      opens: true,
    )
    ..add(
      'hardware_decoder',
      'hardware_decoder',
      (context, entry) => MpvOptionTile(entry: entry, kind: MpvOptionKind.decoder),
      settings: [Settings.videoHardwareDecoder],
      keywords: ['mpv', 'hwdec'],
      opens: true,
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
      keywords: ['默认', 'reset', 'mpv'],
    );
}

/// Settings of the floating-window danmaku page, its switch included (its
/// restore, 3.x `pip_danmaku_reset_confirm`).
const List<Setting<Object>> pipDanmakuSettings = [
  Settings.enablePipDanmaku,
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
