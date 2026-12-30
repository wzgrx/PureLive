part of 'framework.dart';

extension _WallExamples64 on _Frame {
  void toggleWallPause() {
    final source = sources[multiCell];
    if (source >= 0) {
      update(() => writeSetting64(wallKey('paused'), !held(source)));
    }
  }

  void setWallVolume(double value) =>
      update(() => writeSetting64(wallKey('volume'), value));

  Widget wallSound(BuildContext context) {
    const gains = ['0 dB', '+3 dB', '+6 dB', '+9 dB', '+12 dB'];
    final key = wallKey('gain');
    final int gain = readSetting64(key, 0);
    return Row(
      children: [
        Expanded(
          child: Slider(
            key: const ValueKey('wall-volume'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            value: wallVolume,
            semanticFormatterCallback: (v) => '单格音量 ${(v * 100).round()}%',
            onChanged: setWallVolume,
          ),
        ),
        _ru64TabularTxt('${(wallVolume * 100).round()}%', size: 12),
        TextButton(
          key: const ValueKey('wall-gain'),
          onPressed: () async {
            final next = await shortChoice(context, '音量增益', gains, gain);
            if (mounted && next != null) {
              update(() => writeSetting64(key, next));
            }
          },
          child: Text('增益 ${gains[gain]}', style: const TextStyle(fontSize: 12)),
        ),
      ],
    );
  }

  void flipWall() {
    update(() {
      final pair = sources;
      final other = multiCell == 0 ? 1 : multiCell;
      final v = pair[0];
      pair[0] = pair[other];
      pair[other] = v;
      if (multiAudio == other)
        values['audioCell'] = 0;
      else if (multiAudio == 0)
        values['audioCell'] = other;
      values['cell'] = 0;
    });
  }

  Widget wallTools(BuildContext ctx) {
    final kind = b.kind;
    final overlay = {
      'overlay',
      'presets',
      'wallStyle',
      'scope',
      'wallNumber',
      'border',
      'swap',
    }.contains(kind);
    values.putIfAbsent('wallMode', () => overlay ? 2 : 0);
    values.putIfAbsent('cell', () => 1);
    values.putIfAbsent('audioCell', () => unit == 'multiMute' ? -1 : 0);
    if (unit == 'multiSwap' && values['swapped'] == null) {
      values['sources'] = <int>[1, 0, 2, 3];
      values['swapped'] = true;
    }
    if (multiFull) return roomWall(ctx);
    final sided = b.width >= 640 && b.width > b.height * .97;
    final title = switch (unit) {
      'aspect' when b.id == 'ui.multi.aspect' => '第${multiCell + 1}格 · 本画面比例',
      'multiSwap' => '交换主辅画面',
      'multiMute' => '全局静音',
      'wallDetach' => '外接屏已断开',
      _ => utilityTitle,
    };
    final tokens = PureLiveTokens64.of(ctx);
    final cmds = wallCommands(ctx);
    final palette = Material(
      color: tokens.surface,
      child: Column(
        children: [
          PanelTitle64(title, close: () => fire('back')),
          if (kind != 'multiPick')
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 0, 13, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '选中 ${multiCell + 1} 号画面',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: tokens.ink,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      backgroundColor: multiAudio < 0
                          ? tokens.surfaceSecondary
                          : tokens.accentSoft,
                      foregroundColor: multiAudio < 0
                          ? tokens.inkMuted
                          : tokens.onAccentSoft,
                      shape: SurfaceScale64.squircle(10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                    ),
                    icon: Icon(
                      multiAudio < 0
                          ? Icons.volume_off_outlined
                          : Icons.volume_up_rounded,
                      size: 16,
                    ),
                    label: Text(
                      multiAudio < 0 ? '全部静音' : '声音 ${multiAudio + 1}',
                      style: const TextStyle(
                        fontFeatures: [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                    onPressed: () => setU(
                      'audioCell',
                      multiAudio == multiCell ? -1 : multiCell,
                    ),
                  ),
                ],
              ),
            ),
          Divider(height: 1, thickness: tokens.borderWidth, color: tokens.hairline),
          Expanded(child: cmds),
          if (values['hint'] != null || values['problem'] != null)
            feedbackLine(),
        ],
      ),
    );
    final view = wall(ctx, sided);
    if (sided) {
      final pane = SizedBox(width: math.min(364, b.width * .4), child: palette);
      return Row(
        children: [
          if (widget.hand) pane,
          Expanded(child: view),
          if (!widget.hand) pane,
        ],
      );
    }
    return Column(
      children: [
        SizedBox(height: math.min(b.height * .45, b.width * .61), child: view),
        Expanded(child: palette),
      ],
    );
  }

  Widget wallCommands(BuildContext ctx) {
    final k = b.kind;
    final names = b.items;
    if (k == 'multiPick') return chooser(ctx);
    final source = sources[multiCell];
    if (unit == 'multiMute')
      return scroll([
        helpU('选中画面与出声画面分别管理。'),
        actionU(
          multiAudio < 0 ? '恢复选中画面声音' : '全部静音',
          multiAudio < 0 ? Icons.volume_up_rounded : Icons.volume_off_rounded,
          onTap: () => setU('audioCell', multiAudio < 0 ? multiCell : -1),
        ),
        for (int i = 0; i < cellCount; i++)
          actionU(
            '${i + 1} · ' + _stories[sources[i]].$3,
            Icons.volume_up_rounded,
            sub: multiAudio == i ? '正在出声' : '静音',
            onTap: () => setU('audioCell', i),
          ),
      ]);
    if (k == 'restoreWall')
      return scroll([
        helpU(advice.replaceAll('{count}', '4')),
        OutlinedButton(onPressed: () => fire('back'), child: const Text('不恢复')),
        FilledButton(
          onPressed: () => fire('route.Multiview'),
          child: const Text('恢复 4 个房间'),
        ),
      ]);
    if (k == 'detach')
      return scroll([
        helpU('外接显示器已断开，画面回到当前窗口。', warn: true),
        actionU(
          '重新选择',
          Icons.desktop_windows_outlined,
          onTap: () => fire('ui.multi.projection'),
        ),
      ]);
    if (k == 'wallNumber') {
      final tokens = PureLiveTokens64.of(ctx);
      final int pct = values['percent'] ??= 30;
      void resize(int n) {
        values['percent'] = n;
        fillU('自定百分比', '$n');
      }
      return scroll([
        Row(
          children: [
            Expanded(child: note('辅助画面宽度')),
            NumberFlow64(
              text: '$pct%',
              throttle: Duration.zero,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: tokens.accent,
              ),
            ),
          ],
        ),
        Slider(
          value: pct.toDouble(),
          min: 10,
          max: 45,
          divisions: 35,
          onChanged: (v) => resize(v.round()),
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final n in names)
              ChoiceChip(
                label: Text(
                  '$n%',
                  style: const TextStyle(
                    fontFeatures: [ui.FontFeature.tabularFigures()],
                  ),
                ),
                selected: n == '$pct',
                onSelected: (_) => resize(int.parse(n)),
              ),
          ],
        ),
        inputU('自定百分比', '$pct', number: true),
        FilledButton(
          onPressed: () {
            final n = int.tryParse(draft('自定百分比', '$pct')) ?? 0;
            if (n < 10 || n > 45) {
              setU('problem', '请输入 10 至 45');
              return;
            }
            resize(n);
          },
          child: const Text('应用'),
        ),
      ]);
    }
    if (k == 'border')
      return scroll([
        note('边框颜色'),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final c in [
              colors.primary,
              Colors.white,
              Colors.orange,
              Colors.pinkAccent,
              Colors.teal,
            ])
              IconButton(
                onPressed: () => setU('border', c),
                tooltip: '选择色样',
                icon: Icon(
                  (values['border'] ?? colors.primary) == c
                      ? Icons.check_circle
                      : Icons.circle,
                  color: c,
                  size: 33,
                ),
              ),
          ],
        ),
        TextButton(
          onPressed: () => setU('border', colors.primary),
          child: const Text('跟随主题'),
        ),
      ]);
    if (k == 'swap' || k == 'overlay' || k == 'presets' || k == 'wallStyle') {
      return scroll([
        actionU('交换主辅画面', Icons.swap_horiz_rounded, onTap: flipWall),
        if (k == 'presets') ...[
          note('排布方式'),
          for (final (i, label) in names.indexed)
            actionU(
              label,
              Icons.view_quilt_rounded,
              onTap: () => update(() {
                values['preset'] = i;
                values.remove('subPosition');
              }),
              trailing: (values['preset'] ?? 0) == i
                  ? Icon(Icons.check, color: colors.primary)
                  : const SizedBox.shrink(),
            ),
        ] else if (k == 'wallStyle') ...[
          actionU(
            '位置',
            Icons.open_with_rounded,
            sub: ['右上角', '左上角', '右下角', '左下角'][values['corner'] ?? 0],
            onTap: () => update(() {
              values['corner'] = ((values['corner'] ?? 0) + 1) % 4;
              values.remove('subPosition');
            }),
          ),
          actionU(
            '形状',
            Icons.rounded_corner_rounded,
            sub: values['square'] == true ? '直角矩形' : '圆角矩形',
            onTap: () => setU('square', values['square'] != true),
          ),
          watchLink('边框颜色'),
          actionU(
            '大小',
            Icons.aspect_ratio_rounded,
            onTap: () => fire('ui.multi.number'),
          ),
        ] else ...[
          watchLink('画面布局'),
          watchLink('外观'),
        ],
        helpU('拖动小画面调整位置，蓝框表示当前选择。'),
      ]);
    }
    if (k == 'multiChoice' || k == 'scope' || k == 'multiMode') {
      final tokens = PureLiveTokens64.of(ctx);
      final aspect = b.id == 'ui.multi.aspect';
      final key = aspect ? 'wall:videoFit:$multiCell' : 'multiOption';
      // A null override follows the global preference. Never shift a stored
      // videoFitIndex by including the follow-global row in the index.
      final selected = aspect ? (values[key] ?? -1) + 1 : values[key] ?? 0;
      return scroll([
        if (advice.isNotEmpty) helpU(advice),
        RoomSettingGroup(
          children: [
            for (final (i, t) in names.indexed)
              ListTile(
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
                selected: selected == i,
                selectedTileColor: tokens.accentSoft,
                title: txt(
                  t,
                  lines: 2,
                  bold: selected == i,
                  color: selected == i ? tokens.onAccentSoft : tokens.ink,
                ),
                leading: Icon(
                  selected == i
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: selected == i ? tokens.accent : tokens.inkSubtle,
                ),
                onTap: () {
                  setU(key, aspect ? (i == 0 ? null : i - 1) : i);
                  if (k == 'multiMode' && i > 0) setU('immersive', true);
                },
              ),
          ],
        ),
      ]);
    }
    return scroll([
      if (b.stage != 'main') note(b.stage == 'scroll1' ? '画面参数' : '更多操作'),
      RoomSettingGroup(
        children: [
          for (final (i, line) in names.indexed)
            if (line == '出声+' && source >= 0)
              actionU(
                line,
                Icons.volume_up_rounded,
                sub: '${(wallVolume * 100).round()}%',
                onTap: () => setWallVolume(math.min(1.0, wallVolume + .1)),
              )
            else if (line == '在此出声')
              actionU(
                '在此出声',
                Icons.volume_up_rounded,
                onTap: () => setU('audioCell', multiCell),
              )
            else if (line == '设为主画面')
              actionU(line, Icons.star_border_rounded, onTap: flipWall)
            else if (line == '切换直播间')
              actionU(
                line,
                AstraIcons.switchRoom,
                onTap: () => fire('ui.multi.picker'),
              )
            else if (line == '暂停')
              actionU(
                held(source) ? '播放' : '暂停',
                held(source) ? AstraIcons.play : Icons.pause_rounded,
                onTap: toggleWallPause,
              )
            else if (line == '移除当前画面' || line == '关闭本格')
              actionU(
                line,
                Icons.remove_circle_outline,
                red: true,
                onTap: () => update(() {
                  sources[multiCell] = -1;
                  if (multiAudio == multiCell) values['audioCell'] = -1;
                }),
              )
            else if (line == '全屏' || line == '全屏画面')
              actionU(
                line,
                AstraIcons.full,
                onTap: () => setU('immersive', true),
              )
            else if (line == '控件位置>底部')
              actionU(
                '控件位置',
                Icons.vertical_align_center,
                sub: pref('controls') == 1 ? '顶部' : '底部',
                onTap: () => mutateItem(
                  () => personal[storageKey('controls')] = 1 - pref('controls'),
                ),
              )
            else if (line.endsWith('+') || line.endsWith('-'))
              optionU(line, i)
            else
              watchLink(line.split('>').first),
        ],
      ),
    ]);
  }
}
