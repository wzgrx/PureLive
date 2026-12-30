import 'package:material_ui/material_ui.dart';

import 'live_caption_overlay.dart';
import 'translation_tokens.dart';
import 'words.dart' show ClientWords;

/// Studio settings page for 「实时字幕与翻译」, adhering 1:1 to the
/// `#route.Backup--ipad` flat two-column aesthetic (`maxWidth: 1000`,
/// `pair = twoColumns && detailWidth >= 600`, `gap: 14`, `20px` Studio icons,
/// zero emojis, zero heavy shadows, `#101520` pure preview canvas with outside
/// 3-state progressive chips, and strict mode convergence).
class TranslationSettingsPanel extends StatefulWidget {
  const TranslationSettingsPanel({
    super.key,
    required this.onBack,
    required this.isAiEdition,
    this.headerActions,
    required this.mode,
    required this.targetLanguageLabel,
    required this.preferExistingSubtitles,
    required this.appearance,
    required this.silenceGate,
    required this.cloudProviderSummary,
    required this.maskedApiKey,
    required this.connectionSummary,
    required this.testingConnection,
    required this.usageSummary,
    required this.budgetLimitLabel,
    required this.glossaryRoomCount,
    required this.glossaryEntryCount,
    required this.offlineModels,
    required this.deviceRamGb,
    required this.hardwareAdmitted,
    this.hardwareAdmissionNote,
    this.thermalStatus,
    required this.estimatedRuntimeRamMb,
    required this.diskCommittedMb,
    required this.diskReservedTotalMb,
    required this.companionHosts,
    this.companionConnectedHost,
    this.showAppleTranslationOption = false,
    this.appleTranslationEnabled = false,
    this.showWindowsBridgeOption = false,
    this.windowsBridgeEnabled = false,
    this.twoColumns = true,
    this.guardBanner,
    this.onGuardAction,
    required this.onModeChanged,
    required this.onPickTargetLanguage,
    this.onPickSourceLanguage,
    this.sourceLanguageLabel = '自动检测',
    this.languageNotice,
    required this.onTogglePreferExistingSubtitles,
    this.onToggleAppleTranslation,
    this.onToggleWindowsBridge,
    required this.onConfigureCloudProvider,
    required this.onConfigureApiKeyAndEndpoint,
    required this.onTestConnection,
    required this.onConfigureBudget,
    this.onConfigureSessionBudget,
    this.sessionBudgetLabel = '未设置上限',
    required this.onAppearanceChanged,
    required this.onPickSilenceGate,
    required this.onOpenGlossary,
    required this.onOpenCompanionPairing,
    this.onLearnAiEdition,
    this.onModelPrimaryAction,
    this.onModelDelete,
    this.onClearOfflineCache,
  });

  final VoidCallback onBack;
  final bool isAiEdition;
  final List<Widget>? headerActions;
  final TranslationEngineMode mode;
  final String targetLanguageLabel;
  final bool preferExistingSubtitles;
  final CaptionAppearanceConfig appearance;
  final StudioSilenceGateLevel silenceGate;
  final String cloudProviderSummary;
  final String maskedApiKey;
  final String connectionSummary;
  final bool testingConnection;
  final String usageSummary;
  final String budgetLimitLabel;
  final int glossaryRoomCount;
  final int glossaryEntryCount;
  final List<OfflineModelItem> offlineModels;
  final int deviceRamGb;
  final bool hardwareAdmitted;
  final String? hardwareAdmissionNote;
  final String? thermalStatus;
  final double estimatedRuntimeRamMb;

  /// P2 fix: explicitly distinguish committed on-disk bytes vs total reserved
  /// (committed + active downloads / staging).
  final double diskCommittedMb;
  final double diskReservedTotalMb;

  final List<CompanionHostView> companionHosts;
  final String? companionConnectedHost;
  final bool showAppleTranslationOption;
  final bool appleTranslationEnabled;
  final bool showWindowsBridgeOption;
  final bool windowsBridgeEnabled;
  final bool twoColumns;
  final GuardBannerModel? guardBanner;
  final VoidCallback? onGuardAction;
  final ValueChanged<TranslationEngineMode> onModeChanged;
  final VoidCallback onPickTargetLanguage;
  final VoidCallback? onPickSourceLanguage;
  final String sourceLanguageLabel;
  final String? languageNotice;
  final ValueChanged<bool> onTogglePreferExistingSubtitles;
  final ValueChanged<bool>? onToggleAppleTranslation;
  final ValueChanged<bool>? onToggleWindowsBridge;
  final VoidCallback onConfigureCloudProvider;
  final VoidCallback onConfigureApiKeyAndEndpoint;
  final VoidCallback onTestConnection;
  final VoidCallback onConfigureBudget;
  final VoidCallback? onConfigureSessionBudget;
  final String sessionBudgetLabel;
  final ValueChanged<CaptionAppearanceConfig> onAppearanceChanged;
  final VoidCallback onPickSilenceGate;
  final VoidCallback onOpenGlossary;
  final VoidCallback onOpenCompanionPairing;
  final VoidCallback? onLearnAiEdition;
  final ValueChanged<OfflineModelItem>? onModelPrimaryAction;
  final ValueChanged<OfflineModelItem>? onModelDelete;
  final VoidCallback? onClearOfflineCache;

  @override
  State<TranslationSettingsPanel> createState() =>
      _TranslationSettingsPanelState();
}

class _TranslationSettingsPanelState extends State<TranslationSettingsPanel> {
  StudioCaptionPhase _previewPhase = StudioCaptionPhase.committed;

  // Keep the title and its action together in wide panes. At phone
  // widths or large type, give each its own line and full tap target.
  Widget _adaptiveRow(Widget body, Widget? action, {double minWidth = 340}) {
    if (action == null) return body;
    return LayoutBuilder(builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      if (constraints.maxWidth < minWidth * scale.clamp(1.0, 4.0)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body,
            const SizedBox(height: 4),
            Align(alignment: AlignmentDirectional.centerEnd, child: action),
          ],
        );
      }
      return Row(children: [
        Expanded(child: body),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: (constraints.maxWidth - 8) * .55),
          child: action,
        ),
      ]);
    });
  }

  Widget _heading(
    StudioTranslatePalette pal,
    String title, {
    String? trailing,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
    child: _adaptiveRow(
      Text(title, style: TextStyle(
        color: pal.brand, fontSize: 13, fontWeight: FontWeight.w600,
      )),
      trailing == null ? null : Text(trailing,
        style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
          fontSize: 12, color: pal.sub,
        ),
      ),
      minWidth: 320,
    ),
  );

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
              color: pal.line.withValues(alpha: 0.75),
            ),
          children[i],
        ],
      ],
    ),
  );

  Widget _row(
    StudioTranslatePalette pal, {
    required Widget leading,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 55),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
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
                      color: pal.ink,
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
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing,
            ] else if (onTap != null)
              Icon(Icons.chevron_right, size: 18, color: pal.sub),
          ],
        ),
      ),
    ),
  );

  void _showIsolationDetails(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    const categories = [
      ('API Key、Token、认证头', false),
      ('自定义服务地址与含凭据 URL', false),
      ('Companion 地址、配对密钥、TLS 指纹', false),
      ('离线模型权重、临时下载、旧版、本机路径', false),
      ('字幕记录、ASR 缓存、录播中间日志与 .partial', false),
      ('字幕外观样式、目标语言、偏移偏好', true),
      ('用户主动保存的术语表（含必要作用域）', true),
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('WebDAV 与局域网双向隔离规则'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '导出与恢复导入双向拦截：即使开启「敏感数据备份」，以下 5 类本机凭据与资产也永久禁止同步，且导入时自动过滤丢弃。',
                style: TextStyle(fontSize: 12.5, color: pal.dim, height: 1.45),
              ),
              const SizedBox(height: 12),
              for (final item in categories)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Icon(
                        item.$2 ? Icons.check_circle_outline : Icons.block,
                        size: 18,
                        color: item.$2 ? pal.brand : pal.red,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.$1,
                          style: TextStyle(fontSize: 13, color: pal.ink),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        item.$2 ? '允许同步' : '双向禁止',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: item.$2 ? pal.brand : pal.red,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Widget _previewSection(StudioTranslatePalette pal) {
    final app = widget.appearance;
    final sample = switch (_previewPhase) {
      StudioCaptionPhase.draft => const CaptionLineModel(
        utteranceId: 'preview-1',
        phase: StudioCaptionPhase.draft,
        sourceText: '오늘 방송에 와 주셔서…',
      ),
      StudioCaptionPhase.stabilized => const CaptionLineModel(
        utteranceId: 'preview-1',
        phase: StudioCaptionPhase.stabilized,
        sourceText: '오늘 방송에 와 주셔서 감사…',
        stablePrefixLength: 14,
        targetText: '感谢大家来看今天的直播……',
      ),
      StudioCaptionPhase.committed => const CaptionLineModel(
        utteranceId: 'preview-1',
        phase: StudioCaptionPhase.committed,
        sourceText: '오늘 방송에 와 주셔서 감사합니다!',
        targetText: '感谢大家来看今天的直播！',
      ),
    };

    final shadows = app.strokeEnabled
        ? const [
            Shadow(
              color: Color(0xD9000000),
              offset: Offset(0, 1),
              blurRadius: 2,
            ),
          ]
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Pure #101520 preview canvas — grows naturally with TextScaler, chips live OUTSIDE.
        Container(
          key: const ValueKey('translate-preview-canvas'),
          constraints: const BoxConstraints(minHeight: 128),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          decoration: BoxDecoration(
            color: pal.previewBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pal.line.withValues(alpha: 0.55)),
          ),
          alignment: Alignment.center,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF080C14)
                  .withValues(alpha: app.scrimOpacity.clamp(0.0, 0.96)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (sample.effectiveTarget != null &&
                    app.format != CaptionDisplayFormat.sourceOnly)
                  Text(
                    sample.effectiveTarget!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: app.targetFontSize,
                      height: 1.36,
                      fontWeight: sample.phase == StudioCaptionPhase.committed
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: sample.phase == StudioCaptionPhase.committed
                          ? pal.capTarget
                          : pal.capTarget.withValues(alpha: 0.9),
                      shadows: shadows,
                    ),
                  ),
                if (sample.effectiveTarget != null &&
                    app.format == CaptionDisplayFormat.bilingual)
                  const SizedBox(height: 3),
                if (app.format != CaptionDisplayFormat.targetOnly ||
                    sample.phase == StudioCaptionPhase.draft)
                  Text(
                    sample.sourceText,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: app.sourceFontSize,
                      height: 1.32,
                      color: sample.phase == StudioCaptionPhase.draft
                          ? pal.capDraft
                          : pal.capSource,
                      shadows: shadows,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Outside 3-state same-sentence progressive chips (minHeight >= 36px)
        Row(
          children: [
            for (final item in const [
              (StudioCaptionPhase.committed, '已定稿'),
              (StudioCaptionPhase.stabilized, '稳定预览'),
              (StudioCaptionPhase.draft, '草稿中'),
            ]) ...[
              if (item.$1 != StudioCaptionPhase.committed)
                const SizedBox(width: 8),
              Expanded(
                child: Material(
                  color: _previewPhase == item.$1 ? pal.soft : pal.bar,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    key: ValueKey('preview-chip-${item.$1.name}'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _previewPhase = item.$1),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Center(
                        child: Text(
                          item.$2,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _previewPhase == item.$1
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: _previewPhase == item.$1
                                ? pal.brand
                                : pal.dim,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '译文 ${app.targetFontSize.round()}sp · 原文 ${app.sourceFontSize.round()}sp · '
          '底衬 ${(app.scrimOpacity * 100).round()}% · ${app.strokeEnabled ? '描边开' : '描边关'}（本地静态样例）',
          style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
            fontSize: 12,
            color: pal.sub,
          ),
        ),
      ],
    );
  }

  Widget _modeAndInputSection(StudioTranslatePalette pal) {
    final modes = <(TranslationEngineMode, String)>[
      (TranslationEngineMode.cloudByok, '云端 BYOK'),
      (TranslationEngineMode.companion, '局域网翻译主机'),
      if (widget.isAiEdition) (TranslationEngineMode.localOffline, '本机离线'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          pal,
          '运行模式与输入策略',
          trailing: widget.isAiEdition ? 'PureLive AI' : '标准版 0 ONNX',
        ),
        _card(pal, [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: pal.bar,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  for (final pair in modes)
                    Expanded(
                      child: InkWell(
                        key: ValueKey('engine-mode-${pair.$1.name}'),
                        borderRadius: BorderRadius.circular(9),
                        onTap: () => widget.onModeChanged(pair.$1),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 44),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: widget.mode == pair.$1
                                ? pal.soft
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            pair.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: widget.mode == pair.$1
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: widget.mode == pair.$1
                                  ? pal.brand
                                  : pal.dim,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (!widget.isAiEdition && widget.onLearnAiEdition != null)
            _row(
              pal,
              leading: const StudioTranslateIcon(
                StudioTranslateGlyph.aiOffline,
                size: 20,
                active: true,
              ),
              title: '了解 PureLive AI 手机离线增强版',
              subtitle: '标准版不含 ONNX。端侧语音识别需要独立 AI 版及对应模型。',
              onTap: widget.onLearnAiEdition,
            ),
          if (widget.onPickSourceLanguage != null)
            _row(
              pal,
              leading: Icon(Icons.record_voice_over_outlined, size: 20, color: pal.brand),
              title: '源语言',
              subtitle: widget.sourceLanguageLabel,
              onTap: widget.onPickSourceLanguage,
            ),
          _row(
            pal,
            leading: Icon(Icons.language, size: 20, color: pal.brand),
            title: '默认目标语言',
            subtitle: widget.languageNotice == null
                ? widget.targetLanguageLabel
                : '${widget.targetLanguageLabel} · ${widget.languageNotice}',
            onTap: widget.onPickTargetLanguage,
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 2,
            ),
            secondary: const StudioTranslateIcon(
              StudioTranslateGlyph.translateCaption,
              size: 20,
              active: true,
            ),
            title: Text(
              '优先使用已有字幕',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: pal.ink,
              ),
            ),
            subtitle: Text(
              '存在外挂或原生字幕轨时直接文本翻译，不额外拉起语音识别',
              style: TextStyle(fontSize: 12, color: pal.sub),
            ),
            value: widget.preferExistingSubtitles,
            onChanged: widget.onTogglePreferExistingSubtitles,
          ),
          if (widget.showAppleTranslationOption &&
              widget.onToggleAppleTranslation != null)
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 2,
              ),
              title: Text(
                '使用系统 Apple Translation',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: pal.ink,
                ),
              ),
              subtitle: Text(
                'iOS 18+ 免费离线文本翻译（不消耗云端文本额度）',
                style: TextStyle(fontSize: 12, color: pal.sub),
              ),
              value: widget.appleTranslationEnabled,
              onChanged: widget.onToggleAppleTranslation,
            ),
          if (widget.showWindowsBridgeOption &&
              widget.onToggleWindowsBridge != null)
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 2,
              ),
              title: Text(
                '实验性：Windows 实时字幕桥接',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: pal.ink,
                ),
              ),
              subtitle: Text(
                '系统混音、无可靠媒体 PTS，严格禁止用于录播 .srt 导出',
                style: TextStyle(fontSize: 12, color: pal.sub),
              ),
              value: widget.windowsBridgeEnabled,
              onChanged: widget.onToggleWindowsBridge,
            ),
        ]),
      ],
    );
  }

  Widget _activeEngineLeftSection(StudioTranslatePalette pal) {
    switch (widget.mode) {
      case TranslationEngineMode.cloudByok:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(pal, '云端服务商与测速', trailing: '仅本机凭据库'),
            _card(pal, [
              _row(
                pal,
                leading: Icon(Icons.cloud_outlined, size: 20, color: pal.brand),
                title: '语音识别与文本翻译服务',
                subtitle: widget.cloudProviderSummary,
                onTap: widget.onConfigureCloudProvider,
              ),
              _row(
                pal,
                leading: Icon(Icons.key_outlined, size: 20, color: pal.brand),
                title: 'API 密钥与自定义地址',
                subtitle: '${widget.maskedApiKey} · 仅本机安全存储',
                onTap: widget.onConfigureApiKeyAndEndpoint,
              ),
              _row(
                pal,
                leading: Icon(Icons.speed_outlined, size: 20, color: pal.brand),
                title: '连接状态',
                subtitle: widget.connectionSummary,
                trailing: OutlinedButton(
                  key: const ValueKey('translate-test-connection'),
                  onPressed: widget.testingConnection
                      ? null
                      : widget.onTestConnection,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(76, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Text(widget.testingConnection ? '测速中…' : '测试连接'),
                ),
              ),
              _row(
                pal,
                leading: Icon(
                  Icons.verified_user_outlined,
                  size: 20,
                  color: pal.sub,
                ),
                title: 'API 密钥、自定义地址、离线模型与字幕缓存不随 WebDAV 与局域网同步',
                trailing: TextButton(
                  onPressed: () => _showIsolationDetails(context),
                  child: const Text('隔离详情'),
                ),
              ),
            ]),
          ],
        );
      case TranslationEngineMode.companion:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(pal, '局域网翻译主机 (Companion)', trailing: 'TLS + 配对码'),
            _card(pal, [
              _row(
                pal,
                leading: const StudioTranslateIcon(
                  StudioTranslateGlyph.companionLink,
                  size: 20,
                  active: true,
                ),
                title: widget.companionConnectedHost ?? '尚未连接局域网主机',
                subtitle: widget.companionConnectedHost != null
                    ? '已配置主机 · 可在此检查连接'
                    : '查找可用主机或输入主机地址和配对码',
                trailing: FilledButton.tonal(
                  onPressed: widget.onOpenCompanionPairing,
                  child: Text(
                    widget.companionConnectedHost != null ? '管理连接' : '去配对',
                  ),
                ),
              ),
              _row(
                pal,
                leading: Icon(
                  Icons.verified_user_outlined,
                  size: 20,
                  color: pal.sub,
                ),
                title: '主机地址、配对密钥与 TLS 指纹受双向备份隔离保护',
                trailing: TextButton(
                  onPressed: () => _showIsolationDetails(context),
                  child: const Text('隔离详情'),
                ),
              ),
            ]),
          ],
        );
      case TranslationEngineMode.localOffline:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(
              pal,
              '硬件准入与强制护栏（只读不可关闭）',
              trailing: widget.hardwareAdmitted
                  ? 'ARM64 · ${widget.deviceRamGb} GB 已通过'
                  : widget.deviceRamGb > 0
                      ? '${widget.deviceRamGb} GB · 未通过'
                      : '内存待确认',
            ),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: widget.hardwareAdmitted ? pal.warnSoft : pal.redSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: (widget.hardwareAdmitted ? pal.warn : pal.red)
                      .withValues(alpha: 0.28),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 20,
                        color: widget.hardwareAdmitted ? pal.warn : pal.red,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.hardwareAdmitted
                              ? (widget.thermalStatus ?? '性能与温控护栏已启用')
                              : (widget.hardwareAdmissionNote ?? '设备尚未通过离线检查'),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: widget.hardwareAdmitted ? pal.warn : pal.red,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.hardwareAdmitted
                        ? '整条端侧管线共享上限 ≤ 2 线程 · AI 增量内存目标 ≤ 400 MB（> 500 MB 强制降级）· RTF > 0.7 持续 30s 停预览 · 严重温控立即保护 · 离线故障绝不自动切回付费云端。'
                        : '本机推理与模型下载需要 ARM64、至少 6 GB 内存和播放器实际硬解记录。仍可手动选择云端或局域网主机。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: pal.dim,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
    }
  }

  Widget _appearanceSection(StudioTranslatePalette pal) {
    final app = widget.appearance;
    void applyPreset(CaptionPreset preset) {
      final updated = switch (preset) {
        CaptionPreset.clean => app.copyWith(
          preset: preset,
          targetFontSize: 15,
          sourceFontSize: 12,
          scrimOpacity: 0.56,
          strokeEnabled: true,
        ),
        CaptionPreset.cinema => app.copyWith(
          preset: preset,
          targetFontSize: 17,
          sourceFontSize: 13,
          scrimOpacity: 0.78,
          strokeEnabled: true,
        ),
        CaptionPreset.highContrast => app.copyWith(
          preset: preset,
          targetFontSize: 18,
          sourceFontSize: 13,
          scrimOpacity: 0.90,
          strokeEnabled: true,
        ),
        CaptionPreset.standard => app.copyWith(
          preset: preset,
          targetFontSize: 15,
          sourceFontSize: 12,
          scrimOpacity: 0.74,
          strokeEnabled: true,
        ),
      };
      widget.onAppearanceChanged(updated);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(pal, '字幕外观与静音门控'),
        _card(pal, [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '外观预设',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: pal.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final p in const [
                      (CaptionPreset.clean, '清爽'),
                      (CaptionPreset.cinema, '影院'),
                      (CaptionPreset.highContrast, '高对比'),
                      (CaptionPreset.standard, '默认'),
                    ])
                      ChoiceChip(
                        label: Text(p.$2),
                        selected: app.preset == p.$1,
                        onSelected: (_) => applyPreset(p.$1),
                      ),
                  ],
                ),
              ],
            ),
          ),
          _sliderRow(
            pal,
            title: '译文字号',
            valueLabel: '${app.targetFontSize.toStringAsFixed(1)} sp',
            value: app.targetFontSize.clamp(12.0, 28.0),
            min: 12.0,
            max: 28.0,
            divisions: 32,
            onChanged: (v) =>
                widget.onAppearanceChanged(app.copyWith(targetFontSize: v)),
          ),
          _sliderRow(
            pal,
            title: '原文字号',
            valueLabel: '${app.sourceFontSize.toStringAsFixed(1)} sp',
            value: app.sourceFontSize.clamp(10.0, 22.0),
            min: 10.0,
            max: 22.0,
            divisions: 24,
            onChanged: (v) =>
                widget.onAppearanceChanged(app.copyWith(sourceFontSize: v)),
          ),
          _sliderRow(
            pal,
            title: '底衬不透明度',
            valueLabel: '${(app.scrimOpacity * 100).round()}%',
            value: app.scrimOpacity.clamp(0.0, 0.95),
            min: 0.0,
            max: 0.95,
            divisions: 19,
            onChanged: (v) =>
                widget.onAppearanceChanged(app.copyWith(scrimOpacity: v)),
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 14),
            title: Text('文字描边', style: TextStyle(fontSize: 14, color: pal.ink)),
            value: app.strokeEnabled,
            onChanged: (v) =>
                widget.onAppearanceChanged(app.copyWith(strokeEnabled: v)),
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 14),
            title: Text(
              '宽屏优先下方黑边区',
              style: TextStyle(fontSize: 14, color: pal.ink),
            ),
            value: app.preferLetterboxBottom,
            onChanged: (v) => widget.onAppearanceChanged(
              app.copyWith(preferLetterboxBottom: v),
            ),
          ),
          _row(
            pal,
            leading: Icon(Icons.graphic_eq, size: 20, color: pal.brand),
            title: '静音幻觉门控',
            subtitle: widget.silenceGate == StudioSilenceGateLevel.strictMusic
                ? '严格 · 适合歌回与纯音乐直播'
                : '标准 · 四层能量/VAD/置信度/异常文本过滤',
            onTap: widget.onPickSilenceGate,
          ),
        ]),
      ],
    );
  }

  Widget _sliderRow(
    StudioTranslatePalette pal, {
    required String title,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontSize: 14, color: pal.ink),
              ),
            ),
            Text(
              valueLabel,
              style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: pal.brand,
              ),
            ),
          ],
        ),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    ),
  );

  Widget _modeResourceRightSection(StudioTranslatePalette pal) {
    switch (widget.mode) {
      case TranslationEngineMode.cloudByok:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(pal, ClientWords.of(context, '用量与预算'),
                trailing: ClientWords.of(context, '达到上限后暂停')),
            _card(pal, [
              _row(
                pal,
                leading: Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 20,
                  color: pal.brand,
                ),
                title: ClientWords.of(context, '今日估算用量'),
                subtitle: widget.usageSummary,
              ),
              _row(
                pal,
                leading: Icon(
                  Icons.shield_outlined,
                  size: 20,
                  color: pal.brand,
                ),
                title: ClientWords.of(context, '每日预算上限'),
                subtitle: '${widget.budgetLimitLabel} · ${ClientWords.of(context, '直播与录播共用')}',
                onTap: widget.onConfigureBudget,
              ),
              if (widget.onConfigureSessionBudget != null)
                _row(
                  pal,
                  leading: Icon(Icons.timer_outlined, size: 20, color: pal.brand),
                  title: ClientWords.of(context, '单次直播会话上限'),
                  subtitle: '${widget.sessionBudgetLabel} · ${ClientWords.of(context, '不含录播')}',
                  onTap: widget.onConfigureSessionBudget,
                ),
            ]),
          ],
        );
      case TranslationEngineMode.companion:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(
              pal,
              '远端主机能力',
              trailing: '${widget.companionHosts.length} 台候选',
            ),
            _card(pal, [
              if (widget.companionHosts.isEmpty)
                _row(
                  pal,
                  leading: const StudioTranslateIcon(
                    StudioTranslateGlyph.companionLink,
                    size: 20,
                  ),
                  title: '暂未发现局域网翻译主机',
                  subtitle: '进入配对页后点击扫描，查看候选主机',
                  onTap: widget.onOpenCompanionPairing,
                )
              else
                for (final host in widget.companionHosts)
                  _row(
                    pal,
                    leading: const StudioTranslateIcon(
                      StudioTranslateGlyph.companionLink,
                      size: 20,
                      active: true,
                    ),
                    title: host.name,
                    subtitle: host.details,
                    trailing: Text(
                      host.connected || host.configured ? '管理连接' : '去配对',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: host.connected ? pal.brand : pal.sub,
                      ),
                    ),
                    onTap: widget.onOpenCompanionPairing,
                  ),
            ]),
          ],
        );
      case TranslationEngineMode.localOffline:
        final readyCount = widget.offlineModels
            .where((m) => m.phase == OfflineModelPhase.ready)
            .length;
        final committedFrac = widget.diskReservedTotalMb <= 0
            ? 0.0
            : (widget.diskCommittedMb / widget.diskReservedTotalMb).clamp(
                0.0,
                1.0,
              );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(
              pal,
              '离线模型包（Cat 1–4 · Silero VAD v6.3 + X-ASR + Hy-MT3）',
              trailing: ClientWords.of(context, '{count} 项 · 已安装 {ready} 项',
                  args: {'count': widget.offlineModels.length, 'ready': readyCount}),
            ),
            // P2-corrected storage bar distinguishing 「已落盘」 vs 「预留总计」
            _card(pal, [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _adaptiveRow(
                      Text(
                        ClientWords.of(context, '已落盘 {used} MB / 预留总计 {total} MB',
                            args: {'used': widget.diskCommittedMb.round(),
                              'total': widget.diskReservedTotalMb.round()}),
                        key: const ValueKey('offline-storage-summary'),
                        style: StudioTranslatePalette.tabularFiguresStyle
                            .copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: pal.ink,
                            ),
                      ),
                      widget.onClearOfflineCache == null ? null : TextButton(
                        onPressed: () => _confirmModelRemoval(),
                        child: Text(ClientWords.of(context, '清理临时缓存')),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Stack(
                        children: [
                          Container(height: 6, color: pal.bar),
                          FractionallySizedBox(
                            widthFactor: committedFrac,
                            child: Container(height: 6, color: pal.brand),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '预计运行内存 ${widget.estimatedRuntimeRamMb.round()} / 400 MB · 清理缓存保留已安装模型 · 离线模型不随 WebDAV 同步',
                      style: StudioTranslatePalette.tabularFiguresStyle
                          .copyWith(fontSize: 11.5, color: pal.sub),
                    ),
                  ],
                ),
              ),
              for (final model in widget.offlineModels)
                _offlineModelRow(pal, model),
            ]),
          ],
        );
    }
  }

  Future<void> _confirmModelRemoval([OfflineModelItem? model]) async {
    final clear = model == null;
    final title = clear ? '清理临时缓存' : '删除离线模型';
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(ClientWords.of(ctx, title)),
        content: Text(model == null
            ? ClientWords.of(ctx, '将移除未完成的下载，保留已安装模型和进行中的任务。')
            : model.title),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ClientWords.of(ctx, '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ClientWords.of(ctx, clear ? '清除' : '删除')),
          ),
        ],
      ),
    );
    if (approved != true || !mounted || ModalRoute.isCurrentOf(context) != true ||
        widget.mode != TranslationEngineMode.localOffline) return;
    if (model == null) {
      widget.onClearOfflineCache?.call();
      return;
    }
    // Recording or live inference may start while the dialog is open.
    for (final current in widget.offlineModels) {
      if (current.id != model.id || current.phase != OfflineModelPhase.ready ||
          current.inActiveUse || current.metadataNote != model.metadataNote) continue;
      widget.onModelDelete?.call(current);
      return;
    }
  }

  Widget _offlineModelRow(StudioTranslatePalette pal, OfflineModelItem model) {
    final waiting = model.phase == OfflineModelPhase.waitingForResource;
    final blockedByHardware = !widget.hardwareAdmitted && !waiting &&
        model.phase != OfflineModelPhase.downloading;
    final unpublished = !model.downloadAvailable && model.phase != OfflineModelPhase.ready;
    final progressLabel = ClientWords.of(context, switch (model.phase) {
      OfflineModelPhase.paused => '已暂停',
      OfflineModelPhase.failed => '已下载',
      _ => '下载中',
    });
    final actionLabel = unpublished ? '待提供' : switch (model.phase) {
      OfflineModelPhase.notInstalled => '下载',
      OfflineModelPhase.downloading => '暂停',
      OfflineModelPhase.paused => '继续下载',
      OfflineModelPhase.verifying => '校验中…',
      OfflineModelPhase.waitingForResource => '取消下载',
      OfflineModelPhase.loadingTest => '试加载中',
      OfflineModelPhase.ready => model.inActiveUse ? '使用中' : '已安装',
      OfflineModelPhase.updating => '更新中',
      OfflineModelPhase.failed => '重试',
    };
    final busy =
        model.phase == OfflineModelPhase.verifying ||
        model.phase == OfflineModelPhase.loadingTest ||
        model.phase == OfflineModelPhase.updating;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _adaptiveRow(
            Row(
              children: [
                StudioTranslateIcon(
                  StudioTranslateGlyph.aiOffline,
                  size: 20,
                  active: model.phase == OfflineModelPhase.ready,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        model.title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: pal.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${model.subtitle} · ${model.diskSizeMb.round()} MB 磁盘 · 估算 ~${model.ramEstimateMb.round()} MB 内存 · ${model.metadataNote}',
                        style: StudioTranslatePalette.tabularFiguresStyle
                            .copyWith(fontSize: 12, color: pal.sub),
                      ),
                      if (waiting)
                        Text(ClientWords.of(context, '排队中'),
                            style: TextStyle(fontSize: 12, color: pal.brand)),
                      if (model.errorReason != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            ClientWords.of(context, model.errorReason!),
                            style: TextStyle(fontSize: 11.5, color: pal.red),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            model.phase == OfflineModelPhase.ready
                ? Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: pal.soft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        ClientWords.of(context, actionLabel),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: pal.brand,
                        ),
                      ),
                    ),
                    if (widget.onModelDelete != null)
                      IconButton(
                        tooltip: ClientWords.of(context, model.inActiveUse ? '使用中' : '删除离线模型'),
                        onPressed: model.inActiveUse
                            ? null
                            : () => _confirmModelRemoval(model),
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: model.inActiveUse ? pal.line : pal.sub,
                        ),
                      ),
                  ],
                )
                : FilledButton.tonal(
                  onPressed: (unpublished || blockedByHardware || busy ||
                      widget.onModelPrimaryAction == null)
                      ? null
                      : () => widget.onModelPrimaryAction?.call(model),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(64, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Text(ClientWords.of(context, actionLabel)),
                ),
          ),
          if (model.phase == OfflineModelPhase.downloading ||
              model.phase == OfflineModelPhase.paused ||
              (model.phase == OfflineModelPhase.failed && model.downloadedMb > 0)) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: model.progress.clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: pal.line,
                color: pal.brand,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$progressLabel ${(model.progress * 100).round()}% · ${model.downloadedMb.toStringAsFixed(1)} / ${model.diskSizeMb.round()} MB',
              style: StudioTranslatePalette.tabularFiguresStyle.copyWith(
                fontSize: 11.5,
                color: pal.sub,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _glossarySection(StudioTranslatePalette pal) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(pal, '词典与术语'),
      _card(pal, [
        _row(
          pal,
          leading: const StudioTranslateIcon(
            StudioTranslateGlyph.glossaryBook,
            size: 20,
            active: true,
          ),
          title: '分房间术语表',
          subtitle:
              '已配置 ${widget.glossaryRoomCount} 个房间 · ${widget.glossaryEntryCount} 条词条 · 房间 > 主播 > 全局',
          onTap: widget.onOpenGlossary,
        ),
      ]),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final leftColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.guardBanner != null) ...[
          TranslateGuardBanner(
            model: widget.guardBanner!,
            onAction: widget.onGuardAction,
          ),
          const SizedBox(height: 10),
        ],
        _previewSection(pal),
        _modeAndInputSection(pal),
        _activeEngineLeftSection(pal),
      ],
    );

    final rightColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _appearanceSection(pal),
        _modeResourceRightSection(pal),
        _glossarySection(pal),
      ],
    );

    return Scaffold(
      backgroundColor: pal.bg,
      appBar: AppBar(
        backgroundColor: pal.canvas,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          tooltip: '返回',
          onPressed: widget.onBack,
          icon: Icon(Icons.arrow_back, color: pal.ink),
        ),
        actions: widget.headerActions,
        title: Row(
          children: [
            Flexible(
              child: Text(
                '实时字幕与翻译',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: pal.ink,
                ),
              ),
            ),
            if (widget.headerActions == null || MediaQuery.sizeOf(context).width >= 480) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: pal.soft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  widget.isAiEdition ? 'PureLive AI' : 'Standard',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: pal.brand,
                  ),
                ),
              ),
            ],
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: pal.line),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
          final pair =
              widget.twoColumns &&
              constraints.maxWidth >= 600.0 &&
              textScale < 1.5;
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: pair ? 20 : 14,
                  vertical: 14,
                ),
                child: pair
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: leftColumn),
                          const SizedBox(width: 14),
                          Expanded(child: rightColumn),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          leftColumn,
                          const SizedBox(height: 8),
                          rightColumn,
                        ],
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// LAN Companion pairing panel shared across phone, desktop, and Android TV.
class CompanionPairingPanel extends StatefulWidget {
  const CompanionPairingPanel({
    super.key,
    required this.hosts,
    required this.initialEndpoint,
    required this.pairingCode,
    this.qrWidget,
    this.onReceiveEndpoint,
    this.onScanPairing,
    this.scanning = false,
    this.handshaking = false,
    this.handshakeResult,
    this.television = false,
    required this.onScan,
    required this.onConnectHost,
    required this.onManualHandshake,
    required this.onBack,
  });

  final List<CompanionHostView> hosts;
  final String initialEndpoint;
  final String pairingCode;
  final Widget? qrWidget;
  final Future<String?> Function()? onReceiveEndpoint;
  final Future<String?> Function()? onScanPairing;
  final bool scanning;
  final bool handshaking;
  final String? handshakeResult;
  final bool television;
  final VoidCallback onScan;
  final ValueChanged<CompanionHostView> onConnectHost;
  final void Function(String endpoint, String code) onManualHandshake;
  final VoidCallback onBack;

  @override
  State<CompanionPairingPanel> createState() => _CompanionPairingPanelState();
}

class _CompanionPairingPanelState extends State<CompanionPairingPanel> {
  late final TextEditingController _endpoint = TextEditingController(
    text: widget.initialEndpoint,
  );
  final _code = TextEditingController();
  final _codeFocus = FocusNode(debugLabel: '主机配对码');
  bool _receiving = false;
  bool get _busy => widget.handshaking || widget.scanning || _receiving;

  void _selectEndpoint(String endpoint) {
    if (_endpoint.text.trim() != endpoint) _code.clear();
    _endpoint.text = endpoint;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_busy && ModalRoute.isCurrentOf(context) == true) {
        _codeFocus.requestFocus();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _scanPairing() async {
    if (_busy || widget.onScanPairing == null) return;
    _code.clear();
    setState(() => _receiving = true);
    try {
      final raw = await widget.onScanPairing!();
      if (!mounted || raw == null || ModalRoute.isCurrentOf(context) != true) return;
      final grant = Uri.tryParse(raw);
      final address = grant?.queryParameters['endpoint'];
      final uri = address == null ? null : Uri.tryParse(address);
      if (grant == null || grant.scheme != 'purelive-companion' || grant.host != 'pair' ||
          grant.userInfo.isNotEmpty || grant.hasPort || grant.path.isNotEmpty ||
          grant.queryParametersAll.length != 1 ||
          grant.queryParametersAll['endpoint']?.length != 1 ||
          !RegExp(r'^qr1_[A-Za-z0-9_-]{32}$').hasMatch(grant.fragment) ||
          uri == null || uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
          uri.hasQuery || uri.hasFragment || uri.path.isNotEmpty ||
          uri.port < 1 || uri.port > 65535) {
        throw const FormatException();
      }
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('连接翻译主机？'),
          content: SingleChildScrollView(child: Text(
            '请与主机终端显示的地址核对。\n\n${uri.authority}\n\n'
            '确认后使用本次扫码授权。启用主机翻译时，所选音频和文字将在这台主机处理。',
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('验证并连接')),
          ],
        ),
      );
      if (confirm != true || !mounted || ModalRoute.isCurrentOf(context) != true) return;
      _endpoint.text = uri.toString();
      widget.onManualHandshake(uri.toString(), grant.fragment);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请扫描翻译主机终端显示的配对二维码，或手动输入地址和配对码')),
        );
      }
    } finally {
      if (mounted) setState(() => _receiving = false);
    }
  }

  Future<void> _receiveEndpoint() async {
    if (_busy || widget.onReceiveEndpoint == null) return;
    setState(() => _receiving = true);
    try {
      final endpoint = (await widget.onReceiveEndpoint!())?.trim();
      if (!mounted || endpoint == null || endpoint.isEmpty) return;
      final uri = Uri.tryParse(endpoint);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
          uri.userInfo.isNotEmpty || uri.hasFragment || uri.hasQuery) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请只发送 HTTPS 主机地址，配对码在本机输入')),
        );
        return;
      }
      _selectEndpoint(uri.toString());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('手机输入未完成，请重试或手动填写主机地址')),
        );
      }
    } finally {
      if (mounted) setState(() => _receiving = false);
    }
  }

  void _submit() {
    if (_busy) return;
    final code = _code.text.trim();
    if (_endpoint.text.trim().isEmpty || code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写主机地址和主机提供的配对码')),
      );
      return;
    }
    _code.clear();
    widget.onManualHandshake(_endpoint.text.trim(), code);
  }

  @override
  void dispose() {
    _endpoint.dispose();
    _codeFocus.dispose();
    _code.dispose();
    super.dispose();
  }

  Widget _candidate(CompanionHostView host) {
    final saved = host.connected || host.configured;
    final action = FilledButton.tonal(
      onPressed: _busy ? null : () {
        if (saved) {
          widget.onConnectHost(host);
        } else {
          _selectEndpoint(host.endpoint);
        }
      },
      child: Text(saved ? '检查连接' : '填写地址'),
    );
    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(host.name, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 3),
        Text(host.details, style: StudioTranslatePalette.tabularFiguresStyle),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: LayoutBuilder(builder: (context, bounds) {
        final stacked = bounds.maxWidth < 420 ||
            MediaQuery.textScalerOf(context).scale(14) > 18;
        return Row(
          crossAxisAlignment: stacked ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            Padding(
              padding: EdgeInsets.only(top: stacked ? 2 : 0),
              child: StudioTranslateIcon(
                StudioTranslateGlyph.companionLink, size: 20, active: host.connected,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      description,
                      const SizedBox(height: 8),
                      Align(alignment: AlignmentDirectional.centerEnd, child: action),
                    ],
                  )
                : description),
            if (!stacked) ...[const SizedBox(width: 12), action],
          ],
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(
      context,
      television: widget.television,
    );
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: AppBar(
        backgroundColor: pal.canvas,
        leading: IconButton(
          tooltip: '返回',
          onPressed: widget.onBack,
          icon: Icon(Icons.arrow_back, color: pal.ink),
        ),
        title: Text(
          '连接局域网翻译主机',
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(color: pal.ink, fontWeight: FontWeight.w600),
        ),
        actions: [
          TextButton.icon(
            onPressed: _busy ? null : widget.onScan,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(widget.scanning ? '扫描中…' : '扫描'),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: pal.soft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 18,
                        color: pal.brand,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '扫描只查找主动发布服务的主机。请在主机上启用局域网配对和 TLS，并在输入配对码前核对地址。',
                          style: TextStyle(
                            fontSize: 12,
                            color: pal.dim,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '候选主机（${widget.hosts.length} 台）',
                  style: TextStyle(
                    color: pal.brand,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Material(
                  color: pal.canvas,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: pal.line.withValues(alpha: 0.6)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: widget.hosts.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            widget.scanning ? '正在查找局域网内的翻译主机…' :
                                '点击右上角「扫描」查找主机，或在下方手动填写地址。',
                            style: TextStyle(fontSize: 13, color: pal.sub),
                          ),
                        )
                      : Column(
                          children: [
                            for (int i = 0; i < widget.hosts.length; i++) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  indent: 14,
                                  endIndent: 14,
                                  color: pal.line,
                                ),
                              _candidate(widget.hosts[i]),
                            ],
                          ],
                        ),
                ),
                const SizedBox(height: 16),
                if (widget.onScanPairing != null) ...[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('扫描主机配对码'),
                    onPressed: _busy ? null : _scanPairing,
                  ),
                  const SizedBox(height: 6),
                  Text('请扫描主机终端上的二维码，核对地址后确认连接。',
                      style: TextStyle(fontSize: 13, color: pal.sub)),
                  const SizedBox(height: 16),
                ],
                if (widget.onReceiveEndpoint != null) ...[
                  OutlinedButton.icon(
                    autofocus: widget.television,
                    icon: const Icon(Icons.qr_code),
                    label: const Text('扫码输入主机地址'),
                    onPressed: _busy ? null : _receiveEndpoint,
                  ),
                  const SizedBox(height: 6),
                  Text('手机只发送主机地址。请在本机核对地址，再输入主机提供的配对码。',
                      style: TextStyle(fontSize: 13, color: pal.sub)),
                  const SizedBox(height: 16),
                ],
                if (widget.qrWidget != null && widget.pairingCode.isNotEmpty) ...[
                  Text(
                    '扫码配对',
                    style: TextStyle(
                      color: pal.brand,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Material(
                    color: pal.canvas,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: pal.line.withValues(alpha: 0.6)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            width: widget.television ? 220 : 140,
                            height: widget.television ? 220 : 140,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: pal.line),
                            ),
                            child: widget.qrWidget,
                          ),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '6 位一次性配对码',
                                  style: TextStyle(fontSize: 12, color: pal.sub),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.pairingCode,
                                  style: StudioTranslatePalette
                                      .tabularFiguresStyle
                                      .copyWith(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 3,
                                        color: pal.brand,
                                      ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '配对地址、Token 与 TLS 证书指纹仅存本机，受双向备份隔离保护。',
                                  style: TextStyle(fontSize: 12, color: pal.sub),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Text(
                  '手动连接与协议握手',
                  style: TextStyle(
                    color: pal.brand,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Material(
                  color: pal.canvas,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: pal.line.withValues(alpha: 0.6)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _endpoint,
                          enabled: !_busy,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => _code.clear(),
                          onSubmitted: (_) => _codeFocus.requestFocus(),
                          decoration: const InputDecoration(
                            labelText: '主机地址 (HTTPS)',
                            hintText: 'https://192.168.1.24:18765',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _code,
                          focusNode: _codeFocus,
                          enabled: !_busy,
                          obscureText: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submit(),
                          decoration: const InputDecoration(
                            labelText: '主机配对码',
                            helperText: '输入主机显示的 6 位一次性配对码。旧版长期凭据请加 token: 前缀。',
                            helperMaxLines: 4,
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: _busy ? null : _submit,
                          child: Text(widget.handshaking ? '正在连接…' : '验证并连接'),
                        ),
                        if (widget.handshakeResult != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            widget.handshakeResult!,
                            style: TextStyle(fontSize: 12, color: pal.brand),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          '握手校验 /v1/health · /v1/capabilities · /v1/models',
                          style: TextStyle(fontSize: 11.5, color: pal.sub),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Glossary management screen enforcing scope precedence
/// `当前平台房间 > 主播级 > 全局` with strict language-pair binding.
class GlossaryManagerPanel extends StatefulWidget {
  const GlossaryManagerPanel({
    super.key,
    required this.entries,
    required this.onBack,
    required this.onAddEntry,
    required this.onDeleteEntry,
    this.onImportJson,
    this.onExportJson,
    this.currentRoomLabel,
  });

  final List<GlossaryItemView> entries;
  final VoidCallback onBack;
  final VoidCallback onAddEntry;
  final ValueChanged<GlossaryItemView> onDeleteEntry;
  final VoidCallback? onImportJson;
  final VoidCallback? onExportJson;
  final String? currentRoomLabel;

  @override
  State<GlossaryManagerPanel> createState() => _GlossaryManagerPanelState();
}

class _GlossaryManagerPanelState extends State<GlossaryManagerPanel> {
  GlossaryScopeView? _scopeFilter;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final roomCount = widget.entries
        .where((e) => e.scope == GlossaryScopeView.room)
        .length;
    final streamerCount = widget.entries
        .where((e) => e.scope == GlossaryScopeView.streamer)
        .length;
    final globalCount = widget.entries
        .where((e) => e.scope == GlossaryScopeView.global)
        .length;

    final q = _query.trim().toLowerCase();
    final filtered = widget.entries
        .where((e) {
          if (_scopeFilter != null && e.scope != _scopeFilter) return false;
          if (q.isEmpty) return true;
          return e.sourceTerm.toLowerCase().contains(q) ||
              e.targetTerm.toLowerCase().contains(q) ||
              e.languagePairLabel.toLowerCase().contains(q);
        })
        .toList(growable: false);

    String scopeLabel(GlossaryScopeView s) => switch (s) {
      GlossaryScopeView.room => '当前房间',
      GlossaryScopeView.streamer => '主播级',
      GlossaryScopeView.global => '全局',
    };

    return Scaffold(
      backgroundColor: pal.bg,
      appBar: AppBar(
        backgroundColor: pal.canvas,
        leading: IconButton(
          tooltip: '返回',
          onPressed: widget.onBack,
          icon: Icon(Icons.arrow_back, color: pal.ink),
        ),
        title: Text(
          '术语表管理',
          style: TextStyle(color: pal.ink, fontWeight: FontWeight.w600),
        ),
        actions: [
          FilledButton.tonalIcon(
            onPressed: widget.onAddEntry,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('新增词条'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: Text('全部 (${widget.entries.length})'),
                            selected: _scopeFilter == null,
                            onSelected: (_) =>
                                setState(() => _scopeFilter = null),
                          ),
                          ChoiceChip(
                            label: Text('当前房间 ($roomCount)'),
                            selected: _scopeFilter == GlossaryScopeView.room,
                            onSelected: (_) => setState(
                              () => _scopeFilter = GlossaryScopeView.room,
                            ),
                          ),
                          ChoiceChip(
                            label: Text('主播级 ($streamerCount)'),
                            selected:
                                _scopeFilter == GlossaryScopeView.streamer,
                            onSelected: (_) => setState(
                              () => _scopeFilter = GlossaryScopeView.streamer,
                            ),
                          ),
                          ChoiceChip(
                            label: Text('全局 ($globalCount)'),
                            selected: _scopeFilter == GlossaryScopeView.global,
                            onSelected: (_) => setState(
                              () => _scopeFilter = GlossaryScopeView.global,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '生效优先级：当前平台房间 > 主播级 > 全局（同域最长匹配优先）。每次修改递增 glossaryRevision，仅对新句生效，绝不改写历史定稿。',
                        style: TextStyle(fontSize: 12, color: pal.sub),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          hintText: '搜索原文、译名或语对',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (filtered.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 32,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Center(
                      child: Text(
                        '暂无术语词条，点击右上角「新增词条」添加',
                        style: TextStyle(color: pal.sub),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  sliver: SliverList.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final item = filtered[i];
                      return Material(
                        color: pal.canvas,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: pal.line.withValues(alpha: 0.6),
                          ),
                        ),
                        child: ListTile(
                          title: Text(
                            '${item.sourceTerm} → ${item.targetTerm}',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: pal.ink,
                            ),
                          ),
                          subtitle: Text(
                            '${item.languagePairLabel}${item.note.isEmpty ? '' : ' · ${item.note}'}',
                            style: TextStyle(fontSize: 12, color: pal.sub),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: item.scope == GlossaryScopeView.room
                                      ? pal.soft
                                      : pal.bar,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  scopeLabel(item.scope),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: item.scope == GlossaryScopeView.room
                                        ? pal.brand
                                        : pal.dim,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: '删除词条',
                                onPressed: () => widget.onDeleteEntry(item),
                                icon: Icon(
                                  Icons.delete_outline,
                                  size: 18,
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
              if (widget.onImportJson != null || widget.onExportJson != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        if (widget.onImportJson != null)
                          Expanded(
                            child: OutlinedButton(
                              onPressed: widget.onImportJson,
                              child: const Text('批量导入 JSON'),
                            ),
                          ),
                        if (widget.onImportJson != null &&
                            widget.onExportJson != null)
                          const SizedBox(width: 10),
                        if (widget.onExportJson != null)
                          Expanded(
                            child: OutlinedButton(
                              onPressed: widget.onExportJson,
                              child: const Text('导出术语表'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
