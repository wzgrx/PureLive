part of 'framework.dart';

const _groups64 = <List<int>>[
  [0, 1],
  [2, 3, 4],
  [5, 6, 7],
  [8, 9, 10, 11],
];
const _moreSettings64 = <int, Map<String, String>>{
  1: {'route.Multiview': '多画面同看'},
  3: {
    'route.SettingsDanmuShield': '弹幕屏蔽',
    'translation.settings': '实时字幕与翻译',
    'translation.pinned_settings': '实时字幕顶固预览 · Cat 1–4',
    'translation.companion_host': '桌面 Companion 翻译主机 (18765)',
  },
  4: {'route.RecordPage': '录制中心'},
  5: {'route.SettingsAccount': '平台账号管理'},
  6: {'route.SettingsTags': '标签管理'},
  7: {'route.Iptv': 'IPTV 直播源'},
  8: {
    'route.Backup': '备份与恢复',
    'route.WebDavPage': 'WebDAV',
    'route.RemoteSync': '设备同步',
  },
  9: {'route.PlaybackRemote': '播放遥控', 'route.ScreenMirror': '屏幕镜像'},
  10: {'proxy.hub': '代理订阅与节点 (sing-box)', 'route.Logs': '日志'},
  11: {'route.About': '关于 PureLive', 'route.VersionHistory': '版本历史'},
};

// The app and Studio use the same platform predicates. Explicit catalog
// overrides take precedence, notably for iOS picture-in-picture.
final _settingAvailability64 = {
  for (final item in lookupDirectory) item.id: item.availability,
};

extension _SettingsIndex64 on _Frame {
  bool settingVisible64(String key, Map? record) {
    final condition =
        record?['config']?['astraAvailability'] ??
        _settingAvailability64[key] ??
        '通用';
    return supportsSettingPlatform(b.profile, condition);
  }

  // The catalog names describe its original desktop or mobile view. Use
  // the current host for section titles, breadcrumbs and keyword matching.
  String settingSection64(String label) => switch (label) {
    '分页条（电脑）' => b.desktop ? '分页与列表' : '关注列表',
    '底部导航栏' when b.desktop => '侧边导航栏',
    _ => label,
  };

  // Shared PureLive 6.4 optical primitives for Settings, Journal, Release & Editors.
  // Prefix `_s64` avoids any symbol collision across `part of 'framework.dart'`.
  Widget _s64Group(
    BuildContext context,
    List<Widget> children, {
    double radius = SurfaceScale64.card,
    double dividerIndent = 16,
  }) {
    final t = Theme.of(context);
    final t64 = PureLiveTokens64.of(context);
    final showTopRim = t64.isDark &&
        !t64.highContrast &&
        t64.materiality != MaterialityTier64.solidContrast;
    final content = ListTileTheme(
      data: t.listTileTheme.copyWith(
        titleTextStyle: t.textTheme.bodyLarge?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: t64.ink,
        ),
        subtitleTextStyle: t.textTheme.bodySmall?.copyWith(
          fontSize: 12,
          color: t64.inkMuted,
          height: 1.4,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        horizontalTitleGap: 12,
        iconColor: t64.accent,
        minLeadingWidth: 22,
        minVerticalPadding: 10,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, item) in children.indexed) ...[
            if (i > 0 && item is! Slider && children[i - 1] is! Slider)
              Divider(
                height: 0.75,
                thickness: 0.75,
                indent: dividerIndent,
                endIndent: 16,
                color: t64.hairline.withValues(alpha: t64.isDark ? 0.85 : 0.72),
              ),
            item,
          ],
        ],
      ),
    );
    return Material(
      color: t64.surface,
      clipBehavior: Clip.antiAlias,
      shape: SurfaceScale64.squircle(
        radius,
        side: BorderSide(color: t64.cardHairline, width: t64.borderWidth),
      ),
      surfaceTintColor: Colors.transparent,
      child: showTopRim
          ? Stack(
              fit: StackFit.passthrough,
              children: [
                content,
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 1,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(gradient: t64.topSpecularRim),
                    ),
                  ),
                ),
              ],
            )
          : content,
    );
  }

  Widget _s64Card(
    BuildContext context, {
    required Widget child,
    double radius = SurfaceScale64.card,
    Color? color,
    Color? borderColor,
    bool specular = true,
  }) {
    final t64 = PureLiveTokens64.of(context);
    final showTopRim = specular &&
        t64.isDark &&
        !t64.highContrast &&
        t64.materiality != MaterialityTier64.solidContrast;
    return Material(
      color: color ?? t64.surface,
      clipBehavior: Clip.antiAlias,
      shape: SurfaceScale64.squircle(
        radius,
        side: BorderSide(
          color: borderColor ?? t64.cardHairline,
          width: t64.borderWidth,
        ),
      ),
      surfaceTintColor: Colors.transparent,
      child: showTopRim
          ? Stack(
              fit: StackFit.passthrough,
              children: [
                child,
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 1,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(gradient: t64.topSpecularRim),
                    ),
                  ),
                ),
              ],
            )
          : child,
    );
  }

  Widget _s64Heading(
    BuildContext context,
    String label, {
    EdgeInsetsGeometry padding = const EdgeInsets.only(top: 15, bottom: 8),
  }) {
    final t64 = PureLiveTokens64.of(context);
    return Padding(
      padding: padding,
      child: Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.15,
          color: t64.accent,
          height: 1.35,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _s64TabText(
    String s, {
    double size = 12,
    bool bold = false,
    Color? color,
    int lines = 1,
    TextAlign? align,
  }) => Text(
    s,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    textAlign: align,
    style: TextStyle(
      fontSize: size,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
      color: color ?? colors.onSurface,
      height: 1.35,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    ),
  );

  Widget _s64Pill(
    BuildContext context,
    String label, {
    Color? bg,
    Color? fg,
    Color? borderColor,
    IconData? icon,
    double fontSize = 11.5,
    bool bold = true,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
      horizontal: 8,
      vertical: 3,
    ),
  }) {
    final t64 = PureLiveTokens64.of(context);
    final fill = bg ?? t64.accentSoft;
    final ink = fg ?? t64.onAccentSoft;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: fill,
        shape: SurfaceScale64.squircle(
          8,
          side: BorderSide(
            color: borderColor ?? ink.withValues(alpha: t64.isDark ? 0.24 : 0.16),
            width: 0.75,
          ),
        ),
      ),
      child: Padding(
        padding: padding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: fontSize + 2, color: ink),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
                  color: ink,
                  height: 1.25,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _s64SearchDecoration(
    BuildContext context, {
    required String hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
    bool dense = false,
    EdgeInsetsGeometry? contentPadding,
    double radius = 14,
  }) {
    final t64 = PureLiveTokens64.of(context);
    final br = BorderRadius.circular(radius);
    return InputDecoration(
      prefixIcon: prefixIcon,
      prefixIconColor: t64.inkMuted,
      suffixIcon: suffixIcon,
      suffixIconColor: t64.inkMuted,
      hintText: hintText,
      hintStyle: TextStyle(color: t64.inkSubtle, fontSize: 14),
      filled: true,
      fillColor: t64.surfaceSecondary,
      isDense: dense,
      contentPadding: contentPadding ??
          const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: br,
        borderSide: BorderSide(color: t64.cardHairline, width: t64.borderWidth),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: br,
        borderSide: BorderSide(color: t64.cardHairline, width: t64.borderWidth),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: br,
        borderSide: BorderSide(color: t64.accent, width: 1.5),
      ),
    );
  }

  bool get settingsRail =>
      b.wide && b.width >= 790 && widget.fontScale * b.scale <= 1.45;
  Widget preferences(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final data = b.record['directory'] as Map? ?? const {};
    final filter = settingsSearch.text.trim().toLowerCase();
    final showing = filter.isNotEmpty;
    // This design plate is hosted by route.Settings. Keep the regular
    // directory and standalone setting previews on their original styles.
    final resultPage = widget.spec.id == 'ui.settings.search' && showing;
    final focusedResult =
        (b.kind == 'lookup' || b.id.startsWith('setting.')) &&
        filter == b.title.toLowerCase();
    final split = settingsRail;
    final rail = split && density != 0;
    final sideInset = rail ? math.min(12.0, inset) : inset;
    final railRowHeight = b.desktop ? 36.0 : 44.0;
    final directoryWidth = rail
        ? ((b.width - 78) * .24).clamp(236.0, 252.0).toDouble()
        : math.min(394.0, (b.width - 78) * .40);

    final groups = List<int>.from(personal['groups'] ?? [0, 1, 2, 3]);
    final ids = [for (final group in groups) ..._groups64[group]];
    final short = b.height < 470;
    final paired =
        short && b.width >= 660 && widget.fontScale * b.scale <= 1.18;
    final apple = const {'mac', 'ios', 'iosland', 'ipad'}.contains(b.profile);
    final entries = <String, int>{};
    final configs = <String, Map>{};
    final titles = <String, String>{};
    final scores = <String, int>{};
    final terms = filter.split(RegExp(r'\s+'));
    final matchPattern = resultPage
        ? RegExp(terms.map(RegExp.escape).join('|'), caseSensitive: false)
        : null;
    Widget resultLabel(
      String label, {
      required Color color,
      required double size,
      bool bold = false,
      bool emphasis = true,
    }) {
      final matches = matchPattern?.allMatches(label);
      if (matches == null || matches.isEmpty || !emphasis) {
        return txt(label, size: size, bold: bold, color: color, lines: 2);
      }
      final spans = <InlineSpan>[];
      var offset = 0;
      for (final match in matches) {
        if (match.start > offset)
          spans.add(TextSpan(text: label.substring(offset, match.start)));
        spans.add(
          TextSpan(
            text: match.group(0),
            style: TextStyle(
              color: t64.onAccentSoft,
              backgroundColor: t64.accentSoft,
              fontWeight: FontWeight.w700,
            ),
          ),
        );
        offset = match.end;
      }
      if (offset < label.length)
        spans.add(TextSpan(text: label.substring(offset)));
      return Text.rich(
        TextSpan(children: spans),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
          height: 1.4,
        ),
      );
    }

    bool containsAll(String phrase) =>
        terms.every(phrase.toLowerCase().contains);
    final categories = [
      for (final i in ids)
        if (!showing || containsAll(_options64[i] + ' ' + _examples64[i])) i,
    ];
    for (final item in data.entries) {
      final key = item.key as String;
      final record = item.value as Map;
      if (!settingVisible64(key, record)) continue;
      final fields = (record['fields'] as List?) ?? const [];
      final custom = _moreSettings64.keys
          .where((i) => _moreSettings64[i]!.containsKey(key))
          .firstOrNull;
      final i =
          custom ?? _options64.indexOf(fields.firstOrNull?.toString() ?? '');
      final indexed = key.startsWith('search.');
      if (i < 0 || (indexed && !showing)) continue;
      final cfg = key.startsWith('setting.') || indexed
          ? _lookupConfig64(key, record)
          : const {};
      final raw = (_moreSettings64[i]?[key] ?? record['title']).toString();
      final label = (apple ? cfg['appleTitle'] ?? raw : raw).toString();
      final help =
          (apple ? cfg['appleHelp'] ?? cfg['help'] : cfg['help'])?.toString() ??
          '';
      final words = [
        label,
        raw,
        help,
        ...fields.skip(1).map((field) => settingSection64(field.toString())),
        _lookupTags64[key] ?? '',
      ].join(' ');
      // A category can match independently. Its name must not make every
      // unrelated setting a hit. Keep category terms for scoped queries.
      if (showing &&
          filter != _options64[i].toLowerCase() &&
          !containsAll(words) &&
          !(terms.length > 1 && containsAll(_options64[i] + ' ' + words)))
        continue;
      entries[key] = i;
      configs[key] = cfg;
      titles[key] = label;
      if (showing) {
        final lower = label.toLowerCase();
        scores[key] = lower == filter
            ? 0
            : lower == '显示' + filter
            ? 1
            : lower.startsWith(filter)
            ? 2
            : lower.contains(filter)
            ? 3
            : 4;
      }
    }
    if (showing) {
      final aliases = {
        for (final k in entries.keys.where((k) => k.startsWith('search.')))
          (entries[k], titles[k]),
      };
      entries.removeWhere(
        (k, i) => !k.startsWith('search.') && aliases.contains((i, titles[k])),
      );
    }
    final ordered = entries.keys.toList();
    if (showing)
      ordered.sort((a, b) {
        final diff = scores[a]!.compareTo(scores[b]!);
        if (diff != 0) return diff;
        final area = ids
            .indexOf(entries[a]!)
            .compareTo(ids.indexOf(entries[b]!));
        if (area != 0) return area;
        return a.compareTo(b);
      });
    final visibleCategories = [
      ...categories,
      if (split && showing)
        for (final i in ordered.map((k) => entries[k]!).toSet())
          if (!categories.contains(i)) i,
    ];
    final startGroup = b.stage == 'scroll2' ? 3 : 2;
    final initialCategory = b.stage.startsWith('scroll') && !showing
        ? _groups64[groups[startGroup]].first
        : null;
    final requested = values['settingsCategory'];
    final active = visibleCategories.contains(requested)
        ? requested as int
        : initialCategory ??
              visibleCategories.firstOrNull ??
              entries.values.firstOrNull;
    void focus(int i) {
      if (!split) {
        fire('category.' + _areas64[i]);
        return;
      }
      update(() => values['settingsCategory'] = i);
    }

    void query(String value) => update(() {
      values.remove('settingsCategory');
    });
    void clear() {
      settingsSearch.clear();
      query('');
      settingsFocus.requestFocus();
    }

    Widget category(int i) {
      final chosen = split && active == i;
      final n = showing ? entries.values.where((v) => v == i).length : 0;
      final showBadge = !showing && widget.fontScale * b.scale <= 1.15;
      final row = ListTile(
        key: ValueKey('settings-category-' + _areas64[i]),
        dense:
            rail || short || density == 2 || (b.height < 690 && density == 1),
        minTileHeight: rail ? railRowHeight : null,
        minLeadingWidth: rail ? 20 : 22,
        visualDensity: rail
            ? (b.desktop
                  ? const VisualDensity(vertical: -3.0)
                  : VisualDensity.compact)
            : null,
        horizontalTitleGap: rail ? 10 : 14,
        contentPadding: EdgeInsets.symmetric(
          horizontal: rail ? 10 : (short ? 12 : 16),
          vertical: rail ? 0 : (short ? 1 : 3),
        ),
        shape: rail ? SurfaceScale64.squircle(10) : null,
        onTap: () => focus(i),
        selected: chosen,
        selectedTileColor: t64.accentSoft,
        leading: Icon(
          _icons64[i],
          size: rail ? 18 : 20,
          color: chosen
              ? t64.accent
              : rail
              ? t64.inkMuted
              : t64.accent,
        ),
        title: txt(
          _options64[i],
          size: rail ? 13.5 : 15,
          lines: 1,
          bold: !rail || chosen,
          color: chosen ? t64.onAccentSoft : t64.ink,
        ),
        subtitle: rail
            ? null
            : txt(
                _examples64[i],
                size: 12,
                lines: 1,
                color: t64.inkMuted,
              ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (split && showing && n > 0)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: _s64Pill(
                  context,
                  n.toString(),
                  fontSize: 11,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                ),
              ),
            if (!rail && (i == 5 || i == 11) && showBadge)
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: _s64Pill(
                  context,
                  i == 5 ? '已登录 0/9' : 'v6.4',
                  bg: t64.surfaceSecondary,
                  fg: t64.inkMuted,
                  borderColor: t64.hairline,
                  fontSize: 11,
                  bold: i == 11,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                ),
              ),
            if (!rail)
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: chosen ? t64.accent : t64.inkSubtle,
              ),
          ],
        ),
      );
      final id = 'category:' + _areas64[i];
      addBit(
        id,
        _options64[i],
        _icons64[i],
        () => focus(i),
        active: chosen,
        words: true,
      );
      // Keep moved settings reachable in their original search context.
      final tile = rail
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: Tooltip(
                message: _examples64[i],
                triggerMode: TooltipTriggerMode.manual,
                child: row,
              ),
            )
          : row;
      return showing && separated(id) ? tile : inlineBit(id, tile);
    }

    Widget directEntry(TopLevelSettingDirect64 item) => buildTopLevelDirectRow64(
      context,
      item,
      keyPrefix: 'settings-direct',
      rail: rail,
      compact: short || density == 2,
      railRowHeight: railRowHeight,
      desktop: b.desktop,
      showBadge: widget.fontScale * b.scale <= 1.15,
      onTap: () => fire(item.targetRoute),
    );

    Widget entry(String key, {bool hit = false}) {
      final i = entries[key]!;
      final record = data[key] as Map;
      final title = key == 'setting.pip_auto_fps'
          ? '小窗' + titles[key]!
          : titles[key]!;
      final info = configs[key]!;
      final requirements = info['needs'] as Map? ?? const {};
      final needed = requirements.keys.where((k) {
        final original = data[k];
        if (!settingVisible64(k, original)) return false;
        final initial = original == null
            ? null
            : _lookupConfig64(k, original)['initial'];
        return readSetting64(k, initial) != requirements[k];
      }).firstOrNull;
      final toggle = !hit && info['kind'] == 'toggle';
      final value = readSetting64(key, info['initial']);
      final checked = value == true;
      final helper = adaptSettingHelp64(
        key,
        (apple ? info['appleHelp'] ?? info['help'] : info['help'])
                ?.toString() ??
            '',
        desktop: b.desktop,
      );
      void run() {
        if (needed != null) {
          fire(needed);
          return;
        }
        if (toggle) {
          update(() => writeSetting64(key, !checked));
        } else {
          fire(key);
        }
      }

      final section = (record['fields'] as List?)
          ?.elementAtOrNull(1)
          ?.toString();
      final parent = _options64[i];
      final hint = needed != null
          ? (requirements[needed] == true ? '先开启' : '先关闭') +
                '「' +
                data[needed]['title'] +
                '」'
          : hit
          ? (section == null ||
                    section == parent ||
                    section == '开关' ||
                    section == '专用控件'
                ? parent
                : parent + '  /  ' + settingSection64(section))
          : helper;
      final summary =
          !hit &&
              !toggle &&
              needed == null &&
              const {'segments', 'choice', 'slider'}.contains(info['kind'])
          ? (value ?? '').toString() + (info['unit'] ?? '').toString()
          : '';
      final alert = info['kind'] == 'confirm';
      final customShortcut = _moreSettings64[i]?.containsKey(key) == true;
      final icon = customShortcut
          ? moreSettingsIcon64(key, _icons64[i])
          : !resultPage
          ? _rowIcon(key, section ?? parent, _icons64[i])
          : switch (key) {
              'setting.live_play_pickers_in_video' => Icons.tune_rounded,
              'setting.live_play_desktop_split_pickers' =>
                Icons.view_column_outlined,
              'setting.remember_room_playback' => Icons.bookmark_border_rounded,
              'setting.bilibili_raw' => Icons.hd_outlined,
              'setting.reset_room_playback' => Icons.restart_alt_rounded,
              _ => _categoryIcon(key, section ?? parent, _icons64[i]),
            };
      if (!hit && !resultPage && needed == null && key == 'setting.theme_mode') {
        final inline = buildInlineThemeModeRow64(
          context,
          tileKey: ValueKey('settings-option-' + key),
          value: (value ?? '跟随系统').toString(),
          onChanged: (v) => update(() => writeSetting64(key, v)),
          compact: short || density == 2,
        );
        return individual('option:' + key, title, icon, run, inline, words: true);
      }
      if (!hit && !resultPage && needed == null && key == 'setting.text_scale') {
        final inline = buildInlineTextScaleRow64(
          context,
          tileKey: ValueKey('settings-option-' + key),
          value: parseSettingNum64(value, 100),
          onChanged: (v) => update(() => writeSetting64(key, v)),
          compact: short || density == 2,
        );
        return individual('option:' + key, title, icon, run, inline, words: true);
      }
      final isChoice = const {'choice', 'segments'}.contains(info['kind']);
      final row = ListTile(
        key: ValueKey('settings-option-' + key),
        onTap: run,
        dense: short || density == 2,
        contentPadding: EdgeInsets.symmetric(
          horizontal: short ? 10 : 16,
          vertical: short ? 0 : 2,
        ),
        leading: Icon(
          icon,
          size: 20,
          color: alert
              ? t64.danger
              : needed == null
              ? t64.accent
              : t64.inkSubtle,
        ),
        title: resultLabel(
          title,
          bold: hit,
          emphasis: needed == null && !alert,
          size: 15,
          color: alert
              ? t64.danger
              : needed == null
              ? t64.ink
              : t64.inkMuted,
        ),
        subtitle: hint.isEmpty
            ? null
            : resultLabel(
                hint,
                size: 12,
                color: t64.inkMuted,
                emphasis: needed == null && !alert,
              ),
        trailing: toggle
            ? Switch.adaptive(
                value: checked,
                onChanged: needed == null ? (_) => run() : null,
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (summary.isNotEmpty && key == 'setting.theme_color')
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: optionMark(key, info, summary),
                    ),
                  if (summary.isNotEmpty)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: b.width < 360 ? 88 : 115,
                      ),
                      child: _s64TabText(
                        summary,
                        color: t64.accent,
                        size: 12.5,
                        bold: true,
                        lines: 2,
                        align: TextAlign.end,
                      ),
                    ),
                  const SizedBox(width: 2),
                  Icon(
                    isChoice
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.chevron_right_rounded,
                    size: 18,
                    color: t64.inkSubtle,
                  ),
                ],
              ),
      );
      if (needed != null ||
          alert ||
          info['kind'] == 'status' ||
          key == 'setting.overlay_permission')
        return row;
      return individual(
        (hit ? 'hit:' : 'option:') + key,
        title,
        icon,
        run,
        row,
        active: toggle && checked,
        words: true,
      );
    }

    final search = TextField(
      controller: settingsSearch,
      focusNode: settingsFocus,
      onChanged: query,
      onSubmitted: (_) {
        if (focusedResult || !showing) {
          settingsFocus.unfocus();
          return;
        }
        if (ordered.isNotEmpty &&
            titles[ordered.first]!.toLowerCase() == filter) {
          fire(ordered.first);
          return;
        }
        if (categories.isNotEmpty) {
          focus(categories.first);
        } else if (ordered.isNotEmpty) {
          fire(ordered.first);
        }
      },
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 14, color: t64.ink),
      decoration: _s64SearchDecoration(
        context,
        hintText: '搜索设置',
        radius: 22,
        prefixIcon: b.id == 'route.Settings'
            ? bitIcon(
                'findSettings',
                '查找设置',
                IconButton(
                  onPressed: settingsFocus.requestFocus,
                  tooltip: '查找设置',
                  icon: Icon(AstraIcons.search, size: 18, color: t64.inkMuted),
                ),
              )
            : Icon(AstraIcons.search, size: 18, color: t64.inkMuted),
        suffixIcon: showing
            ? IconButton(
                tooltip: '清空搜索',
                icon: Icon(Icons.close_rounded, size: 17, color: t64.inkMuted),
                onPressed: clear,
              )
            : null,
      ),
    );
    List<Widget> resultList() {
      if (ordered.isEmpty && visibleCategories.isEmpty) {
        return [
          Padding(
            padding: EdgeInsets.only(top: short ? 12 : 28),
            child: _s64Card(
              context,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: short ? 16 : 28,
                ),
                child: Column(
                  children: [
                    DecoratedBox(
                      decoration: ShapeDecoration(
                        color: t64.accentSoft,
                        shape: SurfaceScale64.squircle(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Icon(
                          AstraIcons.emptySearch,
                          color: t64.accent,
                          size: 28,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    txt('没有匹配的设置', bold: true, size: 16, color: t64.ink),
                    const SizedBox(height: 4),
                    TextButton(onPressed: clear, child: const Text('查看全部设置')),
                  ],
                ),
              ),
            ),
          ),
        ];
      }
      return [
        if (visibleCategories.isNotEmpty) ...[
          _s64Heading(
            context,
            split && resultPage
                ? '${visibleCategories.length} 个分类 · ${ordered.length} 项设置'
                : split
                ? '相关分类 · ${ordered.length} 项'
                : '相关分类',
          ),
          _s64Group(context, [for (final i in visibleCategories) category(i)]),
        ],
        if (!split && ordered.isNotEmpty) ...[
          _s64Heading(context, '设置项 · ${ordered.length}'),
          for (int i = 0; i < ordered.length; i += 8)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _s64Group(context, [
                for (final k in ordered.skip(i).take(8)) entry(k, hit: true),
              ]),
            ),
        ],
      ];
    }

    List<Widget> directoryGroup(int g) {
      final rows = <Widget>[
        for (final d in topLevelDirectSettings64)
          if (d.groupIndex == g && d.afterCategoryIndex == -1) directEntry(d),
      ];
      for (final i in _groups64[g]) {
        final tile = category(i);
        if (!separated('category:' + _areas64[i])) rows.add(tile);
        for (final d in topLevelDirectSettings64)
          if (d.groupIndex == g && d.afterCategoryIndex == i)
            rows.add(directEntry(d));
      }
      if (rows.isEmpty) return [];
      if (rail) {
        return [
          Padding(
            padding: EdgeInsets.fromLTRB(10, g == 0 ? 6 : 11, 8, 3),
            child: txt(
              _orgNames[g],
              bold: true,
              size: 11.5,
              color: t64.inkSubtle,
            ),
          ),
          ...rows,
        ];
      }
      return [
        _s64Heading(context, _orgNames[g]),
        _s64Group(
          context,
          paired
              ? [
                  for (int i = 0; i < rows.length; i += 2)
                    Row(
                      children: [
                        Expanded(child: rows[i]),
                        if (i + 1 < rows.length) Expanded(child: rows[i + 1]),
                      ],
                    ),
                ]
              : rows,
          dividerIndent: paired ? 16 : 50,
        ),
      ];
    }

    Widget directory() {
      // A scroll scene starts at the actual section, irrespective of the
      // preceding row heights. Everything above it remains scrollable.
      final anchor = initialCategory == null ? 0 : startGroup;
      const sectionKey = ValueKey('settings-initial-section');
      Widget section(Iterable<int> range, {bool start = false}) =>
          SliverToBoxAdapter(
            key: start ? sectionKey : null,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                sideInset,
                0,
                sideInset,
                start ? (rail ? 8 : 18) : 0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final g in range) ...directoryGroup(g)],
              ),
            ),
          );
      return CustomScrollView(
        key: const PageStorageKey('settings-overview'),
        controller: subpageScroll,
        primary: false,
        center: sectionKey,
        slivers: [
          if (anchor > 0) section(groups.take(anchor)),
          section(groups.skip(anchor), start: true),
        ],
      );
    }

    Widget mainList() {
      final field = Padding(
        padding: EdgeInsets.fromLTRB(sideInset, short ? 4 : 8, sideInset, 2),
        child: search,
      );
      return Column(
        children: [
          if (b.id == 'route.Settings') zoneHost(1, field) else field,
          Expanded(
            child: showing
                ? ListView(
                    primary: false,
                    key: ValueKey('directory-' + filter),
                    padding: EdgeInsets.fromLTRB(sideInset, 0, sideInset, 18),
                    children: resultList(),
                  )
                : directory(),
          ),
        ],
      );
    }

    Widget detail(int index) {
      final catId = 'category.' + _areas64[index];
      final visible = ordered.where((k) => entries[k] == index);
      final basicBuckets = <String, List<String>>{};
      final advBuckets = <String, List<String>>{};
      for (final key in visible) {
        final item = data[key];
        final custom = _moreSettings64[index]?.containsKey(key) == true;
        final title =
            key == 'setting.danmaku_show' || key == 'setting.danmaku_on_video'
            ? '弹幕显示'
            : custom
            ? '常用入口'
            : (item['fields'] as List?)?.elementAtOrNull(1)?.toString() ??
                  '常用设置';
        final target = !showing && !custom && isAdvancedSetting64(catId, key)
            ? advBuckets
            : basicBuckets;
        (target[settingSection64(title)] ??= []).add(key);
      }
      if (!showing) {
        if (index == 3 && basicBuckets.containsKey('弹幕显示')) {
          final lead = basicBuckets.remove('弹幕显示')!;
          final rest = Map<String, List<String>>.of(basicBuckets);
          basicBuckets
            ..clear()
            ..['弹幕显示'] = lead
            ..addAll(rest);
        }
        final moreShortcuts = basicBuckets.remove('常用入口');
        if (moreShortcuts != null) basicBuckets['常用入口'] = moreShortcuts;
      }
      final advCount = advBuckets.values.fold<int>(0, (s, l) => s + l.length);
      final advKey = 'adv:settings:' + _areas64[index];
      final advExpanded = values[advKey] == true;
      Widget pillarSlot(String id) => buildCategoryPillarSlot64(
        context,
        categoryId: id,
        readSetting: readSetting64,
        writeSetting: (k, v) => update(() => writeSetting64(k, v)),
        onCustomizeSlots: () => fire('route.LivePlay'),
      );
      return LayoutBuilder(
        builder: (ctx, box) {
          final hPad = math.max(24.0, (box.maxWidth - 820.0) / 2.0);
          return ListView(
            primary: false,
            key: ValueKey((index, filter)),
            padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 32),
            children: [
              Row(
                children: [
                  Icon(_icons64[index], size: 22, color: t64.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        txt(
                          _options64[index],
                          size: 20,
                          bold: true,
                          lines: 1,
                          color: t64.ink,
                        ),
                        txt(
                          _examples64[index],
                          size: 12.5,
                          lines: 1,
                          color: t64.inkMuted,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '打开完整分类',
                    onPressed: () => fire(catId),
                    icon: Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: t64.inkMuted,
                    ),
                  ),
                ],
              ),
              if (!showing && index == 3) ...[
                const SizedBox(height: 10),
                pillarSlot('category.danmaku'),
              ],
              if (index == 5 && !showing) ...[
                _s64Heading(context, '常用平台'),
                _s64Group(context, [
                  for (final (i, site) in _platformTitles.indexed)
                    ListTile(
                      leading: mark(i, 24),
                      title: txt(site, bold: true, color: t64.ink),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _s64Pill(
                            context,
                            '未配置',
                            bg: t64.surfaceSecondary,
                            fg: t64.inkMuted,
                            borderColor: t64.hairline,
                            bold: false,
                            fontSize: 11,
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: t64.inkSubtle,
                          ),
                        ],
                      ),
                      onTap: () => fire('route.' + _accountPaths64[_sites[i]]!),
                    ),
                ], dividerIndent: 52),
              ],
              for (final e in basicBuckets.entries) ...[
                _s64Heading(context, e.key),
                _s64Group(
                  context,
                  [for (final k in e.value) entry(k)],
                  dividerIndent: 50,
                ),
              ],
              if (!showing && (index == 0 || index == 2)) ...[
                _s64Heading(
                  context,
                  index == 0
                      ? '质感、动效与单手可达 · 6.4'
                      : '列表密度与直播间快捷槽 · 6.4',
                ),
                pillarSlot(catId),
              ],
              if (!showing && advCount > 0)
                SettingsDisclosure64(
                  toggleKey: ValueKey('settings-advanced-toggle-' + _areas64[index]),
                  count: advCount,
                  expanded: advExpanded,
                  onToggle: () => update(() => values[advKey] = !advExpanded),
                  children: [
                    for (final e in advBuckets.entries) ...[
                      _s64Heading(context, e.key),
                      _s64Group(
                        context,
                        [for (final k in e.value) entry(k)],
                        dividerIndent: 50,
                      ),
                    ],
                  ],
                ),
              if (basicBuckets.isEmpty && advBuckets.isEmpty)
                TextButton(
                  onPressed: () => fire(catId),
                  child: Text('打开' + _options64[index]),
                ),
            ],
          );
        },
      );
    }

    Widget content() => split
        ? Row(
            children: [
              SizedBox(width: directoryWidth, child: mainList()),
              VerticalDivider(
                width: 1,
                thickness: 0.75,
                color: t64.hairline,
              ),
              Expanded(
                child: active == null
                    ? Center(
                        child: txt('更换关键词以查看设置', color: t64.inkMuted),
                      )
                    : resultPage
                    ? Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 854),
                          child: detail(active),
                        ),
                      )
                    : detail(active),
              ),
            ],
          )
        : mainList();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            settingsFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            settingsFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (showing) {
            clear();
          } else if (settingsFocus.hasFocus) {
            settingsFocus.unfocus();
          } else {
            fire('back');
          }
        },
      },
      child: focusedResult
          ? lookupView(context, search, data, split)
          : frame(
              context,
              '设置',
              content(),
              nav: split,
              hasToolRegion: b.id == 'route.Settings',
            ),
    );
  }
}
