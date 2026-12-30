part of 'framework.dart';

const _pipFlags = {
  'danmaku': 'enablePipDanmaku',
  'captions': 'enablePipCaptions',
  'danmaku_translate': 'enablePipDanmakuTranslate',
};

extension _PipScenarios64 on _Frame {
  String get _pipState => readSetting64('setting.pip_state', 'normal');
  String get _pipAspect => readSetting64('setting.pip_aspect', '16:9');
  String get _pipMode => readSetting64('setting.pip_mode', 'inApp');
  bool get _pipDan => readSetting64('setting.pip_danmaku', true);

  Widget _floatingBoard(BuildContext ctx) =>
      miniFeed(ctx, sampleBackground('Favorite'), board: true);

  bool get _isLiveMini => widget.spec.miniPlayer;

  void _pipReturn() => fire(_isLiveMini ? 'stage:main' : 'route.LivePlay');
  void _pipClose() => fire(_isLiveMini ? 'route.Favorite' : 'back');
  void _pipRestore() => _pipSelect('normal');

  void _pipSetPaused(bool next) {
    final changed = paused != next;
    update(() => paused = next);
    if (changed && _isLiveMini) fire('play');
  }

  void _pipSelect(String state) {
    final nextPaused = state == 'paused';
    final playChanged = paused != nextPaused;
    update(() {
      paused = nextPaused;
      writeSetting64('setting.pip_state', state);
    });
    if (playChanged && _isLiveMini) fire('play');
  }

  void _pipToggle(String key, bool enabled) => update(() {
    if (key == 'danmaku') dan = enabled;
    values[_pipFlags[key]!] = enabled;
    writeSetting64('setting.pip_$key', enabled);
  });

  Widget _pipStrip() {
    final t = tokens64;
    Widget chip(String label, bool active, VoidCallback press) => Semantics(
      selected: active,
      button: true,
      child: Material(
        shape: SurfaceScale64.squircle(12),
        color: active ? t.accentSoft : Colors.transparent,
        child: InkWell(
          onTap: press,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: txt(label, size: 12, bold: active,
                color: active ? t.onAccentSoft : t.ink),
          ),
        ),
      ),
    );
    Widget toggle(String key, String label) {
      final bool on = readSetting64('setting.pip_$key', true);
      return chip(label, on, () => _pipToggle(key, !on));
    }

    return LiquidGlassSurface64(
      key: const ValueKey('pip-scenario-bar'),
      overVideo: true,
      borderRadius: 16,
      tintColor: t.surface,
      child: SingleChildScrollView(
        key: const ValueKey('pip-scenario-strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(children: [
          for (final (id, label) in const [
            ('normal', '播放控制'), ('clean', '纯净'), ('paused', '暂停'),
            ('buffering', '缓冲重连'), ('offline', '下播'),
            ('audio', '音频胶囊'), ('docked', '贴边收纳'),
          ])
            chip(label, _pipState == id, () => _pipSelect(id)),
          const VerticalDivider(indent: 9, endIndent: 9),
          for (final ratio in ['16:9', '9:16', '1:1'])
            chip(ratio, _pipAspect == ratio,
                () => update(() => writeSetting64('setting.pip_aspect', ratio))),
          const VerticalDivider(indent: 9, endIndent: 9),
          for (final (id, label) in const [
            ('inApp', '悬浮'), ('systemPip', 'PiP'), ('desktopTop', '置顶'),
          ])
            chip(label, _pipMode == id,
                () => update(() => writeSetting64('setting.pip_mode', id))),
          const VerticalDivider(indent: 9, endIndent: 9),
          toggle('captions', '小窗字幕'),
          toggle('danmaku_translate', '弹幕翻译'),
        ]),
      ),
    );
  }

  Widget _pipButton(IconData icon, String label, VoidCallback press) =>
      SizedBox.square(
        dimension: 40,
        child: IconButton(
          tooltip: label,
          padding: EdgeInsets.zero,
          onPressed: press,
          icon: Icon(icon, size: 20, color: Colors.white),
        ),
      );

  Widget _pipMute() {
    final mute = values['miniMute'] == true;
    return _pipButton(
      mute ? Icons.volume_off_rounded : Icons.volume_up_rounded,
      mute ? '取消静音' : '静音', () {
        update(() => values['miniMute'] = !mute);
        if (_isLiveMini) fire(mute ? 'unmute' : 'mute');
      },
    );
  }

  Widget _pipScene(String state, bool left, double width, double height, Widget resize) {
    final key = ValueKey('pip-state-$state');
    if (state == 'docked') {
      return LiquidGlassSurface64(
        key: key, overVideo: true, tintColor: Colors.black87, borderRadius: 16,
        child: FittedBox(fit: BoxFit.scaleDown, child: Column(children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: widget.reduce ? 1.0 : .35, end: 1),
            curve: Curves.bounceOut,
            duration: const Duration(milliseconds: 950),
            builder: (_, v, child) => Opacity(opacity: v, child: child),
            child: Icon(Icons.circle, size: 9, color: tokens64.liveDot),
          ),
          Icon(left ? Icons.chevron_right : Icons.chevron_left, color: Colors.white),
          const Text('小\n窗', style: TextStyle(color: Colors.white, fontSize: 14)),
        ])),
      );
    }
    if (state == 'audio') {
      return _ru64VideoGlass(tokens64, key: key, radius: 31,
        child: FittedBox(fit: BoxFit.scaleDown, child: Row(children: [
          face(currentRoom ?? 7, radius: 18),
          const SizedBox(width: 6),
          SizedBox(width: 94, child: Column(children: [
            FittedBox(child: txt('仅听声音 · ${_stories[currentRoom ?? 0].$3}',
                color: Colors.white, size: 11, bold: true)),
            const SizedBox(height: 4),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final h in [5, 9, 14, 7, 12, 16, 8, 5, 11, 6])
                Container(width: 3, height: paused ? 3 : h.toDouble(),
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    color: Colors.white70),
            ]),
          ])),
          _pipButton(paused ? AstraIcons.play : Icons.pause_rounded,
              paused ? '继续播放' : '暂停', () => _pipSetPaused(!paused)),
          _pipMute(),
          _pipButton(AstraIcons.full, '恢复画面', _pipRestore),
        ])),
      );
    }
    final normal = state == 'normal';
    final bar = !normal ? 5.0 : height < 150 || width < 240 ? 32.0 : 44.0;
    final scale = math.min(1.0, width / 176);
    return Stack(key: key, fit: StackFit.expand, children: [
      if (state == 'offline')
        ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5),
            child: photo(currentRoom ?? 0))
      else
        sampleFilm(),
      if (normal)
        FittedBox(fit: BoxFit.fill, child: SizedBox(
          width: width / scale, height: height / scale,
          child: _pipControls(width, height, resize),
        )),
      if (normal || state == 'clean') ...[
        if (_pipDan)
          Positioned(left: 4, right: 4, top: bar,
              height: math.min(24, (height - bar * 2) * .4),
              child: _danOverlay(mini: true)),
        if (readSetting64('setting.pip_captions', true))
          Positioned(
            left: 5, right: 5, bottom: bar,
            height: math.min(40, (height - bar * 2) * .6),
            child: IgnorePointer(child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _ru64VideoGlass(tokens64,
                key: const ValueKey('pip-live-captions'),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                child: Column(children: [
                  txt('Look at the snow mountain.', color: Colors.white, size: 12),
                  txt('看远处的雪山。', color: Colors.white, size: 13, bold: true),
                ]),
              ),
            )),
          ),
      ] else
        ColoredBox(color: Colors.black54, child: _pipStatus(state)),
    ]);
  }

  Widget _pipStatus(String state) {
    Widget badge(String label) => _ru64VideoGlass(tokens64,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        child: txt(label, size: 12, color: Colors.white, bold: true));
    return Padding(
      padding: const EdgeInsets.all(6),
      child: FittedBox(fit: BoxFit.scaleDown, child: Column(children: [
        if (state == 'paused') ...[
          IconButton(
            tooltip: '继续播放', onPressed: _pipRestore,
            icon: const Icon(Icons.play_circle_fill_rounded, size: 46, color: Colors.white),
          ),
          badge('已暂停 · 点击继续'),
        ] else if (state == 'buffering') ...[
          SizedBox.square(dimension: 22, child: CircularProgressIndicator(
            strokeWidth: 2, color: Colors.white, value: widget.reduce ? .33 : null,
          )),
          const SizedBox(height: 5),
          badge('弱网缓冲 · 自动重连中 (1/3)'),
          FilledButton(onPressed: _pipRestore, child: const Text('立即重试')),
        ] else ...[
          badge('当前已下播'),
          Row(children: [
            FilledButton(onPressed: () {
              final current = currentRoom ?? 0;
              final next = Iterable.generate(_stories.length - 1,
                  (i) => (current + i + 1) % _stories.length)
                  .where(_subscribed.contains).firstOrNull ?? (current + 1) % _stories.length;
              values['activeRoom'] = next;
              _preferences.watch['activeRoom'] = next;
              _pipRestore();
            }, child: const Text('切下一关注')),
            TextButton(onPressed: _pipClose,
                child: const Text('关闭小窗', style: TextStyle(color: Colors.white))),
          ]),
        ],
      ])),
    );
  }
}
