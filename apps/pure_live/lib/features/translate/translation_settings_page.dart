import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/features/translate/translation_engine_section.dart';
import 'package:pure_live/features/translate/translation_offline_section.dart';
import 'package:pure_live/features/translate/translation_settings_sections.dart';
import 'package:pure_live/features/translate/translation_style_controls.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/translate/glossary_manager_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_settings_dialogs.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

/// PureLive Studio translation settings page with:
/// - Permanently pinned top live preview on mobile (and pinned left preview on wide desktop)
///   so scrolling any slider, color, or layout toggle below reflects immediately without moving;
/// - Scoped [ValueNotifier] draft state so slider drags update at 120fps with zero SQLite writes;
/// - Lazy [ListView.builder] with per-section [RepaintBoundary] isolation eliminating scroll jank.
class TranslationSettingsPage extends ConsumerStatefulWidget {
  /// Creates the studio, optionally embedded in a settings pane.
  const new({this.route, this.onBack, super.key});

  /// Existing settings route arguments.
  final RouteArgs? route;

  /// Optional navigation callback for a narrow settings pane.
  final VoidCallback? onBack;

  @override
  ConsumerState<TranslationSettingsPage> createState() => _TranslationSettingsPageState();
}

class _TranslationSettingsPageState extends ConsumerState<TranslationSettingsPage> {
  TranslationHost? _host;
  late final ValueNotifier<TranslationPreferences> _draftPrefs;
  late final ValueNotifier<double> _draftAnchorY;
  late final ValueNotifier<bool> _previewLandscape;
  bool _draggingSlider = false;
  bool _previewCollapsed = false;
  TranslationMode _lastMode = TranslationMode.cloudByok;
  String? _lastGuardKey;
  bool _lastHasCustomFont = false;

  @override
  void initState() {
    super.initState();
    final host = ref.read(translationHostProvider);
    _host = host;
    _draftPrefs = ValueNotifier<TranslationPreferences>(host.preferences);
    _draftAnchorY = ValueNotifier<double>(host.captionAnchorFor('inline').dy);
    _previewLandscape = ValueNotifier<bool>(false);
    _lastMode = host.preferences.mode;
    _lastGuardKey = host.activeGuardBanner?.title;
    _lastHasCustomFont = host.customFontPath.isNotEmpty;
    host.addListener(_onHostChanged);
  }

  @override
  void dispose() {
    _host?.removeListener(_onHostChanged);
    _draftPrefs.dispose();
    _draftAnchorY.dispose();
    _previewLandscape.dispose();
    super.dispose();
  }

  void _onHostChanged() {
    final host = _host;
    if (host == null || !mounted) return;
    if (!_draggingSlider) {
      _draftPrefs.value = host.preferences;
      _draftAnchorY.value = host.captionAnchorFor('inline').dy;
    }
    final nextMode = host.preferences.mode;
    final nextGuardKey = host.activeGuardBanner?.title;
    final nextHasFont = host.customFontPath.isNotEmpty;
    if (nextMode != _lastMode || nextGuardKey != _lastGuardKey || nextHasFont != _lastHasCustomFont) {
      setState(() {
        _lastMode = nextMode;
        _lastGuardKey = nextGuardKey;
        _lastHasCustomFont = nextHasFont;
      });
    }
  }

  void _previewPrefs(TranslationPreferences next) {
    _draggingSlider = true;
    _draftPrefs.value = next;
  }

  void _commitPrefs(TranslationPreferences next) {
    _draggingSlider = false;
    _draftPrefs.value = next;
    final host = _host;
    if (host != null) {
      unawaited(host.updatePreferences(next));
    }
  }

  void _previewAnchorY(double y) {
    _draggingSlider = true;
    _draftAnchorY.value = y.clamp(0.0, 1.0);
  }

  void _commitAnchorY(double y) {
    _draggingSlider = false;
    final clamped = y.clamp(0.0, 1.0);
    _draftAnchorY.value = clamped;
    final host = _host;
    if (host != null) {
      final dx = host.captionAnchorFor('inline').dx;
      unawaited(host.saveCaptionAnchor('inline', Offset(dx, clamped)));
      unawaited(host.saveCaptionAnchor('landscape', Offset(dx, clamped)));
    }
  }

  static TranslationPreferences _applyPreset(TranslationPreferences prefs, TranslationAppearancePreset preset) =>
      switch (preset) {
        TranslationAppearancePreset.clean => prefs.copyWith(
          appearancePreset: preset,
          targetFontSize: 15,
          sourceFontSize: 12,
          scrimOpacity: 0.50,
          strokeEnabled: true,
        ),
        TranslationAppearancePreset.cinema => prefs.copyWith(
          appearancePreset: preset,
          targetFontSize: 17,
          sourceFontSize: 13,
          scrimOpacity: 0.78,
          strokeEnabled: true,
        ),
        TranslationAppearancePreset.highContrast => prefs.copyWith(
          appearancePreset: preset,
          targetFontSize: 18,
          sourceFontSize: 14,
          scrimOpacity: 0.90,
          strokeEnabled: true,
        ),
        TranslationAppearancePreset.standard => prefs.copyWith(
          appearancePreset: preset,
          targetFontSize: 15,
          sourceFontSize: 12,
          scrimOpacity: 0.74,
          strokeEnabled: true,
        ),
      };

  static String _silenceLabel(SilenceGateLevel level) => switch (level) {
    SilenceGateLevel.standard => '标准 · 通用直播',
    SilenceGateLevel.strict => '严格 · 歌回/强 BGM',
  };

  Widget _buildPinnedPreview({required bool pinned}) => RepaintBoundary(
    child: ValueListenableBuilder<TranslationPreferences>(
      valueListenable: _draftPrefs,
      builder: (context, prefs, _) => ValueListenableBuilder<double>(
        valueListenable: _draftAnchorY,
        builder: (context, anchorY, _) => ValueListenableBuilder<bool>(
          valueListenable: _previewLandscape,
          builder: (context, isLandscape, _) => TranslationPreviewBanner(
            preferences: prefs,
            hasCustomFont: _lastHasCustomFont,
            anchorY: anchorY,
            pinned: pinned,
            collapsed: pinned && _previewCollapsed,
            landscapePreview: isLandscape,
            onLandscapePreviewChanged: (next) => _previewLandscape.value = next,
            onToggleCollapsed: pinned ? () => setState(() => _previewCollapsed = !_previewCollapsed) : null,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(translationHostProvider);
    if (!identical(_host, host)) {
      _host?.removeListener(_onHostChanged);
      _host = host;
      host.addListener(_onHostChanged);
      _draftPrefs.value = host.preferences;
      _draftAnchorY.value = host.captionAnchorFor('inline').dy;
      _lastMode = host.preferences.mode;
      _lastGuardKey = host.activeGuardBanner?.title;
      _lastHasCustomFont = host.customFontPath.isNotEmpty;
    }

    final tokens = LiveColorTokens.of(context);
    final guard = host.activeGuardBanner;
    final isTelevision = UiMode.parse(watchSetting(ref, Settings.uiMode))
        .showsTv(television: ref.watch(televisionDeviceProvider));

    // Discrete, lazily-built sections wrapped in RepaintBoundary for rock-solid scroll FPS.
    final sections = <Widget>[
      if (guard != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TranslateGuardBanner(model: guard),
        ),
      _modeSection(host, autofocusFirst: isTelevision),
      if (_lastMode == TranslationMode.localOffline)
        TranslationOfflineSection(host: host, isTelevision: isTelevision)
      else
        TranslationEngineSection(host: host),
      _appearanceSection(host),
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TranslationPlaygroundCard(host: host),
      ),
    ];

    return Scaffold(
      key: const ValueKey('settings-page-live-translation'),
      appBar: settingsPageAppBar(
        context,
        title: '实时字幕与翻译',
        leading: widget.onBack == null ? null : BackButton(onPressed: widget.onBack),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          if (!wide) {
            // Mobile / narrow: fixed pinned top live preview + independent lazy scrollable body below!
            return Column(
              children: [
                ColoredBox(
                  key: const ValueKey('translate-pinned-preview-dock'),
                  color: Theme.of(context).colorScheme.surface,
                  child: _buildPinnedPreview(pinned: true),
                ),
                Divider(height: 1, color: tokens.borderSubtle),
                Expanded(
                  child: ListView.builder(
                    key: const ValueKey('settings-translate-scroll'),
                    physics: const PureLiveScrollPhysics(),
                    scrollCacheExtent: const ScrollCacheExtent.pixels(480),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    itemCount: sections.length,
                    itemBuilder: (context, index) => Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: readableContentMaxWidth),
                        child: RepaintBoundary(child: sections[index]),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }

          // Desktop / wide tablet / TV: sticky left live preview pane + independent lazy scrollable right pane.
          // On TV / directional D-Pad mode (issue #362), exclude the decorative preview controls from focus
          // traversal so initial focus lands strictly on the top switch in the right column and Up/Down walks
          // top-to-bottom without hopping diagonally across columns.
          final directional = isTelevision || MediaQuery.navigationModeOf(context) == NavigationMode.directional;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 348,
                child: ExcludeFocus(
                  excluding: directional,
                  child: ColoredBox(
                    key: const ValueKey('translate-pinned-preview-dock'),
                    color: tokens.canvas,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                      child: _buildPinnedPreview(pinned: false),
                    ),
                  ),
                ),
              ),
              VerticalDivider(width: 1, color: tokens.borderSubtle),
              Expanded(
                child: FocusTraversalGroup(
                  policy: WidgetOrderTraversalPolicy(),
                  child: ListView.builder(
                    key: const ValueKey('settings-translate-scroll'),
                    physics: const PureLiveScrollPhysics(),
                    scrollCacheExtent: const ScrollCacheExtent.pixels(540),
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
                    itemCount: sections.length,
                    itemBuilder: (context, index) => Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: readableContentMaxWidth),
                        child: RepaintBoundary(child: sections[index]),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _modeSection(TranslationHost host, {bool autofocusFirst = false}) =>
      ValueListenableBuilder<TranslationPreferences>(
        valueListenable: _draftPrefs,
        builder: (context, prefs, _) => SettingsGroup(
          first: true,
          title: '01 · 基础与推理模式',
          children: [
            SwitchListTile(
              key: const ValueKey('settings-translate-enabled'),
              autofocus: autofocusFirst,
              title: const Text('启用实时字幕与翻译'),
              subtitle: Text(prefs.enabled ? '已开启 · 进房后按需运行' : '默认关闭 · 零后台开销、零音频占用'),
              value: prefs.enabled,
              onChanged: (value) {
                _draftPrefs.value = prefs.copyWith(enabled: value);
                unawaited(host.setEnabled(enabled: value));
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: LiveSlidingSegmentBar<TranslationMode>(
                selected: prefs.mode,
                options: const [
                  LiveSegmentOption(
                    value: TranslationMode.localOffline,
                    label: '本机离线',
                    key: ValueKey('mode-localOffline'),
                  ),
                  LiveSegmentOption(value: TranslationMode.cloudByok, label: '云端 API', key: ValueKey('mode-cloudByok')),
                  LiveSegmentOption(value: TranslationMode.companion, label: '局域网主机', key: ValueKey('mode-companion')),
                ],
                onChanged: (mode) => _commitPrefs(prefs.copyWith(mode: mode)),
              ),
            ),
            SettingsLinkRow(
              icon: AppIcons.settingsLanguage,
              title: '源语言',
              value: prefs.sourceLanguage == 'auto' ? '自动识别' : translationLanguageLabel(prefs.sourceLanguage),
              onTap: () => unawaited(showTranslationLanguagePicker(context, host, source: true)),
            ),
            SettingsLinkRow(
              key: const ValueKey('settings-translate-target-lang'),
              icon: AppIcons.allLanguages,
              title: '目标语言',
              value: translationLanguageLabel(prefs.targetLanguage),
              onTap: () => unawaited(showTranslationLanguagePicker(context, host)),
            ),
            SwitchListTile(
              title: const Text('优先使用已有字幕轨'),
              subtitle: const Text('有 CC 字幕时直接翻译，节省语音识别开销并避免字幕重影'),
              value: prefs.preferExistingSubtitles,
              onChanged: (value) => _commitPrefs(prefs.copyWith(preferExistingSubtitles: value)),
            ),
          ],
        ),
      );

  Widget _appearanceSection(TranslationHost host) => ValueListenableBuilder<TranslationPreferences>(
    valueListenable: _draftPrefs,
    builder: (context, prefs, _) => ValueListenableBuilder<double>(
      valueListenable: _draftAnchorY,
      builder: (context, anchorY, _) => SettingsGroup(
        title: '03 · 字幕与弹幕样式、术语表与隐私隔离',
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('外观预设（调节下方滑块时顶部预览固定实时联动）', style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (preset, label) in const [
                      (TranslationAppearancePreset.clean, '清爽'),
                      (TranslationAppearancePreset.cinema, '影院'),
                      (TranslationAppearancePreset.highContrast, '高对比'),
                      (TranslationAppearancePreset.standard, '默认'),
                    ])
                      ChoiceChip(
                        key: ValueKey('preset-${preset.name}'),
                        label: Text(label),
                        selected: prefs.appearancePreset == preset,
                        onSelected: (_) => _commitPrefs(_applyPreset(prefs, preset)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '译文字号 · ${prefs.targetFontSize.toStringAsFixed(0)} sp',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                Slider(
                  value: prefs.targetFontSize.clamp(12, 36),
                  min: 12,
                  max: 36,
                  divisions: 24,
                  onChanged: (value) => _previewPrefs(prefs.copyWith(targetFontSize: value)),
                  onChangeEnd: (value) => _commitPrefs(prefs.copyWith(targetFontSize: value)),
                ),
                Text(
                  '原文字号 · ${prefs.sourceFontSize.toStringAsFixed(0)} sp',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                Slider(
                  value: prefs.sourceFontSize.clamp(10, 28),
                  min: 10,
                  max: 28,
                  divisions: 18,
                  onChanged: (value) => _previewPrefs(prefs.copyWith(sourceFontSize: value)),
                  onChangeEnd: (value) => _commitPrefs(prefs.copyWith(sourceFontSize: value)),
                ),
                Text('底衬透明度 · ${(prefs.scrimOpacity * 100).round()}%', style: Theme.of(context).textTheme.bodyMedium),
                Slider(
                  value: prefs.scrimOpacity.clamp(0, 1),
                  divisions: 20,
                  onChanged: (value) => _previewPrefs(prefs.copyWith(scrimOpacity: value)),
                  onChangeEnd: (value) => _commitPrefs(prefs.copyWith(scrimOpacity: value)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Text('零延迟推理档位', style: Theme.of(context).textTheme.bodyMedium),
                LiveSlidingSegmentBar<TranslationLatencyProfile>(
                  key: const ValueKey('settings-translate-latency-profile'),
                  selected: prefs.latencyProfile,
                  options: const [
                    LiveSegmentOption(
                      value: TranslationLatencyProfile.ultraLow,
                      label: '极速零延迟',
                      key: ValueKey('settings-latency-ultraLow'),
                    ),
                    LiveSegmentOption(
                      value: TranslationLatencyProfile.balanced,
                      label: '均衡',
                      key: ValueKey('settings-latency-balanced'),
                    ),
                    LiveSegmentOption(
                      value: TranslationLatencyProfile.accurate,
                      label: '精准',
                      key: ValueKey('settings-latency-accurate'),
                    ),
                  ],
                  onChanged: (profile) => _commitPrefs(prefs.copyWith(latencyProfile: profile)),
                ),
              ],
            ),
          ),
          SwitchListTile(
            key: const ValueKey('settings-translate-show-hud'),
            title: const Text('画质旁显示实时翻译延迟小图标'),
            subtitle: const Text('在播放器画质开关旁直观展示译文延迟 (ms)，点击即可快速调节'),
            value: prefs.showLatencyHud,
            onChanged: (value) => _commitPrefs(prefs.copyWith(showLatencyHud: value)),
          ),
          SwitchListTile(
            title: const Text('字幕描边阴影'),
            value: prefs.strokeEnabled,
            onChanged: (value) => _commitPrefs(prefs.copyWith(strokeEnabled: value)),
          ),
          SubtitleAdvancedStyleSection(
            host: host,
            prefs: prefs,
            anchorY: anchorY,
            onPreviewChanged: _previewPrefs,
            onCommit: _commitPrefs,
            onAnchorPreviewChanged: _previewAnchorY,
            onAnchorCommit: _commitAnchorY,
            onZoneOrientationFocused: (landscape) => _previewLandscape.value = landscape,
          ),
          SwitchListTile(
            key: const ValueKey('settings-translate-letterbox'),
            title: const Text('宽屏优先放下方黑边区'),
            subtitle: const Text('iPad 与桌面横屏存在上下黑边时，优先把字幕放进底部黑边不遮画面'),
            value: prefs.preferLetterboxBottom,
            onChanged: (value) => _commitPrefs(prefs.copyWith(preferLetterboxBottom: value)),
          ),
          SettingsLinkRow(
            key: const ValueKey('settings-translate-silence-gate'),
            icon: AppIcons.audioOnly,
            title: '静音幻觉门控',
            subtitle: 'Silero VAD v6.3 神经门控 · 实时热切换阈值防歌回误编',
            value: _silenceLabel(prefs.silenceGateLevel),
            onTap: () => _commitPrefs(
              prefs.copyWith(
                silenceGateLevel: prefs.silenceGateLevel == SilenceGateLevel.standard
                    ? SilenceGateLevel.strict
                    : SilenceGateLevel.standard,
              ),
            ),
          ),
          SettingsLinkRow(
            key: const ValueKey('settings-translate-glossary'),
            icon: AppIcons.iptvGuide,
            title: '分房间术语表',
            subtitle: '当前房间 > 主播级 > 全局 · 支持表情/正则/黑话与 JSON 导入导出',
            value: '${prefs.glossary.length} 条',
            onTap: () => unawaited(showGlossaryManagerSheet(context, host)),
          ),
          SettingsLinkRow(
            key: const ValueKey('settings-translate-isolation'),
            icon: AppIcons.password,
            title: 'WebDAV / 局域网隐私隔离',
            subtitle: '7 类双向规则 · 5 类凭据与模型留在本机，偏好与术语可同步',
            value: '查看规则',
            onTap: () => unawaited(showTranslationIsolationDialog(context)),
          ),
        ],
      ),
    ),
  );
}
