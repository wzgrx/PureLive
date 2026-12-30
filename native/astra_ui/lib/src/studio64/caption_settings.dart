part of 'framework.dart';

const _packages64 = [
  (
    'Silero VAD v6.3',
    '端点检测与静音门控 · Cat 1',
    14.0,
    18.0,
  ),
  (
    'X-ASR 480ms',
    '低延迟中英流式语音识别 · Cat 1',
    126.0,
    184.0,
  ),
  (
    'Peel Listen 1',
    '日韩高精度流式识别 · Cat 2',
    168.0,
    240.0,
  ),
  (
    'TinyLID / TinyASR v10',
    '多语种识别与轻量兜底 · Cat 3',
    74.0,
    112.0,
  ),
  (
    'Hy-MT3 · Apache-2.0',
    '多语离线神经翻译 · Cat 4',
    210.0,
    290.0,
  ),
];
const _peers64 = [
  CompanionHostView(
    id: 'demo',
    name: 'Studio 主机',
    endpoint: 'http://192.168.1.24:18765',
    acceleratorSummary: 'GPU · Cat 1–4 语音与翻译',
    latencyMs: 8,
    configured: true,
  ),
  CompanionHostView(
    id: 'mini',
    name: '书房电脑',
    endpoint: 'http://192.168.1.38:18765',
    acceleratorSummary: 'CPU · Hy-MT3 文本翻译',
    latencyMs: 14,
  ),
];

extension _CaptionPreferences on _Frame {
  Widget ccSettings() {
    final ai = phase64 == 'ai';
    final TranslationEngineMode mode =
        values['ccMode'] ??
        (ai
            ? TranslationEngineMode.localOffline
            : TranslationEngineMode.cloudByok);
    final Widget page = TranslationSettingsPanel(
      onBack: () => fire('back'),
      isAiEdition: ai,
      headerActions: [
        if (!ai || b.width >= 380)
          ccButton(
            '字幕预览',
            Icons.subtitles_outlined,
            () => fire('translation.live'),
          ),
        if (ai)
          ccButton('离线模型', Icons.memory, () => fire('translation.models')),
        if (b.width >= 480)
          ccButton(
            '术语表',
            Icons.book_outlined,
            () => fire('translation.glossary'),
          ),
      ],
      mode: mode,
      targetLanguageLabel: lang64,
      preferExistingSubtitles: prefs64['nativeSubs'] ?? true,
      appearance: appearance64,
      silenceGate: values['silenceGate'] ?? StudioSilenceGateLevel.standard,
      cloudProviderSummary: '自选服务商 · 9 套语音预设 · 尚未配置',
      maskedApiKey: '未设置',
      connectionSummary: values['connection'] ?? '未连接',
      testingConnection: false,
      usageSummary: '今日 0.00 元',
      budgetLimitLabel: values['limit'] ?? '10.00 元',
      glossaryRoomCount: 1,
      glossaryEntryCount: 3,
      offlineModels: ai
          ? [
              for (final (i, x) in _packages64.indexed)
                OfflineModelItem(
                  id: i.toString(),
                  title: x.$1,
                  subtitle: x.$2,
                  diskSizeMb: x.$3,
                  ramEstimateMb: x.$4,
                  metadataNote: '本机预览',
                  phase: i < 2
                      ? OfflineModelPhase.ready
                      : OfflineModelPhase.notInstalled,
                ),
            ]
          : const [],
      deviceRamGb: 8,
      hardwareAdmitted: ai,
      thermalStatus: ai ? '正常' : null,
      estimatedRuntimeRamMb: ai ? 202 : 0,
      diskCommittedMb: ai ? 140 : 0,
      diskReservedTotalMb: ai ? 592 : 0,
      companionHosts: _peers64,
      twoColumns: b.width >= 850,
      onModeChanged: (m) => setU('ccMode', m),
      onPickTargetLanguage: nextLang,
      onTogglePreferExistingSubtitles: (v) => setSub('nativeSubs', v),
      onConfigureCloudProvider: () =>
          fire('translation.service--' + b.profile + '--tr_2_permission'),
      onConfigureApiKeyAndEndpoint: () =>
          setU('ccNote', '演示环境不收集密钥，客户端在本机配置服务。'),
      onTestConnection: () => setU('connection', '预览模式 · 未发起连接'),
      onConfigureBudget: () =>
          setU('limit', values['limit'] == '5.00 元' ? '10.00 元' : '5.00 元'),
      onAppearanceChanged: (v) {
        final next = {
          ...prefs64,
          'font': v.targetFontSize,
          'small': v.sourceFontSize,
          'opacity': v.scrimOpacity,
          'black': v.preferLetterboxBottom,
          'stroke': v.strokeEnabled,
          'preset': v.preset.name,
        };
        setU('subprefs', next);
        widget.onCaptionLayout?.call(next);
      },
      onPickSilenceGate: () => setU(
        'silenceGate',
        values['silenceGate'] == StudioSilenceGateLevel.strictMusic
            ? StudioSilenceGateLevel.standard
            : StudioSilenceGateLevel.strictMusic,
      ),
      onOpenGlossary: () => fire('translation.glossary'),
      onOpenCompanionPairing: () => fire('translation.companion'),
      onLearnAiEdition: () => fire('stage:tr_2_ai'),
      onModelPrimaryAction: (model) => fire(
        'translation.models--' + b.profile + '--tr_3_' + model.phase.name,
      ),
      onModelDelete: (_) => setU('ccNote', '演示模型仍然保留'),
      onClearOfflineCache: () => setU('ccNote', '预览中没有缓存文件'),
    );
    return ccPage('', const [], page, back: false);
  }

  Widget ccPair() {
    final lost = phase64 == 'lost' && values['rescan'] != true;
    return CompanionPairingPanel(
      hosts: lost ? const [] : _peers64,
      initialEndpoint: lost ? _peers64.first.endpoint : '',
      pairingCode: '',
      television: b.tv,
      handshakeResult:
          values['reply'] ??
          (lost ? '主机已离线，检查同一网络后重新查找。' : '仅演示配对流程，不向局域网发送请求。'),
      onScan: () => update(() {
        values['rescan'] = true;
        values['reply'] = '已找到两台示例主机';
      }),
      onConnectHost: (peer) => setU('reply', '已选 ' + peer.name + ' · 预览'),
      onManualHandshake: (endpoint, code) =>
          setU('reply', code.length == 6 ? '已检查配对格式，未联网' : '请输入六位配对码'),
      onBack: () => fire('back'),
    );
  }

  Widget ccGlossary() {
    final entries = values['terms'] ??= <GlossaryItemView>[
      for (final (i, pair) in const [
        ('Golden summit', '日照金山'),
        ('SC', '醒目留言'),
        ('Chat', '弹幕'),
      ].indexed)
        GlossaryItemView(
          id: 'term$i',
          sourceTerm: pair.$1,
          targetTerm: pair.$2,
          languagePairLabel: '英 → 中',
          scope: GlossaryScopeView.values[i],
          note: ['户外直播', '主播习惯用语', '通用术语'][i],
        ),
    ];
    if (values['newTerm'] == true) {
      final tokens = tokens64;
      final int scope = values['termScope'] ?? 0;
      return ccPage(
        '新增术语',
        const [],
        scroll([
          Material(
            color: tokens.surface,
            shape: SurfaceScale64.squircle(
              SurfaceScale64.card,
              side: BorderSide(
                color: tokens.cardHairline,
                width: tokens.borderWidth,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  looseSegments(
                    ['本房间', '主播', '全局'],
                    scope,
                    (v) => setU('termScope', v),
                  ),
                  const SizedBox(height: 16),
                  inputU('原文', ''),
                  inputU('译文', ''),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => setU('newTerm', false),
                        child: const Text('取消'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () {
                          final src = draft('原文', '').trim(),
                              dst = draft('译文', '').trim();
                          if (src.isEmpty || dst.isEmpty) {
                            setU('ccNote', '原文和译文都需要填写');
                            return;
                          }
                          update(() {
                            entries.removeWhere(
                              (GlossaryItemView v) =>
                                  v.scope.index == scope &&
                                  v.sourceTerm == src,
                            );
                            entries.add(
                              GlossaryItemView(
                                id: 'term-$scope-$src',
                                sourceTerm: src,
                                targetTerm: dst,
                                languagePairLabel: '英 → 中',
                                scope: GlossaryScopeView.values[scope],
                                note: '本次预览',
                              ),
                            );
                            values.remove('newTerm');
                            values.remove('ccNote');
                          });
                        },
                        child: const Text('保存'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ]),
      );
    }
    return GlossaryManagerPanel(
      entries: List<GlossaryItemView>.of(entries),
      onBack: () => fire('back'),
      onAddEntry: () => setU('newTerm', true),
      onDeleteEntry: (v) => update(() => entries.remove(v)),
      currentRoomLabel: '风起雪山',
    );
  }
}
