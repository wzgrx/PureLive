part of 'framework.dart';

extension _FieldControls64 on _Frame {
  num quantize(double value, Map config) {
    final num step = config['step'], low = config['low'], high = config['high'];
    final raw = (low + ((value - low) / step).round() * step).clamp(low, high);
    return step is int ? raw.round() : num.parse(raw.toStringAsFixed(2));
  }

  String pendingHint(
    Map<String, bool> requirements,
    dynamic Function(String) current,
    Map data,
  ) {
    return requirements.entries
            .where((e) => current(e.key) != e.value)
            .map(
              (e) => (e.value ? '开启' : '关闭') + '「' + data[e.key]['title'] + '」',
            )
            .join('，') +
        '后可调整';
  }

  Widget? optionMark(String id, Map config, String label) {
    final palette = config['colors'] as List?;
    if (palette != null) {
      final String hex = palette[(config['options'] as List).indexOf(label)];
      final swatch = Color(0xff000000 | int.parse(hex.substring(1), radix: 16));
      return Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: swatch,
          shape: BoxShape.circle,
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.9),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: swatch.withValues(alpha: 0.28),
              blurRadius: 6,
              offset: const Offset(0, 1),
            ),
          ],
        ),
      );
    }
    if (id == 'setting.prefer_platform') {
      final pair = _sources64.entries
          .where((e) => e.value == label)
          .firstOrNull;
      return pair == null ? null : siteMark(pair.key);
    }
    if (id == 'setting.theme_mode') {
      return Icon(
        label == '浅色'
            ? Icons.light_mode_outlined
            : label == '深色'
            ? Icons.dark_mode_outlined
            : Icons.brightness_auto_outlined,
        size: 20,
      );
    }
    return null;
  }

  Widget optionScene(Widget child, {double limit = 380}) => Padding(
    padding: const EdgeInsets.all(14),
    child: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: limit),
        child: ClipPath(
          clipper: ShapeBorderClipper(
            shape: SurfaceScale64.squircle(SurfaceScale64.control),
          ),
          child: child,
        ),
      ),
    ),
  );
  Widget lookSample(
    BuildContext context,
    String key,
    dynamic value,
    bool enabled,
  ) {
    final t64 = PureLiveTokens64.of(context);
    if (key == 'setting.liquid_glass' || key == 'setting.liquid_glass_frost') {
      final active = (key == 'setting.liquid_glass' ? value == true : enabled);
      final strength = key == 'setting.liquid_glass'
          ? 0.5
          : (value as num) / 100;
      final barRadius = active ? 24.0 : 12.0;
      final bar = LiquidGlassSurface64(
        enabled: active,
        borderRadius: barRadius,
        frost: strength,
        blurSigma: 4 + 12 * strength,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              for (final name in ['Favorite', 'Popular', 'Areas', 'RecordPage'])
                Expanded(
                  child: DecoratedBox(
                    decoration: name == 'Favorite'
                        ? ShapeDecoration(
                            color: t64.accentSoft,
                            shape: SurfaceScale64.squircle(
                              active ? 18 : 10,
                            ),
                          )
                        : const BoxDecoration(),
                    child: SizedBox(
                      height: 42,
                      child: Center(
                        child: Icon(
                          name == 'Favorite' ? _dest[name]!.$3 : _dest[name]!.$2,
                          color: name == 'Favorite' ? t64.accent : t64.ink,
                          size: 21,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      return optionScene(
        SizedBox(
          height: 118,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image(image: img('fly_9.jpg'), fit: BoxFit.cover),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(padding: const EdgeInsets.all(12), child: bar),
              ),
            ],
          ),
        ),
      );
    }
    if (key == 'setting.video_fit' || key == 'setting.portrait_display') {
      final label = StudioVideoModes64.settingLabel(key, value);
      final vertical = key == 'setting.portrait_display';
      // Short split tablet layouts still need six full touch rows and a
      // visible bottom inset. Reduce the sample, never the hit targets.
      final compactSample = settingsRail && !b.desktop && b.height < 800;
      final mode = StudioVideoModes64.portrait.entries
          .where((entry) => entry.value == label)
          .firstOrNull;
      return optionScene(
        AspectRatio(
          aspectRatio: vertical ? 9 / 16 : 2.25,
          child: _fitSample64(
            img('fly_2.jpg'),
            index: StudioVideoModes64.labels.indexOf(label),
            portrait: vertical ? mode?.key ?? 'ambient' : null,
          ),
        ),
        limit: vertical ? 108 : (compactSample ? 306 : 380),
      );
    }
    if (key == 'setting.main_spacing' || key == 'setting.cross_spacing') {
      final vertical = key == 'setting.main_spacing';
      final gap = (value as num).toDouble();
      return optionScene(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int j = 0; j < 2; j++) ...[
              if (j == 1) SizedBox(height: vertical ? gap : 6),
              Row(
                children: [
                  for (int i = 0; i < 2; i++) ...[
                    if (i == 1) SizedBox(width: vertical ? 6 : gap),
                    Expanded(
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: ShapeDecoration(
                          shape: SurfaceScale64.squircle(
                            10,
                            side: BorderSide(
                              color: t64.cardHairline,
                              width: t64.borderWidth,
                            ),
                          ),
                        ),
                        child: ClipPath(
                          clipper: ShapeBorderClipper(
                            shape: SurfaceScale64.squircle(10),
                          ),
                          child: AspectRatio(
                            aspectRatio: 2.12,
                            child: Image(
                              image: img(_channelData[2 * j + i].$1 + '.jpg'),
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      );
    }
    final ratio = key == 'setting.text_scale' ? (value as num) / 100 : 1.0;
    return optionScene(
      DecoratedBox(
        decoration: ShapeDecoration(
          color: t64.surfaceSecondary,
          shape: SurfaceScale64.squircle(
            SurfaceScale64.control,
            side: BorderSide(color: t64.cardHairline, width: t64.borderWidth),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              txt(
                '风起雪山，等日照金山',
                size: 16 * ratio,
                bold: true,
                lines: 2,
                color: t64.ink,
              ),
              const SizedBox(height: 5),
              _s64TabText(
                '阿岚在路上  ·  18.6 万人气',
                size: 13 * ratio,
                color: t64.inkMuted,
                lines: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> specialSetting(
    BuildContext context,
    String id,
    Map cfg,
    Map data,
    dynamic value,
    bool enabled,
  ) {
    final t64 = PureLiveTokens64.of(context);
    switch (cfg['kind']) {
      case 'status':
        return [ListTile(title: txt(value, size: 14, color: t64.inkMuted))];
      case 'order':
        return [navigationOrder(id, List<String>.from(value))];
      case 'radio':
        final field = cfg['field'];
        final members = data.keys.cast<String>().where(
          (k) =>
              k.startsWith('setting.') &&
              data[k]['config']?['field'] == field &&
              data[k]['config']?['kind'] == 'radio',
        );
        return [
          for (final key in members)
            ListTile(
              title: txt(data[key]['title'], lines: 2, bold: true, color: t64.ink),
              subtitle: txt(
                data[key]['config']['help'],
                lines: 3,
                size: 12,
                color: t64.inkMuted,
              ),
              trailing: Icon(
                (values[field] ?? id) == key
                    ? Icons.check_circle_rounded
                    : Icons.circle_outlined,
                color: (values[field] ?? id) == key
                    ? t64.accent
                    : t64.inkSubtle,
                size: 20,
              ),
              onTap: () => update(() => values[field] = key),
            ),
        ];
      case 'action':
        if (id == 'setting.audience_platforms') {
          return [
            for (final station in [
              'bilibili',
              'douyin',
              'huya',
              'douyu',
              'twitch',
            ])
              SwitchListTile.adaptive(
                secondary: siteMark(station),
                title: txt(_sources64[station] ?? station, color: t64.ink),
                value: values['count:' + station] ?? false,
                onChanged: (v) => update(() => values['count:' + station] = v),
              ),
          ];
        }
        if (id == 'setting.refresh_covers_now') {
          return [
            ListTile(
              leading: Icon(
                values['covers'] == true
                    ? Icons.check_rounded
                    : Icons.refresh_rounded,
                color: values['covers'] == true ? t64.success : t64.accent,
              ),
              title: txt(
                values['covers'] == true ? '封面预览已刷新' : '刷新封面预览',
                color: t64.ink,
              ),
              onTap: () => update(() => values['covers'] = true),
            ),
          ];
        }
    }
    const previewKeys = {
      'setting.danmaku_font_size',
      'setting.danmaku_opacity',
      'setting.danmaku_font_weight',
      'setting.pip_size',
      'setting.pip_opacity',
      'setting.pip_weight',
      'setting.pip_color',
    };
    if (previewKeys.contains(id)) {
      final num opacity = id.endsWith('opacity') ? value : 100;
      final num size = id.endsWith('size') ? value : 17;
      final num weight = id.endsWith('weight') ? value : 500;
      final ink = id == 'setting.pip_color'
          ? Color(
              0xff000000 |
                  int.parse(
                    (cfg['colors'][(cfg['options'] as List).indexOf(value)]
                            as String)
                        .substring(1),
                    radix: 16,
                  ),
            )
          : Colors.white;
      return [
        Padding(
          padding: const EdgeInsets.all(12),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xff0f1726), Color(0xff18263d)],
              ),
              shape: SurfaceScale64.squircle(
                SurfaceScale64.control,
                side: BorderSide(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 0.85,
                ),
              ),
            ),
            child: Container(
              constraints: const BoxConstraints(minHeight: 88),
              padding: const EdgeInsets.all(14),
              alignment: Alignment.center,
              child: Text(
                '今天的云好漂亮',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight:
                      FontWeight.values[(weight / 100).round().clamp(1, 9) - 1],
                  fontSize: size.toDouble(),
                  color: ink.withValues(alpha: enabled ? opacity / 100 : .4),
                  shadows: const [
                    Shadow(color: Color(0x88000000), blurRadius: 6),
                  ],
                ),
              ),
            ),
          ),
        ),
      ];
    }
    return [];
  }

  Widget tvSwitch(
    BuildContext context,
    String id,
    String name,
    String hint,
    Map data,
  ) {
    final t64 = PureLiveTokens64.of(context);
    Widget command(
      String key,
      String text,
      VoidCallback invoke, {
      bool primary = false,
    }) {
      final focus = values['tv-focus'] ?? id;
      final on = values[key] ?? data[key]['config']['initial'] == true;
      final active = key == focus;
      final icon = primary ? Icons.tv_rounded : Icons.tune_rounded;
      final cardShape = SurfaceScale64.squircle(
        SurfaceScale64.card,
        side: BorderSide(
          color: active ? Colors.white : t64.cardHairline,
          width: active ? 2.2 : t64.borderWidth,
        ),
      );
      final button = DecoratedBox(
        decoration: ShapeDecoration(
          shape: SurfaceScale64.squircle(SurfaceScale64.card),
          shadows: active
              ? [
                  BoxShadow(
                    color: t64.accent.withValues(alpha: 0.32),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: active ? t64.accentSoft : t64.surface,
          shape: cardShape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            autofocus: primary,
            onFocusChange: (isFocused) {
              if (isFocused && mounted && values['tv-focus'] != key)
                update(() => values['tv-focus'] = key);
              if (!isFocused && mounted && values['tv-focus'] == key)
                update(() => values['tv-focus'] = '');
            },
            onTap: invoke,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 27,
                    color: active ? t64.onAccentSoft : t64.inkMuted,
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: txt(
                      text,
                      bold: true,
                      size: 21,
                      lines: 2,
                      color: active ? t64.onAccentSoft : t64.ink,
                    ),
                  ),
                  ExcludeFocus(
                    child: IgnorePointer(
                      child: Switch(value: on, onChanged: (_) => invoke()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: individual(
          'option:' + key,
          text,
          icon,
          invoke,
          button,
          active: on,
          words: true,
        ),
      );
    }

    void toggle(String key) {
      update(() {
        final old = values[key] ?? data[key]['config']['initial'] == true;
        values[key] = !old;
        if (!old && key == 'setting.compat_mode')
          values['setting.hardware_decoding'] = false;
        if (!old && key == 'setting.hardware_decoding')
          values['setting.compat_mode'] = false;
      });
    }

    return frame(
      context,
      '播放与解码',
      Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowDown): NextFocusIntent(),
          SingleActivator(LogicalKeyboardKey.arrowUp): PreviousFocusIntent(),
          SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        },
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 970),
            child: ListView(
              primary: false,
              shrinkWrap: true,
              padding: const EdgeInsets.all(32),
              children: [
                txt('视频输出', bold: true, size: 28, color: t64.ink),
                const SizedBox(height: 18),
                command(id, name, () => toggle(id), primary: true),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                  child: txt(hint, size: 18, color: t64.inkMuted, lines: 3),
                ),
                for (final key in [
                  'setting.hardware_decoding',
                  'setting.compat_mode',
                ])
                  command(key, data[key]['title'], () => toggle(key)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: txt(
                    '兼容模式和硬解码只能开启一项。',
                    size: 17,
                    lines: 2,
                    color: t64.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget navigationOrder(String id, List<String> order) {
    final hidden = Set<String>.from(values['hidden:' + id] ?? const []);
    void move(int from, int to) {
      if (from == to || to < 0 || to >= order.length) return;
      update(() {
        final copy = List.of(order);
        copy.insert(to, copy.removeAt(from));
        values[id] = copy;
      });
    }

    return ReorderableListView.builder(
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: order.length,
      onReorderItem: move,
      itemBuilder: (ctx, i) {
        final t64 = PureLiveTokens64.of(ctx);
        final name = order[i];
        final shown = !hidden.contains(name);
        return Row(
          key: ValueKey('bar:' + name),
          children: [
            ReorderableDragStartListener(
              index: i,
              child: SizedBox.square(
                dimension: 44,
                child: Icon(
                  Icons.drag_indicator_rounded,
                  size: 20,
                  color: t64.inkSubtle,
                ),
              ),
            ),
            SizedBox(
              width: 22,
              child: _s64TabText(
                '${i + 1}',
                size: 12,
                bold: true,
                color: shown ? t64.accent : t64.inkSubtle,
              ),
            ),
            Expanded(
              child: txt(
                name,
                lines: 2,
                bold: shown,
                color: shown ? t64.ink : t64.inkMuted,
              ),
            ),
            IconButton(
              tooltip: '上移' + name,
              onPressed: i == 0 ? null : () => move(i, i - 1),
              icon: const Icon(Icons.keyboard_arrow_up_rounded),
            ),
            IconButton(
              tooltip: '下移' + name,
              onPressed: i + 1 == order.length ? null : () => move(i, i + 1),
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
            Switch.adaptive(
              value: shown,
              onChanged: shown && hidden.length + 1 == order.length
                  ? null
                  : (v) => update(() {
                      if (v) {
                        hidden.remove(name);
                      } else {
                        hidden.add(name);
                      }
                      values['hidden:' + id] = hidden;
                    }),
            ),
            const SizedBox(width: 10),
          ],
        );
      },
    );
  }
}
