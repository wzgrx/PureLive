part of 'framework.dart';

/// Group placement follows the host page. Consent, editable text, the
/// original sheets and the caption drag canvas have their own semantics.
extension _CaptionLayout on SurfaceSpec64 {
  bool get captionMovable =>
      !{
        'translation.original',
        'translation.glossary',
        'translation.companion',
      }.contains(id) &&
      !{'0.edit', '0.locked', '2.permission'}.contains(scene) &&
      !(tv && id == 'translation.controls');
  List<String> get captionZones => switch (id) {
    'translation.live' ||
    'translation.player' => ['直播标题', '播放与字幕', '视频安全区', '返回'],
    'translation.multi' => ['画面布局', '选中与独听', '画面与字幕', '返回'],
    'translation.recording' => ['录制文件', '字幕工具', '任务与进度', '返回'],
    'translation.models' => ['本机资源', '模型管理', '安装与校验', '返回'],
    'translation.history' => ['字幕记录', '检索与回看', '时间轴', '返回'],
    'translation.chat' => ['消息栏目', '译文显示', '弹幕与留言', '输入'],
    'translation.settings' => ['偏好分类', '翻译入口', '参数与预览', '返回'],
    'translation.controls' => ['字幕来源', '语言与字幕', '视频和参数', '关闭'],
    'translation.audio' => ['音轨来源', '播放操作', '状态与恢复', '返回'],
    'translation.protection' => ['本机资源', '设备与模型', '保护原因', '返回'],
    _ => ['翻译服务', '用量与设置', '服务状态', '返回'],
  };
}

extension _CaptionCanvas on _Frame {
  String get phase64 => b.scene.split('.').last;
  Map get _rawSubPrefs64 =>
      Map<dynamic, dynamic>.from(readSetting64('subprefs', widget.captionLayout) as Map);

  Map get prefs64 {
    final prefs = _rawSubPrefs64;
    final hasMode = prefs.containsKey('ccMode') || prefs.containsKey('cloud');
    return {
      ...prefs,
      'ms': ((prefs['ms'] as int?) ?? 0).clamp(-3000, 3000),
      if (hasMode)
        'cloud': prefs['ccMode'] == null
            ? prefs['cloud'] == true
            : prefs['ccMode'] == TranslationEngineMode.cloudByok.name,
      'origin': prefs['origin'] ?? (prefs['nativeSubs'] == false ? 2 : 0),
      'nativeSubs': prefs['origin'] == null
          ? prefs['nativeSubs'] ?? true
          : prefs['origin'] != TranslationInputOrigin.speechOnly.index,
    };
  }

  TranslationEngineMode engine64(bool ai) {
    final prefs = _rawSubPrefs64;
    final mode = prefs['ccMode'];
    if (mode == 'companion' || (mode == null && prefs['cloud'] == false)) {
      return TranslationEngineMode.companion;
    }
    if (mode == 'localOffline') {
      return ai
          ? TranslationEngineMode.localOffline
          : TranslationEngineMode.companion;
    }
    if (mode == null && prefs['cloud'] == null) {
      return ai
          ? TranslationEngineMode.localOffline
          : TranslationEngineMode.cloudByok;
    }
    return TranslationEngineMode.cloudByok;
  }

  void savePrefs64(Map next) {
    update(() => writeSetting64('subprefs', next));
    widget.onCaptionLayout?.call(next);
  }

  void setSub(String name, dynamic value) {
    final next = {..._rawSubPrefs64, name: value};
    if (name == 'cloud') next['ccMode'] = value ? 'cloudByok' : 'companion';
    if (name == 'ccMode') next['cloud'] = value == 'cloudByok';
    if (name == 'nativeSubs') next['origin'] = value ? 0 : 2;
    if (name == 'origin') next['nativeSubs'] = value != 2;
    savePrefs64(next);
  }

  String get sourceLang64 => prefs64['sourceLang'] ?? 'English';

  CaptionDisplayFormat get format64 => switch (phase64) {
    'source' => CaptionDisplayFormat.sourceOnly,
    'target' => CaptionDisplayFormat.targetOnly,
    _ when b.id != 'translation.live' && prefs64['format'] == null &&
        (values['cc'] == true || prefs64['liveRoomEnabled'] == true) =>
      switch (values['bilingual']) {
        1 => CaptionDisplayFormat.targetOnly,
        2 => CaptionDisplayFormat.sourceOnly,
        _ => CaptionDisplayFormat.bilingual,
      },
    _ => CaptionDisplayFormat.values.firstWhere(
      (e) => e.name == prefs64['format'],
      orElse: () => CaptionDisplayFormat.bilingual,
    ),
  };
  CaptionAppearanceConfig get appearance64 => CaptionAppearanceConfig(
    format: format64,
    targetFontSize: (prefs64['font'] as num?)?.toDouble() ?? 16,
    sourceFontSize: (prefs64['small'] as num?)?.toDouble() ?? 12,
    scrimOpacity: (prefs64['opacity'] as num?)?.toDouble() ?? .74,
    strokeEnabled: prefs64['stroke'] ?? true,
    targetFirst: prefs64['targetFirst'] ?? true,
    preferLetterboxBottom: prefs64['black'] ?? false,
    preset: CaptionPreset.values.firstWhere(
      (p) => p.name == prefs64['preset'],
      orElse: () => CaptionPreset.standard,
    ),
  );
  String get lang64 => prefs64['lang'] ?? '简体中文';
  void nextLang() => setSub('lang', lang64 == '简体中文' ? 'English' : '简体中文');
  void changeOffset(int ms) =>
      setSub('ms', ((prefs64['ms'] ?? 0) + ms).clamp(-3000, 3000));
  Widget ccButton(
    String name,
    IconData icon,
    VoidCallback run, {
    bool onVideo = false,
  }) => individual(
    'button:cc-' +
        switch (name) {
          '暂停' || '继续播放' => 'pause',
          '全部静音' || '独听选中画面' => 'source',
          _ => name,
        },
    name,
    icon,
    run,
    IconButton(
      tooltip: name,
      onPressed: run,
      icon: Icon(
        icon,
        size: b.tv ? 27 : 21,
        color: onVideo ? Colors.white : colors.primary,
      ),
    ),
  );
  Widget ccPage(
    String title,
    List<Widget> actions,
    Widget body, {
    bool back = true,
  }) {
    final tokens = tokens64;
    return Material(
      color: tokens.canvas,
      child: Column(
        children: [
          if (title.isNotEmpty || actions.isNotEmpty)
            DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.surface,
                border: Border(
                  bottom: BorderSide(
                    color: tokens.hairline,
                    width: tokens.borderWidth,
                  ),
                ),
              ),
              child: Row(
                children: [
                  if (back)
                    IconButton(
                      tooltip: '返回',
                      onPressed: () => fire('back'),
                      icon: const Icon(Icons.arrow_back_rounded),
                    )
                  else
                    const SizedBox(width: 14),
                  Expanded(
                    child: txt(
                      title,
                      bold: true,
                      lines: 2,
                      size: b.tv ? 22 : 16,
                      color: tokens.ink,
                    ),
                  ),
                  ...actions,
                  const SizedBox(width: 5),
                ],
              ),
            ),
          if (values['ccNote'] != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
              child: Material(
                color: tokens.accentSoft,
                shape: SurfaceScale64.squircle(
                  12,
                  side: BorderSide(
                    color: tokens.accent.withValues(alpha: 0.3),
                    width: tokens.borderWidth,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: txt(
                          values['ccNote'],
                          lines: 2,
                          color: tokens.onAccentSoft,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => setU('ccNote', null),
                      tooltip: '关闭提示',
                      icon: Icon(
                        Icons.close,
                        size: 18,
                        color: tokens.onAccentSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget subtitlePage(BuildContext ctx) {
    if (b.id == 'translation.original')
      return InteractiveViewer(
        maxScale: 5,
        child: Image(
          image: widget.image(b.profile + '.png'),
          fit: BoxFit.contain,
          semanticLabel: b.label,
        ),
      );
    if (b.id == 'translation.live') return live(ctx);
    if (b.id == 'translation.player') return captionPlayer();
    if (b.id == 'translation.controls' &&
        (values['adjust'] ?? phase64 == 'edit'))
      return captionEdit();
    if (b.id == 'translation.multi') return ccWall();
    if (b.id == 'translation.settings') return ccSettings();
    if (b.id == 'translation.companion') return ccPair();
    if (b.id == 'translation.glossary') return ccGlossary();
    if (b.id == 'translation.models') return ccModels();
    if (b.id == 'translation.recording') return ccRecord();
    if ({
      'translation.history',
      'translation.controls',
      'translation.chat',
    }.contains(b.id))
      return ccPanel(ctx);
    return ccAlert();
  }

  Widget ccLiveHeaderControls(BuildContext ctx) {
    final tokens = PureLiveTokens64.of(ctx);
    final key = featured ? 'sc' : 'chat';
    final enabled = prefs64[key] != false;
    final ms = (prefs64['ms'] as int?) ?? 0;
    final mode = engine64(true);
    final latency = ms != 0
        ? '${ms > 0 ? '+' : ''}${(ms / 1000).toStringAsFixed(1)}s'
        : switch (mode) {
            TranslationEngineMode.localOffline => '1.0s',
            TranslationEngineMode.cloudByok => '0.6s',
            TranslationEngineMode.companion => '0.4s',
          };
    Widget pill(
      String id,
      String label,
      String hint,
      bool active,
      VoidCallback tap, {
      bool dot = false,
    }) => Tooltip(
      message: hint,
      child: Material(
        color: active ? tokens.accentSoft : tokens.surfaceSecondary,
        shape: SurfaceScale64.squircle(
          9,
          side: BorderSide(
            color: active
                ? tokens.accent.withValues(alpha: 0.38)
                : tokens.cardHairline,
            width: tokens.borderWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey(id),
          onTap: tap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 42, minHeight: 28),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (dot) ...[
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: active ? tokens.accent : tokens.success,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      color: active ? tokens.onAccentSoft : tokens.inkMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        pill(
          'live-translate-latency-pill',
          latency,
          '字幕引擎与延迟设置',
          ms != 0,
          () {
            values['toolSection'] = 1;
            launchTool(ctx, 'translate');
          },
          dot: true,
        ),
        const SizedBox(width: 6),
        Semantics(
          toggled: enabled,
          child: pill(
            'live-translate-chat-toggle',
            '文A',
            '切换双语弹幕',
            enabled,
            () => setSub(key, !enabled),
          ),
        ),
      ],
    );
  }

  Widget ccLiveBilingualComments(BuildContext ctx) {
    final filter = values['chatFilter'] ?? 0;
    if (waitingRoom || pendingLive || values['showChat'] == false ||
        featured && unit == 'superEmpty' || filter == 2) {
      return comments(ctx);
    }
    final tokens = PureLiveTokens64.of(ctx);
    final paid = featured || filter == 1;
    final translated = filter == 3 || prefs64[featured ? 'sc' : 'chat'] != false;
    final p = Room64Scope.of(ctx)?.plan ?? RoomPlan.standard();
    final margin = EdgeInsets.symmetric(vertical: [9.0, 6.0, 3.0][p.getValue('density')]);
    final stamp = values['stamp'] ?? p.flag('stamp');
    Widget badge(String label) => Container(
      decoration: ShapeDecoration(color: tokens.accentSoft, shape: SurfaceScale64.squircle(6)),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      child: txt(label, size: 11, bold: true, color: tokens.onAccentSoft),
    );
    const time = Text('09:41', style: TextStyle(
      fontSize: 12, fontFeatures: [ui.FontFeature.tabularFigures()],
    ));
    final names = readSetting64('showName', true) == true;
    final entries = paid
        ? const [
            ('Kenji', 'Is the sun coming up?', '太阳快升起来了吗？'),
            ('Chris', 'Wonderful view from the ridge!', '山脊上的风景真好！'),
          ]
        : const [
            ('山野来信', 'We made it in time.', '我们来得正好。'),
            ('Mike', 'Where are you hiking today?', '今天在哪里徒步？'),
            ('海风', 'Can you hear the wind?', '能听到风声吗？'),
            ('十七', 'Stay warm up there!', '山上注意保暖呀！'),
          ];
    return ListView(
      primary: false,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        for (final (i, (name, source, target)) in entries.indexed)
          if (!_blocked(source) && !_blocked(target))
            GestureDetector(
              onDoubleTap: () => Clipboard.setData(ClipboardData(text: source)),
              onLongPress: () {
                values['pickedMessage'] = (name, source);
                launchTool(ctx, 'message');
              },
              child: Container(
                margin: margin,
                padding: const EdgeInsets.only(left: 10),
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(
                    color: paid ? tokens.warning : tokens.accent,
                    width: 2,
                  )),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      if (stamp) time,
                      if (names && p.flag('nameFirst'))
                        txt(name, size: 12, bold: true, color: room64NameColor(colors, p, name)),
                      if (names && p.flag('badge')) badge('Lv.${12 + i}'),
                      if (names && !p.flag('nameFirst'))
                        txt(name, size: 12, bold: true, color: room64NameColor(colors, p, name)),
                      if (paid) txt(i == 0 ? '¥50' : '¥20', size: 12, color: tokens.warning),
                    ]),
                    if (translated) ...[
                      txt('[译] $target', bold: true, lines: 3, color: tokens.ink),
                      txt('[原] $source', size: 12.5, lines: 3, color: tokens.inkMuted),
                    ] else
                      txt(source, lines: 3, color: tokens.ink),
                  ],
                ),
              ),
            ),
        if (!paid && filter != 3)
          for (final message in visibleLocal)
            if (!_blocked(message))
              Padding(padding: margin, child: Row(children: [
                if (stamp) ...[time, const SizedBox(width: 6)],
                badge('本地'),
                const SizedBox(width: 6),
                Expanded(child: txt(message, lines: 4, color: tokens.ink)),
              ])),
      ],
    );
  }

  List<Widget> ccLiveMediaOverlays() {
    Widget pill(String text) => LiquidGlassSurface64(
      overVideo: true,
      tintColor: const Color(0xCC10141D),
      borderRadius: 16,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: txt(text, size: 13, bold: true, color: Colors.white),
      ),
    );
    return [
      if (exampleRoom && values['audioOnly'] == true)
        GestureDetector(
          key: const ValueKey('live-audio-only-stage'),
          behavior: HitTestBehavior.opaque,
          onTap: () => action(context, 'listen'),
          child: Stack(fit: StackFit.expand, children: [
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: photo(currentRoom ?? 0),
            ),
            const ColoredBox(color: Colors.black54),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  hostBadge(26),
                  const SizedBox(height: 6),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final h in const [5, 11, 8, 16, 10, 18, 12, 6, 14, 8, 5])
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        width: 3, height: h.toDouble(),
                        decoration: ShapeDecoration(color: Colors.white, shape: SurfaceScale64.squircle(2)),
                      ),
                  ]),
                  const SizedBox(height: 6),
                  pill('仅音频播放中 · 点击恢复画面'),
                ]),
              ),
            ),
          ]),
        ),
      if (values['roomToast'] case final String message)
        Positioned(
          top: 52, left: 8, right: 8,
          child: Center(child: GestureDetector(
            key: const ValueKey('live-room-toast'),
            onTap: () => update(() => values.remove('roomToast')),
            child: pill(message),
          )),
        ),
    ];
  }

  Widget captionLayer({
    bool edit = false,
    bool compact = false,
    bool vertical = false,
    double? bottom,
    bool bare = false,
  }) {
    final phase = phase64;
    final liveRoom = b.id != 'translation.live' &&
        (values['cc'] == true || prefs64['liveRoomEnabled'] == true);
    if (!edit &&
        (!liveRoom && prefs64['enabled'] == false || phase == 'off' || phase == 'locked'))
      return const SizedBox.shrink();
    if (phase == 'empty' || phase == 'loading' || phase == 'draft' && b.tv) {
      return Align(
        alignment: const Alignment(0, -.2),
        child: Material(
          color: const Color(0xC20A0E16),
          shape: SurfaceScale64.squircle(
            18,
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.18),
              width: 0.7,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Text(
              phase == 'empty'
                  ? '等待下一句'
                  : phase == 'draft'
                  ? '正在识别语音'
                  : '正在准备字幕',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w500,
                fontSize: b.tv ? 22 : 13,
              ),
            ),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (ctx, bounds) {
        final area = Offset.zero & bounds.biggest;
        final inset =
            bottom ??
            (edit
                ? 16.0
                : compact
                ? 29.0
                : show
                ? 52.0
                : 12.0);
        final large = phase == 'long',
            stable = phase == 'stable',
            draft = phase == 'draft';
        final en = lang64 == 'English' && !draft;
        final int index = liveRoom ? _phrases64.length - 1 : values['cue'] ?? 2;
        final int offset = prefs64['ms'];
        // The live preview sits at the start of the latest available cue.
        // A delay shows the previous cue, just like the replay slider.
        final cueIndex = offset > 0 ? index - 1 : index;
        if (phase == 'replay' && cueIndex < 0) return const SizedBox.shrink();
        final cue = phase == 'replay' || liveRoom ? _phrases64[cueIndex] : null;
        final source =
            cue?.$2 ??
            (large
                ? 'Look at the sunlight crossing the ridge. The whole valley is turning gold.'
                : draft
                ? 'Look at the light…'
                : 'Look at the light on the mountain.');
        final target =
            cue?.$3 ??
            (large
                ? '看，夕阳越过雪山的山脊，整座山谷都染成了金色。'
                : stable
                ? '看，雪山上的那道光…'
                : '看，雪山上的那道光。');
        final point = prefs64['anchor'] as List?;
        return LiveCaptionOverlay(
          geometry: CaptionLayoutGeometry(
            viewport: area,
            videoContent: area,
            topControls: bare
                ? null
                : Rect.fromLTWH(
                    0,
                    0,
                    area.width,
                    edit
                        ? 54
                        : compact
                        ? 25
                        : 36,
                  ),
            bottomControls: Rect.fromLTWH(
              0,
              area.height - inset,
              area.width,
              inset,
            ),
          ),
          enabled: true,
          editing: edit,
          isTelevision: b.tv && !compact,
          isDouyinVertical: vertical,
          controlsVisible: !bare && show,
          fontFamily: widget.fontFamily,
          fontFamilyFallback: widget.fontFamily == 'StudioSans'
              ? const ['StudioHangul']
              : null,
          anchorScope: b.profile,
          anchor: point == null
              ? const Offset(.5, 1)
              : Offset(
                  (point.first as num).toDouble(),
                  (point.last as num).toDouble(),
                ),
          appearance: compact
              ? appearance64.copyWith(
                  targetFontSize: 13,
                  sourceFontSize: 11,
                  format: CaptionDisplayFormat.targetOnly,
                )
              : appearance64,
          caption: CaptionLineModel(
            utteranceId: cue == null ? 'ridge' : '${cue.$1}:$offset',
            phase: draft
                ? StudioCaptionPhase.draft
                : stable
                ? StudioCaptionPhase.stabilized
                : StudioCaptionPhase.committed,
            sourceText: source,
            targetText: draft
                ? null
                : en
                ? source
                : target,
          ),
          onOpenTranscript: () => fire('translation.history'),
          onAnchorChanged: (v) => setSub('anchor', [v.dx, v.dy]),
          onEditComplete: () => setU('adjust', false),
          onEditCancel: () => setU('adjust', false),
          onEditReset: () => setSub('anchor', null),
        );
      },
    );
  }

  Widget captionEdit() => Stack(
    fit: StackFit.expand,
    children: [photo(0), captionLayer(edit: true)],
  );
  Widget captionPlayer() {
    final locked = phase64 == 'locked';
    if (locked)
      return Stack(
        fit: StackFit.expand,
        children: [
          photo(0),
          const ColoredBox(color: Colors.black38),
          Align(
            alignment: const Alignment(.90, 0),
            child: IconButton.filledTonal(
              tooltip: '解锁',
              icon: const Icon(AstraIcons.lockActive),
              onPressed: () => fire('stage:main'),
            ),
          ),
        ],
      );
    final typing = phase64 == 'typing', vertical = phase64 == 'vert';
    final canPlay = values['playing'] ?? phase64 != 'pause';
    void toggle() => setU('playing', !canPlay);
    final buttons = [
      ccButton(
        canPlay ? '暂停' : '继续播放',
        canPlay ? Icons.pause_rounded : AstraIcons.play,
        toggle,
        onVideo: true,
      ),
      ccButton(
        '字幕控制',
        AstraIcons.captions,
        () => fire('translation.controls'),
        onVideo: true,
      ),
      ccButton(
        '字幕记录',
        Icons.history,
        () => fire('translation.history'),
        onVideo: true,
      ),
      ccButton(
        '全屏',
        AstraIcons.full,
        () => fire('translation.live'),
        onVideo: true,
      ),
    ];
    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (vertical && b.width > b.height) ...[
                photo(0),
                const ColoredBox(color: Color(0xba000000)),
                Center(
                  child: AspectRatio(aspectRatio: 9 / 16, child: photo(0)),
                ),
              ] else
                photo(0),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.22, 0.66, 1.0],
                    colors: [
                      Color(0x9E060910),
                      Colors.transparent,
                      Colors.transparent,
                      Color(0xCC060910),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 8,
                left: 8,
                right: 12,
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: () => fire('back'),
                    ),
                    Expanded(
                      child: txt('风起雪山，等日照金山', bold: true, color: Colors.white),
                    ),
                  ],
                ),
              ),
              captionLayer(vertical: vertical, bottom: vertical ? 152 : 64),
              if (!canPlay)
                Align(
                  alignment: const Alignment(0, -.34),
                  child: Material(
                    color: const Color(0xBA0C1018),
                    shape: CircleBorder(
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.24),
                        width: 0.75,
                      ),
                    ),
                    child: IconButton(
                      tooltip: '播放',
                      icon: const Icon(AstraIcons.play, color: Colors.white),
                      onPressed: toggle,
                    ),
                  ),
                ),
              if (vertical)
                Positioned(
                  bottom: 74,
                  left: 19,
                  right: 19,
                  child: Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.3),
                            width: 0.85,
                          ),
                        ),
                        child: face(7, radius: 19),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: txt('阿岚在路上', bold: true, color: Colors.white),
                      ),
                      FilledButton.tonal(
                        onPressed: () => update(() => followed = !followed),
                        child: Text(followed ? '已关注' : '关注'),
                      ),
                    ],
                  ),
                ),
              Positioned(
                bottom: 8,
                left: 12,
                right: 12,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: buttons,
                ),
              ),
            ],
          ),
        ),
        if (typing) LocalMessageBar(onSend: (t) => update(() => local.add(t))),
        if (typing && local.isNotEmpty) txt('仅自己可见 · ' + local.last, lines: 1),
      ],
    );
  }
}
