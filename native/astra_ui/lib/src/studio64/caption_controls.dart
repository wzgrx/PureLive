part of 'framework.dart';

const _phrases64 = [
  ('00:14:08', 'Welcome to the sunrise hike.', '大家早上好，今天来看日出。'),
  ('00:14:26', 'Can you hear the wind?', '能听到山里的风吗？'),
  ('00:14:43', 'Thanks for the message, Kenji!', '谢谢 Kenji 的留言！'),
  ('00:15:02', 'The clouds are clearing.', '云层已经散开了。'),
  ('00:15:19', 'We made it just in time.', '我们赶上了。'),
  ('00:15:34', 'Look at the light on the mountain.', '看，雪山上的那道光。'),
];

extension _CaptionControls on _Frame {
  Widget ccPanel(BuildContext ctx) {
    final enabled = prefs64['enabled'] ?? true;
    final bool controls = b.id == 'translation.controls',
        chat = b.id == 'translation.chat';
    final bool replay = phase64 == 'replay';
    final origin =
        TranslationInputOrigin.values[(prefs64['origin'] ?? 0) as int];
    void setFormat(CaptionDisplayFormat v) => setSub('format', v.name);
    final int ms = prefs64['ms'] ?? 0;
    void close() => fire('back');
    if (b.tv && controls) {
      final cloud = prefs64['cloud'] == true;
      return Stack(
        fit: StackFit.expand,
        children: [
          photo(0),
          const ColoredBox(color: Colors.black45),
          TvTranslationMenuDialog(
            dialogRadius: SurfaceScale64.large,
            enabled: enabled,
            inputOrigin: origin,
            engineMode: cloud
                ? TranslationEngineMode.cloudByok
                : TranslationEngineMode.companion,
            engineLabel: cloud ? '云端 BYOK' : '局域网翻译主机',
            targetLanguageLabel: lang64,
            displayFormat: format64,
            capabilities: const CaptionCapabilityFlags(),
            offsetMs: ms,
            onToggleEnabled: (v) => setSub('enabled', v),
            onChangeInputOrigin: (v) => setSub('origin', v.index),
            onChangeEngineMode: (v) =>
                setSub('cloud', v == TranslationEngineMode.cloudByok),
            onCycleTargetLanguage: (_) => nextLang(),
            onChangeDisplayFormat: setFormat,
            onAdjustOffsetMs: changeOffset,
            onOpenCompanionPairing: () => fire('translation.companion'),
            onClose: close,
          ),
        ],
      );
    }
    final side = PanelGeometry64.side(canvasSize);
    final width = (b.width * .36).clamp(339.0, 470.0);
    final entries = [
      for (final (i, row) in _phrases64.indexed)
        TranscriptEntryView(
          id: i.toString(),
          timestampLabel: row.$1,
          sourceText: row.$2,
          targetText: row.$3,
        ),
    ];
    final activeEntries = values['clearHistory'] == true
        ? const <TranscriptEntryView>[]
        : entries;
    final Widget content;
    if (controls) {
      content = TranslateControlSheet(
        enabled: enabled,
        statusBadge: enabled ? '1.0s · 本机预览' : '已停用',
        inputOrigin: origin,
        targetLanguageLabel: lang64,
        displayFormat: format64,
        capabilities: const CaptionCapabilityFlags(),
        offsetMs: ms,
        isSpeechOffsetDomain: origin != TranslationInputOrigin.subtitleOnly,
        translateSuperChat: prefs64['sc'] ?? true,
        translateChat: prefs64['chat'] ?? true,
        transcriptCount: activeEntries.length,
        glossaryCount: (prefs64['glossaryCount'] as int?) ?? 3,
        onClose: close,
        lateral: side,
        onToggleEnabled: (v) => setSub('enabled', v),
        onPickInputOrigin: () => setSub('origin', (origin.index + 1) % 3),
        onPickTargetLanguage: nextLang,
        onSelectFormat: setFormat,
        onAdjustOffsetMs: changeOffset,
        onResetOffset: () => setSub('ms', 0),
        onEnterPositionEdit: () => setU('adjust', true),
        onToggleSuperChat: (v) => setSub('sc', v),
        onToggleChat: (v) => setSub('chat', v),
        onOpenTranscript: () => fire('translation.history'),
        onOpenGlossary: () => fire('translation.glossary'),
        onOpenSettings: () => fire('translation.settings'),
      );
    } else if (chat) {
      content = conversation(ctx);
    } else {
      content = TranscriptDrawerPanel(
        entries: activeEntries,
        onBack: close,
        canExportTimelineSrt: replay || activeEntries.isNotEmpty,
        offsetMs: ms,
        returnHint: replay ? '回看 · 已按播放位置对齐' : '本场字幕 · 仅保留已定稿内容',
        onAdjustOffsetMs: changeOffset,
        onClear: () => setU('clearHistory', true),
        onExportTxt: () => setU(
          'ccNote',
          '已生成 TXT 文本 · ${activeEntries.length} 条定稿',
        ),
        onExportSrt: replay || activeEntries.isNotEmpty
            ? () => setU(
                'ccNote',
                '已生成 SRT 时间轴 · ${activeEntries.length} 条 · 偏移 $ms ms',
              )
            : null,
        onCopyLine: (line) {
          final text = line.targetText != null && line.targetText!.isNotEmpty
              ? '${line.targetText}\n${line.sourceText}'
              : line.sourceText;
          Clipboard.setData(ClipboardData(text: text));
          setU('ccNote', '已复制双语 · ' + (line.targetText ?? line.sourceText));
        },
      );
    }
    final tools = [
      if (controls)
        ccButton(
          '调整位置',
          Icons.open_with_rounded,
          () => setU('adjust', true),
          onVideo: true,
        )
      else
        ccButton(
          '字幕控制',
          AstraIcons.captions,
          () => fire('translation.controls'),
          onVideo: true,
        ),
      if (!chat)
        ccButton(
          '查看聊天译文',
          AstraIcons.dan,
          () => fire('translation.chat'),
          onVideo: true,
        ),
      if (controls || chat)
        ccButton(
          '字幕记录',
          Icons.history,
          () => fire('translation.history'),
          onVideo: true,
        ),
    ];
    final video = Stack(
      fit: StackFit.expand,
      children: [
        photo(0),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black54,
                Colors.transparent,
                Colors.transparent,
                Colors.black54,
              ],
            ),
          ),
        ),
        if (enabled) captionLayer(bottom: replay ? 51 : 14, bare: true),
        Positioned(
          top: 4,
          left: 6,
          right: 6,
          child: Row(
            children: [
              IconButton(
                tooltip: '返回',
                onPressed: close,
                icon: const Icon(Icons.arrow_back, color: Colors.white),
              ),
              const Spacer(),
              ...tools,
            ],
          ),
        ),
        if (replay)
          Positioned(
            left: 10,
            right: 10,
            bottom: 2,
            child: Row(
              children: [
                Text(
                  _phrases64[values['cue'] ?? 2].$1,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [ui.FontFeature.tabularFigures()],
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: (values['cue'] ?? 2).toDouble(),
                    max: 5,
                    divisions: 5,
                    onChanged: (v) => setU('cue', v.round()),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    final tokens = PureLiveTokens64.of(ctx);
    final sideShape = SurfaceScale64.squircleCorners(
      side
          ? BorderRadius.circular(SurfaceScale64.panel)
          : const BorderRadius.vertical(
              top: Radius.circular(SurfaceScale64.panel),
            ),
      side: BorderSide(color: tokens.cardHairline, width: tokens.borderWidth),
    );
    final sideContent = Material(
      color: tokens.surface,
      clipBehavior: Clip.antiAlias,
      shape: sideShape,
      child: Stack(
        children: [
          Column(
            children: [
              if (values['ccNote'] != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: tokens.accentSoft,
                      shape: SurfaceScale64.squircle(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: txt(
                        values['ccNote'],
                        lines: 2,
                        color: tokens.onAccentSoft,
                      ),
                    ),
                  ),
                ),
              Expanded(child: content),
            ],
          ),
          if (tokens.isDark && !tokens.highContrast)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 1,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: tokens.topSpecularRim),
                ),
              ),
            ),
        ],
      ),
    );
    if (side) {
      final pane = SizedBox(
        width: math.min(b.width * .55, width),
        child: Padding(padding: const EdgeInsets.all(8), child: sideContent),
      );
      return ColoredBox(
        color: tokens.canvas,
        child: Row(
          children: [
            if (widget.hand) pane,
            Expanded(child: video),
            if (!widget.hand) pane,
          ],
        ),
      );
    }
    return Column(
      children: [
        SizedBox(
          height: math.min(b.width * 9 / 16, b.height * .38),
          child: video,
        ),
        Expanded(child: sideContent),
      ],
    );
  }

  Widget ccChatLines() {
    final tokens = tokens64;
    final all = !featured;
    final enabled = prefs64['enabled'] ?? true;
    final sc = enabled && (prefs64['sc'] ?? true);
    final translate = enabled && (prefs64['chat'] ?? true);
    Widget tag(String label, Color bg, Color fg) => DecoratedBox(
      decoration: ShapeDecoration(
        color: bg,
        shape: SurfaceScale64.squircle(5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: fg,
          ),
        ),
      ),
    );
    Widget row(
      int i,
      String name,
      String raw,
      String detail, {
      bool paid = false,
    }) {
      final tint = i == 0 ? tokens.accent : tokens.warning;
      final fill = paid
          ? (i == 0
                ? tokens.accentSoft
                : Color.alphaBlend(
                    tint.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
                    tokens.surface,
                  ))
          : null;
      final showTranslated = paid ? sc : translate;
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: EdgeInsets.all(paid ? 12 : 4),
        decoration: paid
            ? ShapeDecoration(
                color: fill,
                shape: SurfaceScale64.squircle(
                  14,
                  side: BorderSide(
                    color: tint.withValues(alpha: tokens.isDark ? 0.36 : 0.30),
                    width: tokens.borderWidth,
                  ),
                ),
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: paid && i == 0 ? tokens.onAccentSoft : tint,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (showTranslated) ...[
                  const SizedBox(width: 6),
                  tag('译', tokens.accentSoft, tokens.onAccentSoft),
                ],
              ],
            ),
            const SizedBox(height: 4),
            if (showTranslated) ...[
              txt(detail, lines: 3, bold: true, color: tokens.ink),
              const SizedBox(height: 4),
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: tokens.hairline.withValues(alpha: 0.9),
                      width: 2,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      tag('原', tokens.surfaceSecondary, tokens.inkMuted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: txt(raw, size: 12.5, lines: 3, color: tokens.inkMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ] else
              txt(raw, lines: 3, color: tokens.ink),
          ],
        ),
      );
    }

    return scroll([
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(
                color: enabled ? tokens.accentSoft : tokens.surfaceSecondary,
                shape: SurfaceScale64.squircle(99),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.language_rounded,
                      size: 14,
                      color: enabled ? tokens.onAccentSoft : tokens.inkMuted,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      enabled ? '1.0s' : '已停用',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: enabled ? tokens.onAccentSoft : tokens.inkMuted,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: () => setSub('chat', !(prefs64['chat'] ?? true)),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: translate ? tokens.accentSoft : tokens.surfaceSecondary,
                  shape: SurfaceScale64.squircle(99),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.translate_rounded,
                        size: 14,
                        color: translate ? tokens.onAccentSoft : tokens.inkMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        translate ? '双语弹幕开' : '双语弹幕关',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: translate
                              ? tokens.onAccentSoft
                              : tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      row(
        0,
        'SC  ·  ¥50    Kenji',
        'Is the sun coming up?',
        '太阳快升起来了吗？',
        paid: true,
      ),
      row(
        1,
        'SC  ·  ¥20    Chris',
        'Wonderful view from the ridge!',
        '山脊上的风景真好！',
        paid: true,
      ),
      if (all) ...[
        row(2, 'Lv.26   山野来信', 'We made it in time.', '我们来得正好。'),
        row(3, 'Lv.18   Mike', 'Where are you hiking today?', '今天在哪里徒步？'),
        for (final s in local) txt('我   ' + s, lines: 4),
      ],
    ]);
  }
}
