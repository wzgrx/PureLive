import 'package:purelive_astra_ui/chat_options_64.dart';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'live_caption_overlay.dart';
import 'translation_tokens.dart';
import 'words.dart' show ClientWords;

/// Live translation control drawer rendered as a bottom sheet on phone portrait
/// (`24px` top radius + `35×4px` drag handle, maxHeight `84%`) or lateral right
/// drawer (`clamp(360px, 39%, 540px)`) on landscape / iPad / desktop.
class TranslateControlSheet extends StatelessWidget {
  const TranslateControlSheet({
    super.key,
    required this.enabled,
    required this.statusBadge,
    required this.inputOrigin,
    required this.targetLanguageLabel,
    required this.displayFormat,
    required this.capabilities,
    required this.offsetMs,
    required this.isSpeechOffsetDomain,
    required this.translateSuperChat,
    required this.translateChat,
    required this.transcriptCount,
    required this.glossaryCount,
    this.locked = false,
    this.lateral = false,
    this.guardBanner,
    this.onGuardAction,
    required this.onClose,
    required this.onToggleEnabled,
    required this.onPickInputOrigin,
    required this.onPickTargetLanguage,
    required this.onSelectFormat,
    required this.onAdjustOffsetMs,
    required this.onResetOffset,
    required this.onEnterPositionEdit,
    required this.onToggleSuperChat,
    required this.onToggleChat,
    required this.onOpenTranscript,
    required this.onOpenGlossary,
    required this.onOpenSettings,
  });

  final bool enabled;
  final String statusBadge;
  final TranslationInputOrigin inputOrigin;
  final String targetLanguageLabel;
  final CaptionDisplayFormat displayFormat;
  final CaptionCapabilityFlags capabilities;
  final int offsetMs;
  final bool isSpeechOffsetDomain;
  final bool translateSuperChat;
  final bool translateChat;
  final int transcriptCount;
  final int glossaryCount;
  final bool locked;
  final bool lateral;
  final GuardBannerModel? guardBanner;
  final VoidCallback? onGuardAction;
  final VoidCallback onClose;
  final ValueChanged<bool> onToggleEnabled;
  final VoidCallback onPickInputOrigin;
  final VoidCallback onPickTargetLanguage;
  final ValueChanged<CaptionDisplayFormat> onSelectFormat;
  final ValueChanged<int> onAdjustOffsetMs;
  final VoidCallback onResetOffset;
  final VoidCallback onEnterPositionEdit;
  final ValueChanged<bool> onToggleSuperChat;
  final ValueChanged<bool> onToggleChat;
  final VoidCallback onOpenTranscript;
  final VoidCallback onOpenGlossary;
  final VoidCallback onOpenSettings;

  static String inputOriginLabel(TranslationInputOrigin origin) =>
      switch (origin) {
        TranslationInputOrigin.autoPreferSubtitle => '自动（优先已有字幕）',
        TranslationInputOrigin.subtitleOnly => '仅已有字幕',
        TranslationInputOrigin.speechOnly => '语音实时识别',
      };

  static String formatOffsetSeconds(int ms, {BuildContext? context}) {
    final seconds = ms / 1000.0;
    final sign = ms >= 0 ? '+' : '';
    final value = '$sign${seconds.toStringAsFixed(1)}';
    return context == null ? '$value 秒'
        : ClientWords.of(context, '{seconds} 秒', args: {'seconds': value});
  }

  Widget _card(StudioTranslatePalette pal, List<Widget> children) => Material(
    color: pal.canvas,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: pal.line.withValues(alpha: 0.55)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < children.length; i++) ...[
          if (i > 0)
            Divider(
              height: 1,
              indent: 14,
              endIndent: 14,
              color: pal.line.withValues(alpha: 0.7),
            ),
          children[i],
        ],
      ],
    ),
  );

  Widget _navRow(
    StudioTranslatePalette pal, {
    required Widget leading,
    required String title,
    String? subtitle,
    String? trailingText,
    VoidCallback? onTap,
    bool disabled = false,
  }) => InkWell(
    onTap: disabled ? null : onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: LayoutBuilder(
          builder: (context, bounds) => Row(
            children: [
              leading,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: disabled ? pal.sub : pal.ink,
                      ),
                    ),
                    if (subtitle != null && subtitle.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle,
                          style: TextStyle(fontSize: 12, color: pal.sub),
                        ),
                      ),
                  ],
                ),
              ),
              if (trailingText != null) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  // Reserve at most half the row for long translations. Short
                  // values hug the chevron and leave the rest for the subtitle.
                  constraints: BoxConstraints(maxWidth: bounds.maxWidth * 0.44),
                  child: Text(
                    trailingText,
                    textAlign: TextAlign.end,
                    style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
                      fontSize: 12.5,
                      color: disabled ? pal.sub : pal.brand,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: disabled ? pal.line : pal.sub,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    String? reason(CaptionDisplayFormat format) {
      final value = capabilities.disabledReasonFor(format);
      if (value == null) return null;
      final key = switch (value) {
        '当前引擎不支持双语对照' => '当前链路暂不支持双语对照',
        '当前引擎仅输出原文' => '当前仅输出原文',
        _ => value,
      };
      return ClientWords.of(context, key);
    }
    final disabledReason = !capabilities.supportsFormat(displayFormat)
        ? reason(displayFormat)
        : !capabilities.supportsSource
        ? reason(CaptionDisplayFormat.sourceOnly)
        : !capabilities.supportsTarget
        ? reason(CaptionDisplayFormat.targetOnly)
        : null;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!lateral)
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 35,
              height: 4,
              decoration: BoxDecoration(
                color: pal.line,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
          child: Row(
            children: [
              const StudioTranslateIcon(
                StudioTranslateGlyph.translateCaption,
                size: 20,
                active: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChatOptions64(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      ClientWords.of(context, '实时字幕与翻译'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.ink,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: enabled ? pal.soft : pal.bar,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        statusBadge,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: enabled ? pal.brand : pal.sub,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: ClientWords.of(context, '关闭'),
                onPressed: onClose,
                icon: Icon(Icons.close, color: pal.sub, size: 20),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (guardBanner != null) ...[
                  TranslateGuardBanner(
                    model: guardBanner!,
                    onAction: onGuardAction,
                  ),
                  const SizedBox(height: 10),
                ],
                // Card 1: Master switch & source
                _card(pal, [
                  SwitchListTile(
                    key: const ValueKey('translate-master-switch'),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 2,
                    ),
                    title: Text(
                      ClientWords.of(context, '实时翻译'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: pal.ink,
                      ),
                    ),
                    subtitle: Text(
                      enabled
                          ? ClientWords.of(context, '会话已开启 · 可控制字幕与聊天区附注')
                          : ClientWords.of(context, '默认关闭 · 零音频订阅、零外发与零模型负载'),
                      style: TextStyle(fontSize: 12, color: pal.sub),
                    ),
                    value: enabled,
                    onChanged: onToggleEnabled,
                  ),
                  _navRow(
                    pal,
                    leading: Icon(Icons.input, size: 20, color: pal.brand),
                    title: ClientWords.of(context, '输入来源'),
                    subtitle: enabled ? null : ClientWords.of(context, '开启实时翻译后生效'),
                    trailingText: ClientWords.of(context, inputOriginLabel(inputOrigin)),
                    onTap: onPickInputOrigin,
                  ),
                  _navRow(
                    pal,
                    leading: Icon(Icons.language, size: 20, color: pal.brand),
                    title: ClientWords.of(context, '目标语言'),
                    trailingText: targetLanguageLabel,
                    onTap: onPickTargetLanguage,
                  ),
                ]),
                const SizedBox(height: 10),
                // Card 2: Overlay display format, offset & position
                _card(pal, [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                ClientWords.of(context, '显示方式', role: 'caption'),
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: pal.ink,
                                ),
                              ),
                            ),
                            if (disabledReason != null)
                              Flexible(
                                child: Text(
                                  disabledReason,
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: pal.sub,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: pal.bar,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              for (final pair in const [
                                (CaptionDisplayFormat.bilingual, '双语'),
                                (CaptionDisplayFormat.targetOnly, '仅译文'),
                                (CaptionDisplayFormat.sourceOnly, '仅原文'),
                              ])
                                Expanded(
                                  child: _SegmentOption(
                                    key: ValueKey('format-${pair.$1.name}'),
                                    label: ClientWords.of(context, pair.$2),
                                    selected: displayFormat == pair.$1,
                                    enabled: capabilities.supportsFormat(
                                      pair.$1,
                                    ),
                                    tooltip:
                                        capabilities.supportsFormat(pair.$1)
                                        ? null
                                        : reason(pair.$1),
                                    onTap: () => onSelectFormat(pair.$1),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ClientWords.of(context, '字幕偏移'),
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      color: pal.ink,
                                    ),
                                  ),
                                  Text(
                                    ClientWords.of(context, '+0.1s 晚显示 · -0.1s 早显示（范围 -3.0s ~ +3.0s）'),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: pal.sub,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (offsetMs != 0)
                              TextButton(
                                onPressed: onResetOffset,
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(44, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                child: Text(ClientWords.of(context, '重置')),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            _StepPillButton(
                              key: const ValueKey('offset-minus'),
                              label: '-0.1s',
                              onPressed: offsetMs <= -3000
                                  ? null
                                  : () => onAdjustOffsetMs(-100),
                            ),
                            Expanded(
                              child: Center(
                                child: Text(
                                  formatOffsetSeconds(offsetMs, context: context),
                                  key: const ValueKey('offset-value'),
                                  style: StudioTranslatePalette
                                      .tabularFiguresStyle
                                      .copyWith(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: pal.brand,
                                      ),
                                ),
                              ),
                            ),
                            _StepPillButton(
                              key: const ValueKey('offset-plus'),
                              label: '+0.1s',
                              onPressed: offsetMs >= 3000
                                  ? null
                                  : () => onAdjustOffsetMs(100),
                            ),
                          ],
                        ),
                        if (isSpeechOffsetDomain && offsetMs < 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              ClientWords.of(context, '纯实时语音无法早于识别结果生成时刻显示'),
                              style: TextStyle(fontSize: 11.5, color: pal.warn),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _navRow(
                    pal,
                    leading: Icon(
                      Icons.open_with,
                      size: 20,
                      color: locked ? pal.sub : pal.brand,
                    ),
                    title: ClientWords.of(context, '调整字幕位置'),
                    subtitle: locked ? ClientWords.of(context, '请先解锁播放器画面后再调整') : ClientWords.of(context, '进入独占拖拽模式，分形态保存位置'),
                    trailingText: locked ? ClientWords.of(context, '已锁屏') : ClientWords.of(context, '进入调整'),
                    disabled: locked,
                    onTap: onEnterPositionEdit,
                  ),
                ]),
                const SizedBox(height: 10),
                // Card 3: Chat & SuperChat sidecar toggles
                _card(pal, [
                  SwitchListTile(
                    key: const ValueKey('translate-sc-switch'),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 2,
                    ),
                    title: Text(
                      ClientWords.of(context, '翻译醒目留言'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: pal.ink,
                      ),
                    ),
                    subtitle: Text(
                      ClientWords.of(context, '开启实时翻译后，优先翻译醒目留言'),
                      style: TextStyle(fontSize: 12, color: pal.sub),
                    ),
                    value: translateSuperChat,
                    onChanged: onToggleSuperChat,
                  ),
                  SwitchListTile(
                    key: const ValueKey('translate-chat-switch'),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 2,
                    ),
                    title: Text(
                      ClientWords.of(context, '翻译普通聊天'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: pal.ink,
                      ),
                    ),
                    subtitle: Text(
                      ClientWords.of(context, '仅翻译聊天区可见消息，不改变飘屏弹幕'),
                      style: TextStyle(fontSize: 12, color: pal.sub),
                    ),
                    value: translateChat,
                    onChanged: onToggleChat,
                  ),
                ]),
                const SizedBox(height: 10),
                // Card 4: Transcript, Glossary, Settings
                _card(pal, [
                  _navRow(
                    pal,
                    leading: const StudioTranslateIcon(
                      StudioTranslateGlyph.transcriptHistory,
                      size: 20,
                      active: true,
                    ),
                    title: ClientWords.of(context, '字幕记录'),
                    trailingText: ClientWords.of(context, '已记录 {count} 条', args: {'count': transcriptCount}),
                    onTap: onOpenTranscript,
                  ),
                  _navRow(
                    pal,
                    leading: const StudioTranslateIcon(
                      StudioTranslateGlyph.glossaryBook,
                      size: 20,
                      active: true,
                    ),
                    title: ClientWords.of(context, '术语表'),
                    trailingText: ClientWords.of(context, '本房生效 {count} 条', args: {'count': glossaryCount}),
                    onTap: onOpenGlossary,
                  ),
                  _navRow(
                    pal,
                    leading: Icon(
                      Icons.settings_outlined,
                      size: 20,
                      color: pal.brand,
                    ),
                    title: ClientWords.of(context, '实时字幕与翻译设置'),
                    subtitle: ClientWords.of(context, '引擎模式、服务商测速、离线模型与外观样式'),
                    onTap: onOpenSettings,
                  ),
                ]),
              ],
            ),
          ),
        ),
      ],
    );

    final radius = lateral
        ? const BorderRadius.horizontal(left: Radius.circular(18))
        : const BorderRadius.vertical(top: Radius.circular(24));

    return Material(
      color: pal.bg,
      shape: RoundedRectangleBorder(borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

class _SegmentOption extends StatelessWidget {
  const _SegmentOption({
    super.key,
    required this.label,
    required this.selected,
    required this.enabled,
    this.tooltip,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final String? tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final btn = Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: selected && enabled ? pal.soft : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected && enabled
                  ? FontWeight.w600
                  : FontWeight.w400,
              color: !enabled
                  ? pal.sub.withValues(alpha: 0.45)
                  : selected
                  ? pal.brand
                  : pal.dim,
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return btn;
    return Tooltip(message: tooltip!, child: btn);
  }
}

class _StepPillButton extends StatelessWidget {
  const _StepPillButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    return Material(
      color: pal.bar,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 64, minHeight: 44),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                label,
                style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: onPressed == null
                      ? pal.sub.withValues(alpha: 0.45)
                      : pal.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bounded Transcript drawer / side-pane (`<= 2,000` lines / `8 MiB`).
/// Clean header: `[←] 字幕记录 [搜索] [⋮]`, adaptive timestamp column measured
/// against `TextScaler` (never hardcoded `48px`), copy single line, clear,
/// export `.txt` / `.srt`, and jump-to-latest pill.
class TranscriptDrawerPanel extends StatefulWidget {
  const TranscriptDrawerPanel({
    super.key,
    required this.entries,
    required this.onBack,
    this.maxEntries = 2000,
    this.truncated = false,
    this.canExportTimelineSrt = false,
    this.offsetMs = 0,
    this.returnHint,
    this.onAdjustOffsetMs,
    this.onClear,
    this.onExportTxt,
    this.onExportSrt,
    this.onCopyLine,
  });

  final List<TranscriptEntryView> entries;
  final VoidCallback onBack;
  final int maxEntries;
  final bool truncated;
  final bool canExportTimelineSrt;
  final int offsetMs;
  final String? returnHint;
  final ValueChanged<int>? onAdjustOffsetMs;
  final VoidCallback? onClear;
  final VoidCallback? onExportTxt;
  final VoidCallback? onExportSrt;
  final ValueChanged<TranscriptEntryView>? onCopyLine;

  @override
  State<TranscriptDrawerPanel> createState() => _TranscriptDrawerPanelState();
}

class _TranscriptDrawerPanelState extends State<TranscriptDrawerPanel> {
  final ScrollController _scroll = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  bool _searching = false;
  String _query = '';
  bool _autoFollow = true;
  int _unreadWhileScrolled = 0;

  final ScrollController _searchScroll = ScrollController(keepScrollOffset: false);
  List<TranscriptEntryView>? _matches;
  bool _jumpQueued = false;
  bool _jumping = false;
  double _readingOffset = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _followLatest();
  }

  @override
  void didUpdateWidget(TranscriptDrawerPanel old) {
    super.didUpdateWidget(old);
    if (identical(old.entries, widget.entries)) return;
    _matches = null;
    if (widget.entries.isEmpty) {
      _autoFollow = true;
      _unreadWhileScrolled = 0;
      _readingOffset = 0;
      return;
    }
    if (_autoFollow && !_searching) {
      _followLatest();
      return;
    }
    final lastId = old.entries.lastOrNull?.id;
    if (widget.entries.last.id == lastId) return;
    final previous = lastId == null
        ? -1 : widget.entries.lastIndexWhere((e) => e.id == lastId);
    _unreadWhileScrolled = math.min(widget.entries.length,
        _unreadWhileScrolled + widget.entries.length - 1 - previous);
  }

  // The first layout of a variable-height list estimates its extent. Follow
  // corrected metrics too, but never pull the reader out of history/search.
  void _followLatest() {
    if (_jumpQueued || _searching || !_autoFollow) return;
    _jumpQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpQueued = false;
      if (!mounted || !_scroll.hasClients || _searching || !_autoFollow) return;
      final position = _scroll.position;
      if (!position.hasContentDimensions || position.isScrollingNotifier.value ||
          position.extentAfter < 0.5) return;
      _jumping = true;
      try {
        _scroll.jumpTo(position.maxScrollExtent);
      } finally {
        _jumping = false;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _toggleSearch() {
    final opening = !_searching;
    if (opening && _scroll.hasClients) _readingOffset = _scroll.offset;
    setState(() {
      _searching = opening;
      _searchController.clear();
      _query = '';
      _matches = null;
    });
    if (opening) return;
    if (_autoFollow) {
      _unreadWhileScrolled = 0;
      _followLatest();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _searching || !_scroll.hasClients || _autoFollow) return;
        final position = _scroll.position;
        _scroll.jumpTo(_readingOffset.clamp(0.0, position.maxScrollExtent).toDouble());
      });
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients || _jumping || _searching) return;
    final atBottom = _scroll.position.extentAfter <= 36;
    if (atBottom && (!_autoFollow || _unreadWhileScrolled > 0)) {
      setState(() {
        _autoFollow = true;
        _unreadWhileScrolled = 0;
      });
    } else if (!atBottom && _autoFollow) {
      setState(() => _autoFollow = false);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _searchScroll.dispose();
    _searchController.dispose();
    super.dispose();
  }

  double _measureTimestampWidth(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: '00:00:00', style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    try {
      painter.layout();
      return painter.width + 8.0;
    } finally {
      painter.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.entries
        : (_matches ??= widget.entries
              .where(
                (e) =>
                    e.sourceText.toLowerCase().contains(q) ||
                    (e.targetText?.toLowerCase().contains(q) ?? false),
              )
              .toList(growable: false));

    final timeStyle = StudioTranslatePalette.tabularFiguresStyle.copyWith(
      fontSize: 12,
      color: pal.sub,
    );
    final timeColWidth = _measureTimestampWidth(context, timeStyle);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
    final stackMeta = scale >= 1.45;

    return Material(
      color: pal.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean top bar: [←] 字幕记录 [搜索] [⋮]
          Container(
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: pal.line)),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: ClientWords.of(context, '返回'),
                  onPressed: widget.onBack,
                  icon: Icon(Icons.arrow_back, color: pal.ink, size: 20),
                ),
                Expanded(
                  child: _searching
                      ? TextField(
                          controller: _searchController,
                          autofocus: true,
                          onChanged: (v) {
                            if (_searchScroll.hasClients) _searchScroll.jumpTo(0);
                            setState(() {
                              _matches = null;
                              _query = v;
                            });
                          },
                          decoration: InputDecoration(
                            hintText: ClientWords.of(context, '搜索字幕记录'),
                            border: InputBorder.none,
                            isDense: true,
                            hintStyle: TextStyle(color: pal.sub, fontSize: 14),
                          ),
                          style: TextStyle(color: pal.ink, fontSize: 14),
                        )
                      : Text(
                          ClientWords.of(context, '字幕记录'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: pal.ink,
                          ),
                        ),
                ),
                IconButton(
                  tooltip: _searching ? ClientWords.of(context, '关闭搜索') : ClientWords.of(context, '搜索字幕记录'),
                  onPressed: _toggleSearch,
                  icon: Icon(
                    _searching ? Icons.close : Icons.search,
                    color: pal.ink,
                    size: 20,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: ClientWords.of(context, '更多操作'),
                  icon: Icon(Icons.more_vert, color: pal.ink, size: 20),
                  onSelected: (value) {
                    switch (value) {
                      case 'export_txt':
                        widget.onExportTxt?.call();
                      case 'export_srt':
                        widget.onExportSrt?.call();
                      case 'offset_minus':
                        widget.onAdjustOffsetMs?.call(-100);
                      case 'offset_plus':
                        widget.onAdjustOffsetMs?.call(100);
                      case 'clear':
                        widget.onClear?.call();
                    }
                  },
                  itemBuilder: (_) => [
                    if (widget.onExportTxt != null && widget.entries.isNotEmpty)
                      PopupMenuItem(
                        value: 'export_txt',
                        child: Text(ClientWords.of(context, '导出观看字幕记录 (.txt)')),
                      ),
                    if (widget.canExportTimelineSrt && widget.onExportSrt != null &&
                        widget.entries.isNotEmpty)
                      PopupMenuItem(
                        value: 'export_srt',
                        child: Text(ClientWords.of(context, '导出当前观看时间轴字幕 (.srt)')),
                      ),
                    PopupMenuItem(
                      enabled: false,
                      child: Text(
                        ClientWords.of(context, '录制成片双语字幕请前往「录制中心」生成'),
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                    if (widget.onAdjustOffsetMs != null) ...[
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'offset_minus',
                        child: Text(
                          "${ClientWords.of(context, '字幕偏移')} −0.1s · ${TranslateControlSheet.formatOffsetSeconds(widget.offsetMs, context: context)}",
                        ),
                      ),
                      PopupMenuItem(
                        value: 'offset_plus',
                        child: Text("${ClientWords.of(context, '字幕偏移')} +0.1s"),
                      ),
                    ],
                    if (widget.onClear != null && widget.entries.isNotEmpty) ...[
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'clear',
                        child: Text(ClientWords.of(context, '清空本房字幕记录')),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          // Status strip: return context + bounded cap
          Container(
            color: pal.bg,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.truncated
                        ? ClientWords.of(context, '仅保留最近 {limit} 条记录（≤ 8 MiB）', args: {'limit': widget.maxEntries})
                        : widget.returnHint ??
                              ClientWords.of(context, '按房间隔离 · 上限 {limit} 条', args: {'limit': widget.maxEntries}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: pal.sub),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${widget.entries.length} / ${widget.maxEntries}',
                  style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
                    fontSize: 11.5,
                    color: pal.sub,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                if (filtered.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        q.isEmpty ? ClientWords.of(context, '暂无已定稿字幕记录') : ClientWords.of(context, '未找到匹配的字幕记录'),
                        style: TextStyle(fontSize: 13.5, color: pal.sub),
                      ),
                    ),
                  )
                else
                  NotificationListener<ScrollMetricsNotification>(
                    onNotification: (_) {
                      _followLatest();
                      return false;
                    },
                    child: ListView.separated(
                      key: ValueKey(_searching),
                      controller: _searching ? _searchScroll : _scroll,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 56),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: pal.line.withValues(alpha: 0.65),
                      ),
                      itemBuilder: (ctx, i) {
                        final entry = filtered[i];
                        void copyEntry() {
                          final joined = [
                            if (entry.targetText != null &&
                                entry.targetText!.trim().isNotEmpty)
                              entry.targetText!.trim(),
                            if (entry.sourceText.trim().isNotEmpty)
                              entry.sourceText.trim(),
                          ].join('\n');
                          if (widget.onCopyLine != null) {
                            widget.onCopyLine!(entry);
                          } else {
                            Clipboard.setData(ClipboardData(text: joined));
                          }
                        }

                        final textBlock = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (entry.targetText != null &&
                                entry.targetText!.trim().isNotEmpty)
                              Text(
                                entry.targetText!,
                                style: TextStyle(
                                  fontSize: 14,
                                  height: 1.42,
                                  fontWeight: FontWeight.w500,
                                  color: pal.ink,
                                ),
                              ),
                            if (entry.sourceText.trim().isNotEmpty)
                              Padding(
                                padding: EdgeInsets.only(
                                  top: entry.targetText != null ? 2 : 0,
                                ),
                                child: Text(
                                  entry.sourceText,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.38,
                                    color: entry.targetText != null
                                        ? pal.sub
                                        : pal.ink,
                                  ),
                                ),
                              ),
                          ],
                        );

                        return InkWell(
                          onTap: copyEntry,
                          onLongPress: copyEntry,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 10,
                            ),
                            child: stackMeta
                                ? Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            entry.timestampLabel,
                                            style: timeStyle,
                                          ),
                                          const Spacer(),
                                          Icon(
                                            Icons.copy_outlined,
                                            size: 15,
                                            color: pal.sub,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      textBlock,
                                    ],
                                  )
                                : Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: math.max(52.0, timeColWidth),
                                        child: Padding(
                                          padding: const EdgeInsets.only(top: 2),
                                          child: Text(
                                            entry.timestampLabel,
                                            style: timeStyle,
                                          ),
                                        ),
                                      ),
                                      Expanded(child: textBlock),
                                      IconButton(
                                        tooltip: ClientWords.of(context, '复制单句'),
                                        constraints: const BoxConstraints(
                                          minWidth: 44,
                                          minHeight: 44,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: copyEntry,
                                        icon: Icon(
                                          Icons.copy_outlined,
                                          size: 16,
                                          color: pal.sub,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        );
                      },
                    ),
                  ),
                if (!_searching && !_autoFollow && filtered.isNotEmpty)
                  Positioned(
                    bottom: 12,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: FilledButton.tonalIcon(
                        onPressed: () {
                          setState(() {
                            _autoFollow = true;
                            _unreadWhileScrolled = 0;
                          });
                          _followLatest();
                        },
                        icon: const Icon(Icons.arrow_downward, size: 16),
                        label: Text(
                          _unreadWhileScrolled > 0
                              ? ClientWords.of(context, '回到最新 · 新增 {count} 条', args: {'count': _unreadWhileScrolled})
                              : ClientWords.of(context, '回到最新'),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
