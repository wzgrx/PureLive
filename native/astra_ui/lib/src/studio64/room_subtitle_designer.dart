part of 'framework.dart';

extension _RoomSubtitleDesigner64 on _ToolContentsState {
  bool get _ccOn => data['cc'] == true || m.prefs64['liveRoomEnabled'] == true;

  void _enableSubtitles(bool v) {
    data['cc'] = v;
    m.setSub('liveRoomEnabled', v);
    m.setSub('enabled', v);
  }

  String get _offsetLabel {
    final int ms = m.prefs64['ms'];
    return '${ms > 0 ? '+' : ''}$ms ms';
  }

  Widget _badge(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    decoration: ShapeDecoration(
      color: Colors.black87,
      shape: SurfaceScale64.squircle(10),
    ),
    child: Text(label, style: const TextStyle(
      color: Colors.white, fontSize: 11,
      fontFeatures: [FontFeature.tabularFigures()],
    )),
  );

  Widget _subtitlePreview() {
    final style = m.appearance64.copyWith(targetFirst: m.prefs64['targetFirst'] ?? true);
    final engine = switch (m.engine64(true)) {
      TranslationEngineMode.localOffline => 'Cat 1–4 离线 · 1.0s',
      TranslationEngineMode.companion => 'Companion :18765',
      TranslationEngineMode.cloudByok => '云端 BYOK',
    };
    return Container(
      key: const ValueKey('room64-subtitle-preview'),
      height: 112,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        color: const Color(0xFF0C0E13),
        shape: SurfaceScale64.squircle(14),
      ),
      child: Stack(fit: StackFit.expand, children: [
        m.photo(0),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Colors.black26, Colors.black54],
        ))),
        if (style.preferLetterboxBottom)
          const Positioned(bottom: 0, left: 0, right: 0, height: 42,
              child: ColoredBox(color: Colors.black)),
        Positioned(top: 6, left: 7, right: 7, child: FittedBox(
          fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
          child: Row(children: [_badge(engine), const SizedBox(width: 6), _badge(_offsetLabel)]),
        )),
        if (!_ccOn)
          Center(child: _badge('字幕已关闭'))
        else
          LayoutBuilder(builder: (_, bounds) {
            final area = Offset.zero & bounds.biggest;
            return LiveCaptionOverlay(
              enabled: true,
              controlsVisible: false,
              geometry: CaptionLayoutGeometry(viewport: area, videoContent: area),
              appearance: style,
              caption: CaptionLineModel(
                utteranceId: 'room-preview',
                phase: StudioCaptionPhase.committed,
                sourceText: m.lang64 == 'English' ? '看那片天空。' : 'Look at the sky.',
                targetText: switch (m.lang64) {
                  'English' => 'Look at the sky.',
                  '日本語' => '空を見て。',
                  '韩语' || '한국어' => '看那片天空。（韩语）',
                  _ => '看那片天空。',
                },
              ),
            );
          }),
      ]),
    );
  }

  Widget _chips<T>(Map<T, String> labels, T selected, ValueChanged<T> choose,
      {String? prefix}) => Wrap(
    spacing: 6, runSpacing: 4,
    children: [
      for (final entry in labels.entries)
        ChoiceChip(
          key: prefix == null ? null : ValueKey('$prefix${entry.key}'),
          label: Text(entry.value),
          showCheckmark: false,
          selected: selected == entry.key,
          onSelected: (_) => sync(() => choose(entry.key)),
        ),
    ],
  );

  Widget _toggle(String label, bool value, ValueChanged<bool> change, {Key? key}) =>
      SwitchListTile.adaptive(
        key: key, title: m.txt(label, lines: 2), value: value,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        onChanged: (v) => sync(() => change(v)),
      );

  Widget _slider(String label, double value, double min, double max,
      int divisions, ValueChanged<double> change, {String? readout}) {
    final tokens = PureLiveTokens64.of(context);
    return Column(children: [
      Row(children: [
        Expanded(child: m.txt(label, lines: 2, color: tokens.ink)),
        Text(readout ?? '${(value * 100).round()}%', style: TextStyle(
          color: tokens.accent, fontFeatures: const [FontFeature.tabularFigures()],
        )),
      ]),
      Slider(
        min: min, max: max, divisions: divisions, value: value.clamp(min, max),
        onChanged: (v) => sync(() => change(v)),
      ),
    ]);
  }

  Widget _pipToggle(String label, String local, String setting) => _toggle(
    label, m.readSetting64(setting, data[local] ?? true), (v) {
      data[local] = v;
      m.writeSetting64(setting, v);
    },
  );

  List<Widget> _buildRoomSubtitleDesigner() {
    final prefs = m.prefs64;
    final style = m.appearance64;
    final font = style.targetFontSize, small = style.sourceFontSize;
    const presets = {
      CaptionPreset.standard: ('标准影院', .74, true, false),
      CaptionPreset.cinema: ('电影描边', .18, true, true),
      CaptionPreset.clean: ('极简通透', .0, false, false),
      CaptionPreset.highContrast: ('高对比黑底', 1.0, true, false),
    };
    const languages = ['简体中文', 'English', '日本語', '韩语'];
    return [
      _toggle(id == 'translate' ? '显示实时字幕' : '显示字幕',
          _ccOn, _enableSubtitles, key: const ValueKey('room64-subtitle-toggle')),
      RoomSegments(['外观设计', '引擎与同步', '聊天与记录'], section,
          (v) => sync(() => section = v)),
      if (section == 0) ...[
        group('样式预设'),
        _chips({for (final p in presets.keys) p.name: presets[p]!.$1},
            style.preset.name, (name) {
          final p = CaptionPreset.values.byName(name);
          final defaults = presets[p]!;
          m.setSub('preset', p.name);
          m.setSub('opacity', defaults.$2);
          m.setSub('stroke', defaults.$3);
          m.setSub('black', defaults.$4);
        }, prefix: 'room64-sub-preset-'),
        group('字幕显示'),
        _chips(const {
          CaptionDisplayFormat.bilingual: '双语',
          CaptionDisplayFormat.targetOnly: '仅译文',
          CaptionDisplayFormat.sourceOnly: '仅原文',
        }, style.format, (fmt) {
          data['bilingual'] = fmt.index;
          m.setSub('format', fmt.name);
        }),
        if (style.format == CaptionDisplayFormat.bilingual)
          KeyedSubtree(
            key: const ValueKey('room64-sub-flip'),
            child: _chips<bool>(const {true: '译文在上', false: '原文在上'},
                prefs['targetFirst'] ?? true, (v) => m.setSub('targetFirst', v)),
          ),
        const SizedBox(height: 12),
        _slider('译文字号', font, 12, 28, 16, (v) {
          m.setSub('font', v);
          data['captionSize'] = (v - 12) / 6;
        }, readout: '${font.round()} sp'),
        _slider('原文字号', small, 10, 20, 10, (v) => m.setSub('small', v),
            readout: '${small.round()} sp'),
        _slider('背景遮罩不透明度', style.scrimOpacity, 0, 1, 100,
            (v) => m.setSub('opacity', v)),
        _toggle('高对比文字描边', style.strokeEnabled, (v) => m.setSub('stroke', v)),
        _toggle('宽屏优先下方黑边区', style.preferLetterboxBottom, (v) => m.setSub('black', v)),
        item('自由拖动字幕位置', Icons.open_with_rounded, () {
          sync(() {
            _enableSubtitles(true);
            data['adjust'] = true;
          });
          close();
        }, key: const ValueKey('room64-sub-position')),
        if (prefs['anchor'] != null)
          item('重置默认位置', Icons.restore, () => sync(() => m.setSub('anchor', null))),
        if (id == 'translate')
          link('transcript', AstraIcons.rows, subtitle: '查看本场双语字幕时间轴'),
      ] else if (section == 1) ...[
        group('翻译引擎'),
        _chips(const {
          TranslationEngineMode.localOffline: 'Cat 1–4 本机离线',
          TranslationEngineMode.companion: '桌面 Companion :18765',
          TranslationEngineMode.cloudByok: '云端 BYOK',
        }, m.engine64(true), (v) => m.setSub('ccMode', v.name)),
        group('输入来源'),
        _chips<int>(const {0: '自动优先已有字幕', 1: '仅已有字幕', 2: '仅语音识别'},
            prefs['origin'], (v) => m.setSub('origin', v)),
        group('目标语言'),
        _chips({for (final lang in languages) lang: lang}, m.lang64, (v) {
          data['language'] = languages.indexOf(v);
          m.setSub('lang', v);
        }),
        group('时间轴偏移'),
        Text(_offsetLabel, key: const ValueKey('room64-sub-offset'),
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
        Wrap(children: [
          for (final step in [-500, -100, 0, 100, 500])
            TextButton(
              onPressed: () => sync(() => m.changeOffset(step == 0 ? -prefs['ms'] : step)),
              child: Text(step == 0 ? '归零' : '${step > 0 ? '+' : ''}${step}ms'),
            ),
        ]),
        item('离线模型管理 (Cat 1–4)', Icons.download, () => close('translation.models'), next: true),
        item('桌面伴侣主机 (:18765)', Icons.computer, () => close('translation.companion'), next: true),
        item('专属术语词典', Icons.book, () => close('translation.glossary'), next: true),
        item('完整翻译与字幕设置', Icons.settings, () => close('translation.settings'), next: true),
      ] else ...[
        _toggle('弹幕列表双语对照', prefs['chat'] ?? true, (v) => m.setSub('chat', v)),
        _toggle('醒目留言 SC 翻译', prefs['sc'] ?? true, (v) => m.setSub('sc', v)),
        _pipToggle('小窗同步双语字幕', 'enablePipCaptions', 'setting.pip_captions'),
        _pipToggle('小窗弹幕实时翻译', 'enablePipDanmakuTranslate', 'setting.pip_danmaku_translate'),
        group('最近字幕'),
        for (final row in _phrases64.skip(_phrases64.length - 3))
          Card(child: ListTile(title: Text('[原] ${row.$2}'), subtitle: Text('[译] ${row.$3}'))),
        item('导出双语 SRT', Icons.download, () => sync(() => hint = '已生成双语 SRT（预览）')),
        link('transcript', AstraIcons.rows),
      ],
    ];
  }

  List<Widget> _buildPipStyleSheet() {
    const states = {
      'normal': '播放控制', 'clean': '纯净无控', 'paused': '已暂停',
      'buffering': '缓冲重连', 'offline': '主播下播', 'audio': '音频胶囊', 'docked': '贴边收纳',
    };
    const aspects = {'16:9': 16 / 9, '9:16': 9 / 16, '1:1': 1.0};
    final String state = m.readSetting64('setting.pip_state', 'normal');
    final String aspect = m.readSetting64('setting.pip_aspect', '16:9');
    final num saved = m.readSetting64('setting.pip_width_scale', data['pipWidthScale'] ?? .5);
    final raw = data['pipWidth'] as num?;
    final scale = (raw != null
            ? (raw > 1.0 ? (raw - 188) / 372 : raw)
            : saved)
        .clamp(0.0, 1.0).toDouble();
    final num percent = m.readSetting64('setting.pip_opacity', 90);
    final opacity = (percent / 100).clamp(.45, 1.0);
    final tokens = PureLiveTokens64.of(context);
    return [
      Container(
        height: 170,
        padding: const EdgeInsets.all(9),
        decoration: ShapeDecoration(
          color: tokens.surfaceElevated,
          shape: SurfaceScale64.squircle(16),
        ),
        child: Stack(children: [
          Align(
            alignment: data['corner'] == 1 ? Alignment.bottomLeft : Alignment.bottomRight,
            child: FractionallySizedBox(
              widthFactor: .38 + scale * .52,
              child: Align(
                alignment: data['corner'] == 1 ? Alignment.bottomLeft : Alignment.bottomRight,
                child: Opacity(
                  opacity: opacity,
                  child: AspectRatio(
                    aspectRatio: aspects[aspect] ?? 16 / 9,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: m.photo(0),
                    ),
                  ),
                ),
              ),
            ),
          ),
          _badge('${states[state] ?? states['normal']} · $aspect'),
        ]),
      ),
      group('位置与大小'),
      options('corner', ['右下', '左下']),
      _slider('小窗宽度', scale, 0, 1, 100, (v) {
        data['pipWidthScale'] = v;
        data['pipWidth'] = v;
        m.writeSetting64('setting.pip_width_scale', v);
      }),
      flag('snap', '靠边吸附', true),
      group('场景预览'),
      _chips(states, state, (v) => m.writeSetting64('setting.pip_state', v)),
      group('画面比例'),
      _chips({for (final a in aspects.keys) a: a}, aspect,
          (v) => m.writeSetting64('setting.pip_aspect', v)),
      group('客户端形态'),
      _chips<String>(const {
        'inApp': '应用内悬浮', 'systemPip': '系统画中画', 'desktopTop': '桌面置顶',
      }, m.readSetting64('setting.pip_mode', 'inApp'),
          (v) => m.writeSetting64('setting.pip_mode', v)),
      const SizedBox(height: 12),
      _slider('窗口不透明度', opacity, .45, 1, 55,
          (v) => m.writeSetting64('setting.pip_opacity', (v * 100).round())),
      group('小窗弹幕与迷你字幕'),
      _pipToggle('小窗显示弹幕', 'enablePipDanmaku', 'setting.pip_danmaku'),
      _pipToggle('小窗显示实时字幕', 'enablePipCaptions', 'setting.pip_captions'),
      _pipToggle('小窗弹幕实时翻译', 'enablePipDanmakuTranslate', 'setting.pip_danmaku_translate'),
    ];
  }
}
