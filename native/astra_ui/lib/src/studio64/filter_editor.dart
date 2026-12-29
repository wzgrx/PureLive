part of 'framework.dart';

extension _Filters64 on _Frame {
  // Restore the intended control after text scale, density and platform
  // switches have been laid out. A raw page offset can bisect a switch.
  Widget moderationAnchor(Widget child, {required bool active}) {
    if (!active) return child;
    return Builder(
      builder: (here) {
        if (values['moderationAligned'] != true) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                !here.mounted ||
                values['moderationAligned'] == true)
              return;
            values['moderationAligned'] = true;
            Scrollable.ensureVisible(here);
          });
        }
        return child;
      },
    );
  }

  Widget filters(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final shield = b.id == 'route.SettingsDanmuShield';
    final split = b.width >= 680 && widget.fontScale * b.scale < 1.65;
    final short = b.height < 460;
    final follow = b.stage.startsWith('scroll');
    final rows = <Widget>[], preview = <Widget>[];
    final ink = t64.inkMuted;
    Widget heading(String label) => _s64Heading(
      ctx,
      label,
      padding: EdgeInsets.only(top: short ? 9 : 14, bottom: short ? 5 : 8),
    );
    void section(String label, List<Widget> controls, {bool anchor = false}) {
      rows.addAll([
        moderationAnchor(heading(label), active: anchor),
        _s64Group(ctx, controls),
      ]);
    }

    if (shield) {
      final Set<String> blocked = values['filters'] ??= <String>{
        '重复广告',
        '抽奖提醒',
      };
      final String? removed = values['removedKeyword'];
      void add() {
        final input = importField.text.trim();
        update(() {
          if (input.isEmpty ||
              blocked.any(
                (word) => word.toLowerCase() == input.toLowerCase(),
              )) {
            values['filterError'] = input.isEmpty ? '请输入关键词' : '关键词已存在';
            return;
          }
          blocked.add(input);
          importField.clear();
          values.remove('removedKeyword');
          values.remove('filterError');
        });
      }

      void undo() {
        if (removed == null) return;
        update(() {
          final entries = blocked.toList();
          entries.insert(values['removedIndex'], removed);
          blocked
            ..clear()
            ..addAll(entries);
          values.remove('removedKeyword');
          values.remove('filterError');
        });
      }

      final input = TextField(
        key: const ValueKey('moderation-input'),
        controller: importField,
        maxLength: 40,
        onSubmitted: (_) => add(),
        onChanged: (_) {
          if (values['filterError'] != null)
            update(() => values.remove('filterError'));
        },
        style: TextStyle(fontSize: 14, color: t64.ink),
        decoration: InputDecoration(
          hintText: '输入关键词',
          hintStyle: TextStyle(color: t64.inkSubtle, fontSize: 14),
          errorText: values['filterError'],
          counterText: '',
          errorMaxLines: 2,
          filled: true,
          fillColor: t64.surfaceSecondary,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 13,
            vertical: 13,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(SurfaceScale64.control),
            borderSide: BorderSide(
              color: t64.cardHairline,
              width: t64.borderWidth,
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(SurfaceScale64.control),
            borderSide: BorderSide(
              color: t64.cardHairline,
              width: t64.borderWidth,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(SurfaceScale64.control),
            borderSide: BorderSide(color: t64.accent, width: 1.5),
          ),
          suffixIcon: bitIcon(
            'addKeyword',
            '添加关键词',
            IconButton(
              tooltip: '添加关键词',
              color: t64.accent,
              onPressed: add,
              icon: const Icon(Icons.add_circle_rounded),
            ),
          ),
        ),
      );
      preview.addAll([
        zoneHost(
          1,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading('关键词屏蔽'),
              input,
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: txt(
                        '仅用于预览，忽略英文大小写',
                        size: 12,
                        lines: 2,
                        color: ink,
                      ),
                    ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: importField,
                      builder: (_, entry, _) => _s64TabText(
                        '${entry.text.characters.length}/40',
                        size: 12,
                        color: t64.inkSubtle,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(child: heading('已屏蔽 · ${blocked.length}')),
            if (removed != null)
              TextButton.icon(
                key: const ValueKey('moderation-undo'),
                onPressed: undo,
                icon: const Icon(Icons.undo_rounded, size: 17),
                label: const Text('撤销移除'),
              ),
          ],
        ),
        _s64Group(ctx, [
          if (blocked.isEmpty) const ListTile(title: Text('还没有关键词')),
          for (final word in blocked)
            ListTile(
              key: ValueKey('keyword:$word'),
              minTileHeight: 48,
              minVerticalPadding: 4,
              title: Text(word),
              trailing: IconButton(
                tooltip: '移除「$word」',
                color: ink,
                onPressed: () => update(() {
                  values['removedIndex'] = blocked.toList().indexOf(word);
                  values['removedKeyword'] = word;
                  blocked.remove(word);
                  values.remove('filterError');
                }),
                icon: const Icon(
                  Icons.remove_circle_outline_rounded,
                  size: 20,
                ),
              ),
            ),
        ]),
      ]);
      section('过滤方式', [
        setting('使用平台屏蔽规则+', icon: Icons.shield_outlined),
        moderationAnchor(
          setting('合并相似弹幕+', icon: Icons.filter_list_rounded),
          active: short && follow,
        ),
        setting('隐藏礼物消息-', icon: Icons.card_giftcard_outlined),
      ]);
      section('用户管理', [
        ExpansionTile(
          key: const ValueKey('moderation-users'),
          leading: Icon(Icons.person_off_outlined, size: 20, color: t64.accent),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          shape: const Border(),
          collapsedShape: const Border(),
          title: const Text('已屏蔽用户'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _s64Pill(
                ctx,
                '0',
                bg: t64.surfaceSecondary,
                fg: t64.inkMuted,
                borderColor: t64.hairline,
                fontSize: 11.5,
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              ),
              const SizedBox(width: 6),
              Icon(
                (values['usersOpen'] ?? follow)
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                color: t64.inkSubtle,
              ),
            ],
          ),
          initiallyExpanded: follow,
          onExpansionChanged: (on) => update(() => values['usersOpen'] = on),
          children: const [
            ListTile(title: Text('尚未屏蔽用户'), subtitle: Text('长按弹幕即可屏蔽发送者。')),
          ],
        ),
      ], anchor: !short && follow);
    } else {
      double value(String key, double initial) =>
          (values[key] as num?)?.toDouble() ?? initial;
      Widget slider(
        String name,
        double min,
        double max,
        int divisions,
        double start,
        String unit,
      ) {
        final v = value(name, start).clamp(min, max);
        return Padding(
          padding: EdgeInsets.fromLTRB(15, short ? 7 : 10, 12, 0),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: t64.ink,
                      ),
                    ),
                  ),
                  _s64Pill(
                    ctx,
                    '${v.round()}$unit',
                    fontSize: 12,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2.5,
                    ),
                  ),
                ],
              ),
              Slider(
                key: ValueKey('chat-slider:$name'),
                value: v,
                min: min,
                max: max,
                divisions: divisions,
                semanticFormatterCallback: (x) => '$name ${x.round()}$unit',
                onChanged: (x) => update(() {
                  values[name] = x;
                  values['customStyle'] = true;
                }),
              ),
            ],
          ),
        );
      }

      final size = value('字号', 16), opacity = value('不透明度', 100);
      final bool active = values['显示弹幕+'] ?? true;
      final bool custom = values['customStyle'] ?? false;
      final bool outline = values['文字描边+'] ?? true;
      final bool heavy = values['粗体弹幕+'] ?? true;
      final int run = values['sampleRun'] ?? 0;
      final bool canAnimate = !MediaQuery.disableAnimationsOf(ctx) && active;
      void play() => update(() => values['sampleRun'] = run + 1);
      final speed = value('滚动速度', 120);
      final sample = Text(
        active ? '今天的风景真好' : '弹幕已关闭',
        key: const ValueKey('chat-preview-text'),
        maxLines: 1,
        style: TextStyle(
          fontSize: active ? size : 14,
          color: Colors.white.withValues(alpha: active ? opacity / 100 : 1),
          fontWeight: heavy ? FontWeight.w600 : FontWeight.w400,
          shadows: outline
              ? const [Shadow(color: Colors.black, blurRadius: 4)]
              : null,
        ),
      );
      final previewImage = _s64Card(
        ctx,
        radius: SurfaceScale64.card,
        child: SizedBox(
          height: short ? 92 : 136,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image(image: img('fly_2.jpg'), fit: BoxFit.cover),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x40070B14), Color(0x66070B14)],
                  ),
                ),
              ),
              LayoutBuilder(
                builder: (_, limits) {
                  final y = -1 + value('显示范围', 60) / 100;
                  if (run == 0 || !canAnimate)
                    return Align(alignment: Alignment(0, y), child: sample);
                  return TweenAnimationBuilder<double>(
                    key: ValueKey('chat-play-$run'),
                    duration: Duration(
                      milliseconds: (limits.maxWidth * 1000 / speed).round(),
                    ),
                    tween: Tween(begin: 1, end: -1),
                    child: sample,
                    onEnd: () => update(() => values['sampleRun'] = 0),
                    builder: (_, x, child) =>
                        Align(alignment: Alignment(x, y), child: child),
                  );
                },
              ),
              if (canAnimate)
                Align(
                  alignment: Alignment.bottomRight,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: const Color(0x990D121C),
                        shape: SurfaceScale64.squircle(
                          12,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.2),
                            width: 0.5,
                          ),
                        ),
                      ),
                      child: bitIcon(
                        'playChatSample',
                        '播放滚动示例',
                        IconButton(
                          tooltip: '播放滚动示例',
                          onPressed: play,
                          icon: const Icon(
                            Icons.play_circle_outline_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      final preset = looseSegments(
        ['均衡', '清晰', '轻量'],
        custom ? -1 : tab,
        (i) => update(() {
          tab = i;
          values['customStyle'] = false;
          values['字号'] = [16, 20, 14][i];
          values['不透明度'] = [100, 100, 70][i];
          values['显示范围'] = [60, 80, 40][i];
          values['滚动速度'] = [120, 100, 140][i];
        }),
        keyPrefix: 'chat-preset-',
      );
      preview.addAll([
        heading('画面预览'),
        previewImage,
        zoneHost(
          1,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [heading(custom ? '样式 · 自定义' : '样式预设'), preset],
          ),
        ),
        const SizedBox(height: 10),
        _s64Group(ctx, [
          setting('显示弹幕+', icon: AstraIcons.dan),
          setting(
            '屏蔽管理',
            hint: '关键词、用户与平台规则',
            icon: Icons.shield_outlined,
            to: 'route.SettingsDanmuShield',
          ),
        ]),
      ]);
      final scrollStyles = b.stage == 'scroll1' && (short || split);
      final includeOpacity = split && b.height >= 720;
      section('外观与范围', [
        slider('字号', 12, 30, 18, 16, ' px'),
        moderationAnchor(
          slider('不透明度', 20, 100, 16, 100, '%'),
          active: scrollStyles && includeOpacity,
        ),
        moderationAnchor(
          slider('显示范围', 20, 100, 8, 60, '%'),
          active: scrollStyles && !includeOpacity,
        ),
        slider('滚动速度', 40, 240, 20, 120, ' px/s'),
      ], anchor: !short && !split && b.stage == 'scroll1');
      section('消息与互动', [
        setting('显示主播徽章+', icon: Icons.verified_outlined),
        setting('显示礼物消息+', icon: Icons.card_giftcard_outlined),
        setting('显示本地弹幕+', icon: AstraIcons.dan),
        setting('合并相似弹幕+', icon: Icons.filter_list_rounded),
      ], anchor: b.stage == 'scroll2');
      final badges = values['显示主播徽章+'] != false;
      final gifts = values['显示礼物消息+'] != false;
      final localVisible = values['显示本地弹幕+'] != false;
      final merge = values['合并相似弹幕+'] != false;
      final example = _s64Group(ctx, [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [
                  if (badges)
                    Icon(
                      Icons.verified_rounded,
                      key: const ValueKey('chat-badge'),
                      size: 16,
                      color: t64.accent,
                    ),
                  txt('阿岚在路上', bold: true, color: t64.accent, size: 13),
                  Text('早上好，日照金山！', style: TextStyle(color: t64.ink)),
                ],
              ),
              if (gifts)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _s64TabText('海风  送出星光 × 5', size: 13, color: ink),
                ),
              if (localVisible)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: txt('仅自己可见  期待下一站', size: 13, color: ink),
                ),
              const SizedBox(height: 8),
              Text(
                merge ? '雪松  画面好清晰  × 2' : '雪松  画面好清晰\n雪松  画面好清晰',
                style: TextStyle(
                  fontSize: 13,
                  color: ink,
                  height: 1.6,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ]);
      final showMessages = split && !short ? preview : rows;
      showMessages.addAll([heading('消息预览'), example]);
      section('高级设置', [
        setting('粗体弹幕+', icon: Icons.format_bold_rounded, hint: '调整画面上弹幕的字重'),
        setting(
          '文字描边+',
          icon: Icons.format_color_text_rounded,
          hint: '在高亮背景上增强文字对比度',
        ),
      ]);
    }
    Widget pane(List<Widget> list, {bool tracked = true}) =>
        SingleChildScrollView(
          key: ValueKey(tracked ? 'moderation-body' : 'moderation-preview'),
          primary: false,
          controller: tracked ? subpageScroll : null,
          // Leave enough trailing scroll space for a complete control at
          // the top of a split pane when opening a subsection directly.
          padding: EdgeInsets.fromLTRB(
            inset,
            0,
            inset,
            tracked && split && follow ? (short ? 48 : 96) : 22,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: list,
          ),
        );
    return frame(
      ctx,
      b.title,
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: split
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: pane(preview, tracked: false)),
                    Expanded(child: pane(rows)),
                  ],
                )
              : pane([...preview, ...rows]),
        ),
      ),
      hasToolRegion: true,
    );
  }
}
