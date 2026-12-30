part of 'framework.dart';

/// A design state enters the real feed/search widget, with the outer canvas
/// identity kept for inspection, persistence and the original deep link.
extension _FeedSamples on SurfaceSpec64 {
  SurfaceSpec64 asFeed(String name, [String variant = 'main']) {
    final search = name == 'Search',
        area = name == 'Areas',
        history = name == 'History';
    final entry = 'route.' + name;
    final title =
        const {
          'Search': '搜索',
          'Areas': '分区',
          'History': '观看历史',
          'Popular': '热门',
          'PlaybackRemote': '播放遥控',
          'Backup': '备份与恢复',
          'SettingsAccount': '平台账号',
          'Settings': '设置',
          'Iptv': 'IPTV 直播源',
          'Logs': '运行日志',
          'Recorder': '录制中心',
          'WebDavPage': 'WebDAV 云端备份',
          'About': '关于',
        }[name] ??
        '关注';
    final kind = search
        ? 'search'
        : area
        ? 'areas'
        : history
        ? 'history'
        : 'feed';
    final row = List.of(board);
    row[0] = '$entry--$profile' + (variant == 'main' ? '' : '--' + variant);
    row[4] = kind;
    return SurfaceSpec64(row, {
      'group': search
          ? 'search'
          : area || name == 'Popular'
          ? 'discover'
          : history
          ? 'history'
          : 'home',
      'title': title,
      if (name == 'Settings') 'directory': record['directory'] ?? const {},
      'fields': const [],
      'modes': const {},
    });
  }

  SurfaceSpec64 get routeSample => switch (id) {
    'route.LivePlay' when miniPlayer => asFeed('Favorite'),
    'ui.home.phone' ||
    'ui.home.rail' ||
    'detail.longName' ||
    'detail.cardFallback' ||
    'detail.foldHome' ||
    'detail.split' ||
    'detail.safe' ||
    'ui.home.jump' ||
    'detail.refresh' ||
    'detail.refreshStop' ||
    'ui.home.live-notice' ||
    'ui.home.cellular' ||
    'detail.clipboardCancel' => asFeed('Favorite'),
    'ui.discover.area-platform' || 'detail.areaSafe' => asFeed('Areas'),
    'detail.platformCold' => asFeed('Areas', 'loading'),
    'ui.search.rooms' || 'detail.searchPartial' => asFeed('Search', 'results'),
    'ui.search.coverage' || 'ui.search.anchors' => asFeed('Search', 'people'),
    'ui.search.history' => asFeed('Search', 'recent'),
    'detail.undoDelete' => asFeed('History'),
    'ui.settings.one-pane' ||
    'ui.settings.two-pane' ||
    'ui.settings.search' => asTask('Settings', 'settings'),
    'ui.account.web' => asTask('BiliBiliWebLogin', 'weblogin'),
    'ui.account.qr-status' || 'detail.qrExpired' || 'detail.qrWait' => asTask(
      'BiliBiliQRLogin',
      'qr',
      id == 'detail.qrExpired' ? 'error' : 'main',
    ),
    'ui.data.tv-scan' => asTask('QrScan', 'scan'),
    'detail.loginCloud' => asTask('Mine', 'account'),
    'ui.system.browser' => asTask('WebSearch', 'browse'),
    'detail.iosBars' => asTask('LivePlay', 'live'),
    'ui.multi.portrait' ||
    'ui.multi.landscape' ||
    'ui.multi.wide' => asTask('Multiview', 'multi'),
    'ui.replay.douyu' => asTask('DouyuVod', 'replay'),
    'ui.replay.creator' => asTask('ReplayArchives', 'replay'),
    'ui.media.platforms' ||
    'detail.videoBrowser' => asTask('VideoCatalog', 'replay'),
    'detail.archiveEmpty' ||
    'detail.archiveEnd' ||
    'detail.archiveFind' ||
    'detail.archiveMore' => asTask(
      'ReplayArchives',
      'replay',
      id == 'detail.archiveEmpty' ? 'empty' : 'main',
    ),
    'ui.replay.seek' || 'detail.seek' || 'ui.replay.controls' => asTask(
      'ArchivePlayer',
      'replayPlayer',
      kind == 'seek' ? 'seek' : 'main',
    ),
    _ => this,
  };
  SurfaceSpec64 asTask(String name, String type, [String? state]) {
    final rows = List.of(board);
    final mode = state ?? stage;
    rows[0] =
        'route.' + name + '--' + profile + (mode == 'main' ? '' : '--' + mode);
    rows[4] = type;
    return SurfaceSpec64(rows, {
      ...record,
      if (type == 'live') 'group': 'room',
      if (type == 'settings') 'title': '设置',
    });
  }

  bool get isBrowseExample =>
      id.startsWith('ui.home.') ||
      id.startsWith('ui.search.') ||
      id.startsWith('ui.discover.') ||
      const {
        'detail.batchFile',
        'detail.batchSkip',
        'detail.picarto',
        'detail.searchEmpty',
        'detail.shareSelect',
      }.contains(id);
}

extension _Ru64Optical on _Frame {
  static const List<ui.FontFeature> _ru64Tabular = <ui.FontFeature>[
    ui.FontFeature.tabularFigures(),
  ];

  PureLiveTokens64 _ru64Tokens([BuildContext? ctx]) => ctx != null
      ? PureLiveTokens64.of(ctx)
      : theme.extension<PureLiveTokens64>() ??
            PureLiveTokens64.resolve(
              brightness: theme.brightness,
              accent: colors.primary,
              oled: oled,
              materiality: widget.materiality,
              highContrast: widget.highContrast,
              television: b.tv,
            );

  bool _ru64ShowTopRim(PureLiveTokens64 t64) =>
      t64.isDark &&
      !t64.highContrast &&
      t64.materiality != MaterialityTier64.solidContrast;

  Widget _ru64WrapTopRim(PureLiveTokens64 t64, Widget child) {
    if (!_ru64ShowTopRim(t64)) return child;
    return Stack(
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
    );
  }

  Widget _ru64Divider(
    PureLiveTokens64 t64, {
    double indent = 0,
    double endIndent = 0,
  }) => Divider(
    height: 0.75,
    thickness: 0.75,
    indent: indent,
    endIndent: endIndent,
    color: t64.hairline.withValues(alpha: t64.isDark ? 0.78 : 0.88),
  );

  Widget _ru64VDivider(PureLiveTokens64 t64) => VerticalDivider(
    width: 0.75,
    thickness: 0.75,
    color: t64.hairline.withValues(alpha: t64.isDark ? 0.78 : 0.88),
  );

  Widget _ru64Card(
    PureLiveTokens64 t64, {
    required Widget child,
    double radius = SurfaceScale64.card,
    Color? color,
    Color? borderColor,
    double? borderWidth,
    bool elevated = false,
  }) {
    final shape = SurfaceScale64.squircle(
      radius,
      side: BorderSide(
        color: borderColor ?? t64.cardHairline,
        width: borderWidth ?? t64.borderWidth,
      ),
    );
    final surface = Material(
      color: color ?? t64.surface,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: shape,
      child: _ru64WrapTopRim(t64, child),
    );
    if (!elevated || t64.isDark || t64.softShadows.isEmpty) return surface;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: SurfaceScale64.squircle(radius),
        shadows: const [
          BoxShadow(
            color: Color(0x0A0D1117),
            blurRadius: 12,
            spreadRadius: -2,
            offset: Offset(0, 4),
          ),
          BoxShadow(
            color: Color(0x060D1117),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: surface,
    );
  }

  Widget _ru64Group(
    BuildContext context, {
    required List<Widget> children,
    double radius = SurfaceScale64.card,
    Color? color,
    Color? borderColor,
    bool compact = false,
  }) {
    final t64 = PureLiveTokens64.of(context);
    final t = Theme.of(context);
    return _ru64Card(
      t64,
      radius: radius,
      color: color ?? t64.surface,
      borderColor: borderColor,
      child: ListTileTheme(
        data: t.listTileTheme.copyWith(
          shape: SurfaceScale64.squircle(SurfaceScale64.control),
          selectedTileColor: t64.accentSoft,
          selectedColor: t64.onAccentSoft,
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
          minVerticalPadding: compact ? 6 : 10,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, item) in children.indexed) ...[
              if (i > 0 &&
                  item is! Slider &&
                  children[i - 1] is! Slider &&
                  item is! SizedBox &&
                  children[i - 1] is! SizedBox)
                _ru64Divider(t64, indent: 16, endIndent: 16),
              item,
            ],
          ],
        ),
      ),
    );
  }

  Widget _ru64SectionTitle(
    PureLiveTokens64 t64,
    String text, {
    bool compact = false,
    Widget? trailing,
  }) {
    final label = Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
        color: t64.inkMuted,
        height: 1.35,
        fontFeatures: _ru64Tabular,
      ),
    );
    return Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(3, 6, 3, 5)
          : const EdgeInsets.fromLTRB(4, 14, 4, 7),
      child: trailing == null
          ? label
          : Row(
              children: [
                Expanded(child: label),
                trailing,
              ],
            ),
    );
  }

  Widget _ru64StatusPill(
    PureLiveTokens64 t64,
    String text, {
    required Color color,
    bool dot = false,
    bool glow = false,
    IconData? icon,
    bool compact = false,
  }) {
    final fill = Color.alphaBlend(
      color.withValues(alpha: t64.isDark ? 0.16 : 0.10),
      t64.surface,
    );
    final fg = ensureContrast64(
      color,
      fill,
      minRatio: t64.highContrast ? 7.0 : 4.6,
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: fill,
        shape: SurfaceScale64.squircle(
          compact ? 7 : 8,
          side: BorderSide(
            color: color.withValues(alpha: t64.isDark ? 0.36 : 0.24),
            width: t64.borderWidth,
          ),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 6.5 : 8,
          vertical: compact ? 1.5 : 3,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dot) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  boxShadow: glow && !t64.highContrast
                      ? [
                          BoxShadow(
                            color: color.withValues(alpha: 0.60),
                            blurRadius: 4,
                            spreadRadius: 0.5,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 5),
            ] else if (icon != null) ...[
              Icon(icon, size: compact ? 12.5 : 13.5, color: fg),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 11.5 : 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                  height: 1.25,
                  fontFeatures: _ru64Tabular,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ru64IconWell(
    PureLiveTokens64 t64,
    IconData icon, {
    Color? color,
    double size = 40,
    double iconSize = 20,
    double radius = 12,
  }) {
    final tone = color ?? t64.accent;
    final fill = Color.alphaBlend(
      tone.withValues(alpha: t64.isDark ? 0.18 : 0.10),
      t64.surfaceSecondary,
    );
    final fg = ensureContrast64(
      tone,
      fill,
      minRatio: t64.highContrast ? 7.0 : 4.5,
    );
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: fill,
          shape: SurfaceScale64.squircle(
            radius,
            side: BorderSide(
              color: tone.withValues(alpha: t64.isDark ? 0.30 : 0.22),
              width: t64.borderWidth,
            ),
          ),
        ),
        child: Center(child: Icon(icon, color: fg, size: iconSize)),
      ),
    );
  }

  /// Over-video static frosted glass (NEVER uses live BackdropFilter blur).
  Widget _ru64VideoGlass(
    PureLiveTokens64 t64, {
    required Widget child,
    double radius = SurfaceScale64.control,
    EdgeInsetsGeometry? padding,
    Key? key,
  }) {
    final content = padding == null
        ? child
        : Padding(padding: padding, child: child);
    return DecoratedBox(
      key: key,
      decoration: ShapeDecoration(
        color: t64.highContrast
            ? const Color(0xEB080B12)
            : const Color(0xCC0D1119),
        shape: SurfaceScale64.squircle(
          radius,
          side: BorderSide(
            color: Colors.white.withValues(
              alpha: t64.highContrast ? 0.42 : 0.18,
            ),
            width: t64.highContrast ? 1.2 : 0.75,
          ),
        ),
      ),
      child: content,
    );
  }

  InputDecoration _ru64InputDecoration(
    PureLiveTokens64 t64, {
    String? hintText,
    String? labelText,
    String? errorText,
    Widget? prefixIcon,
    Widget? suffixIcon,
    BoxConstraints? prefixIconConstraints,
    double radius = SurfaceScale64.control,
    EdgeInsetsGeometry? contentPadding,
    Color? fillColor,
    String? counterText,
    int? hintMaxLines,
    int? errorMaxLines,
  }) {
    final borderRadius = BorderRadius.circular(radius);
    return InputDecoration(
      hintText: hintText,
      labelText: labelText,
      errorText: errorText,
      counterText: counterText,
      hintMaxLines: hintMaxLines,
      errorMaxLines: errorMaxLines,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      prefixIconConstraints: prefixIconConstraints,
      hintStyle: TextStyle(fontSize: 14, color: t64.inkSubtle),
      labelStyle: TextStyle(fontSize: 14, color: t64.inkMuted),
      filled: true,
      fillColor: fillColor ?? t64.surfaceSecondary,
      contentPadding:
          contentPadding ??
          const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: t64.cardHairline, width: t64.borderWidth),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: t64.cardHairline, width: t64.borderWidth),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: t64.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: t64.danger, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: borderRadius,
        borderSide: BorderSide(color: t64.danger, width: 1.5),
      ),
    );
  }

  Widget _ru64TabularTxt(
    String s, {
    double size = 13,
    bool bold = false,
    Color? color,
    int lines = 1,
    TextAlign? textAlign,
    double? letterSpacing,
  }) => Text(
    s,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    textAlign: textAlign,
    style: TextStyle(
      fontSize: size,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
      color: color ?? _ru64Tokens().ink,
      height: 1.4,
      letterSpacing: letterSpacing,
      fontFeatures: _ru64Tabular,
    ),
  );

  OutlinedBorder _ru64ChipShape(
    PureLiveTokens64 t64, {
    bool selected = false,
    double radius = 10,
  }) => SurfaceScale64.squircle(
    radius,
    side: BorderSide(
      color: selected
          ? t64.accent.withValues(alpha: t64.isDark ? 0.50 : 0.38)
          : t64.cardHairline,
      width: selected ? math.max(1.0, t64.borderWidth) : t64.borderWidth,
    ),
  );

  Widget _ru64ProgressBar(
    PureLiveTokens64 t64, {
    required double value,
    Color? color,
    double height = 5,
  }) => ClipRRect(
    borderRadius: BorderRadius.circular(height),
    child: LinearProgressIndicator(
      value: value,
      minHeight: height,
      color: color ?? t64.accent,
      backgroundColor: t64.surfaceElevated,
    ),
  );

  Widget _ru64EmptyState(
    PureLiveTokens64 t64, {
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? action,
    Color? tone,
    bool compact = false,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _ru64IconWell(
        t64,
        icon,
        color: tone ?? t64.accent,
        size: compact ? 38 : 48,
        iconSize: compact ? 20 : 24,
        radius: compact ? 12 : 15,
      ),
      SizedBox(height: compact ? 7 : 10),
      txt(title, bold: true, size: compact ? 14 : 15, color: t64.ink, lines: 2),
      if (subtitle != null && subtitle.isNotEmpty) ...[
        const SizedBox(height: 5),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(color: t64.inkMuted, fontSize: 13, height: 1.45),
        ),
      ],
      if (action != null) ...[
        SizedBox(height: compact ? 4 : 8),
        action,
      ],
    ],
  );
}

extension _TaskSurface on _Frame {
  Widget sampleBackground(String name, {
    String variant = 'main',
    _ArchiveResult64? result,
  }) {
    final origin = name == 'Recorder' ? widget.visit?.recordingOrigin : null;
    final caller = widget.visit?._directoryDestination == widget.spec.id
        ? widget.visit?._callingVisit
        : null;
    return ExcludeSemantics(
      excluding: result == null,
      child: ExcludeFocus(
        excluding: result == null,
        child: IgnorePointer(
          ignoring: result == null,
          child: RepaintBoundary(
            child: SurfaceFrame64(
              key: result == null ? null : ObjectKey(result),
              spec:
                  caller?._activeBoard ??
                  origin?.shelf ??
                  switch(name){
 'VideoCatalog'||'ReplayArchives'||'DouyuVod'||'HuyaArchives'=>b.asTask(name,'replay',variant),
 'ArchivePlayer'=>b.asTask(name,'replayPlayer',variant),
 _=>b.asFeed(name,variant),
 },
              initial: result == null ? origin?.shelfLayout ?? const {} : {'archiveResult': result},
              visit: caller ?? origin,
              entrySection: result?.clip ?? origin?.recordTab,
              onAction: result == null ? (_) {} : widget.onAction,
              image: widget.image,
              chrome: widget.chrome,
              fontScale: widget.fontScale,
              fontFamily: widget.fontFamily,
              reduce: true,
              density: widget.density,
              theme: widget.theme,
              hand: widget.hand,
              accent: widget.accent,
              highContrast: widget.highContrast,
              materiality: widget.materiality,
              motionProfile: widget.motionProfile,
            ),
          ),
        ),
      ),
    );
  }

  // The existing guide picker remains available from the channel list.
  // A settings import is a different task, demonstrated with local examples.
  Widget _programImport(BuildContext ctx, VoidCallback close) {
    final t64 = PureLiveTokens64.of(ctx);
    final selected = values['guideSource'] as int?;
    final saved = values['guideDone'] == true;
    final sources = ['本地文件', '网络订阅'];
    return Column(
      children: [
        PanelTitle64('导入节目单', close: close),
        _ru64Divider(t64),
        Expanded(
          child: ListView(
            primary: false,
            padding: const EdgeInsets.all(14),
            children: [
              Text(
                '选择节目单来源，预览与频道的匹配结果。',
                style: TextStyle(color: t64.inkMuted, fontSize: 13.5, height: 1.45),
              ),
              const SizedBox(height: 12),
              _ru64Group(
                ctx,
                children: [
                  for (final (i, name) in sources.indexed)
                    ListTile(
                      key: ValueKey('guide-source-$i'),
                      leading: Icon(
                        i == 0 ? Icons.folder_open_rounded : Icons.link_rounded,
                        color: selected == i ? t64.accent : t64.inkMuted,
                      ),
                      title: Text(name),
                      subtitle: Text(
                        i == 0 ? '节目单.xml' : '每 24 小时更新',
                        style: const TextStyle(
                          fontFeatures: _Ru64Optical._ru64Tabular,
                        ),
                      ),
                      selected: selected == i,
                      selectedTileColor: t64.accentSoft,
                      selectedColor: t64.onAccentSoft,
                      trailing: selected == i
                          ? Icon(Icons.check_rounded, color: t64.accent)
                          : null,
                      onTap: () => update(() {
                        values['guideSource'] = i;
                        values.remove('guideDone');
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (selected != null)
                _ru64Card(
                  t64,
                  radius: SurfaceScale64.control,
                  color: Color.alphaBlend(
                    (saved ? t64.success : t64.accent).withValues(
                      alpha: t64.isDark ? 0.14 : 0.08,
                    ),
                    t64.surface,
                  ),
                  borderColor: (saved ? t64.success : t64.accent).withValues(
                    alpha: t64.isDark ? 0.34 : 0.24,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          saved
                              ? Icons.task_alt_rounded
                              : Icons.playlist_add_check_rounded,
                          size: 18,
                          color: saved ? t64.success : t64.accent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ru64TabularTxt(
                            saved ? '已在预览中应用节目单' : '匹配 12 个频道，另有 2 个待匹配。',
                            size: 13,
                            bold: saved,
                            color: t64.ink,
                            lines: 2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                '仅使用示例数据，不会读取文件或连接网络。',
                style: TextStyle(color: t64.inkSubtle, fontSize: 12),
              ),
            ],
          ),
        ),
        _ru64Divider(t64),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              TextButton(onPressed: close, child: const Text('取消')),
              const Spacer(),
              FilledButton(
                key: const ValueKey('guide-apply'),
                style: FilledButton.styleFrom(
                  shape: SurfaceScale64.squircle(SurfaceScale64.control),
                ),
                onPressed: selected == null
                    ? null
                    : saved
                    ? close
                    : () => update(() => values['guideDone'] = true),
                child: Text(saved ? '完成' : '应用到预览'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget taskBody(BuildContext ctx) {
    final confirm =
            b.kind == 'confirm' ||
            b.utility && {'permit', 'roomlink', 'package'}.contains(b.kind),
        compact =
            {
              'choice',
              'limit',
              'menu',
              'order',
              'filter',
              'empty',
              'link',
              'detail',
            }.contains(b.kind) ||
            b.utility &&
                {
                  'mac',
                  'tray',
                  'launch',
                  'source',
                  'notice',
                  'share',
                  'details',
                  'shortcuts',
                }.contains(b.kind);
    final menu = b.id == 'ui.home.actions';
    final under =
        widget.visit?.recordingOrigin?.shelf != null &&
            b.id == 'ui.record.directory'
        ? 'Recorder'
        : b.utility
        ? b.utilityHost
        : b.id.startsWith('ui.search.') || b.id.startsWith('detail.search')
        ? 'Search'
        : b.id.contains('history') || b.id == 'ui.home.remove-one'
        ? 'History'
        : b.id.startsWith('ui.discover.area') || b.id.contains('custom-')
        ? 'Areas'
        : b.id == 'ui.discover.platforms' || b.id == 'ui.home.login-required'
        ? 'Popular'
        : 'Favorite';
    final scale = MediaQuery.textScalerOf(ctx).scale(15) / 15;
    final fromShelf =
        b.id == 'ui.record.task' &&
        widget.visit?.recordingOrigin?.shelf != null;
    final total =
        b.items.length + (fromShelf ? (canFinishRecording ? 2 : 1) : 0);
    final help = (b.meta['note'] ?? '').toString();
    final isCard = b.id.contains('card-menu');
    final guideImport =
        b.id == 'ui.iptv.guide' &&
        const {
          'category.iptv',
          'route.Iptv',
          'search.iptv_epg_guide',
        }.contains(widget.visit?._callingBoard?.id);
    final mode = guideImport
        ? PanelMode64.tools
        : confirm
        ? PanelMode64.confirm
        : menu
        ? PanelMode64.navigation
        : compact
        ? PanelMode64.choice
        : PanelMode64.tools;
    final maxHeight = math.max(
      0.0,
      b.height - MediaQuery.viewInsetsOf(ctx).bottom,
    );
    final available = Size(b.width, maxHeight);
    final showing = menuDestinations
        .where((k) => !separated('menu:' + k))
        .toList();
    final height = guideImport
        ? 412.0 * scale
        : confirm
        ? math.min(
            374.0,
            160 + math.max(1, (help.length / 19).ceil()) * 25.0 * scale,
          )
        : menu
        ? 80.0 + math.max(1, showing.length) * 50 * scale
        : fromShelf && compact
        ? 86.0 + total * 50 * scale
        : (help.isEmpty ? 96 : 144) +
              total * (b.utility ? 59 : 54) * scale +
              (isCard || b.kind == 'link' ? 46 : 0);
    final mainBounds = PanelGeometry64.bounds(
      available,
      mode,
      origin: Offset(
        b.kind == 'mac'
            ? 80
            : b.kind == 'tray'
            ? b.width - 52
            : widget.hand
            ? 68
            : b.width - 93,
        b.kind == 'mac'
            ? 0
            : b.kind == 'tray'
            ? b.height - 10
            : isCard
            ? b.height * .28
            : 78,
      ),
      preferredWidth: confirm
          ? 384
          : menu
          ? 266
          : compact
          ? 306
          : b.wide
          ? 406
          : 354,
      preferredHeight: height,
      left: menu ? pref('head') == 0 : widget.hand,
    );
    // Keep the task docked to its entry edge but size it for actual content.
    // A one-field edit should not separate the action from the input by a screen.
    final planned = b.utility
        ? utilityHeight(total)
        : switch (b.kind) {
            'link' || 'empty' => 258.0,
            'detail' => 310.0,
            'calendar' => b.wide ? 574.0 : 529.0,
            'size' => (values['index'] ?? 2) < 4 ? 558.0 : 736.0,
            'schedule' => 435.0,
            'clock' => 346.0,
            'bio' => 483.0,
            'move' => 522.0,
            'import' => 689.0,
            'fallbackOrder' => 485.0,
            'export' => 745.0,
            'platforms' => 152.0 + total * 54,
            'form' || 'areaForm' =>
              b.id == 'ui.home.refresh-job-editor'
                  ? 538.0
                  : 174.0 + total * 68 + (help.isEmpty ? 0 : 66),
            'tabs' => 239.0 + total * 55,
            _ => 184.0 + total * 56,
          };
    final h = math.min(mainBounds.height, planned * math.max(1.0, scale));
    final centerUtilityPicker =
        b.utility &&
        !b.wide &&
        !menu &&
        b.kind != 'mac' &&
        b.kind != 'tray' &&
        const {
          'choice',
          'sites',
          'pick',
          'colors',
          'number',
          'presets',
          'window',
        }.contains(b.kind);
    final Rect rect;
    if (centerUtilityPicker) {
      final w = math.min(
        math.max(240.0, available.width - 32.0),
        compact ? 336.0 : 360.0,
      );
      final left = math.max(16.0, (available.width - w) / 2);
      final ch = math.min(
        math.max(160.0, available.height - 48.0),
        planned * math.max(1.0, scale),
      );
      final top = math.max(24.0, (available.height - ch) * 0.44);
      rect = Rect.fromLTWH(left, top, w, ch);
    } else {
      rect = mode == PanelMode64.tools
          ? Rect.fromLTWH(
              mainBounds.left,
              mainBounds.top +
                  math.min(b.height * .11, (mainBounds.height - h) / 2),
              mainBounds.width,
              h,
            )
          : mainBounds;
    }
    final t64 = PureLiveTokens64.of(ctx);
    void close() => fire('back');
    final completed = values['complete'] as String?;
    final body = guideImport
        ? _programImport(ctx, close)
        : completed != null
        ? Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: _ru64EmptyState(
                t64,
                icon: Icons.check_circle_outline_rounded,
                tone: t64.success,
                title: completed,
                subtitle: '仅本次预览生效',
                action: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      shape: SurfaceScale64.squircle(SurfaceScale64.control),
                    ),
                    onPressed: close,
                    child: const Text('返回'),
                  ),
                ),
              ),
            ),
          )
        : confirm
        ? taskConfirmation(close)
        : menu
        ? navigationContent(ctx, showing, (destination) {
            if (destination == null) {
              close();
              return;
            }
            if (destination == 'organize') {
              customize(ctx, section: 1);
              return;
            }
            if (destination.startsWith('single:')) {
              openItems(destination.substring(7));
              return;
            }
            goDestination(destination);
          }, sample: true)
        : b.utility
        ? utilityPanel(ctx, close)
        : taskSheet(ctx, close);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (b.utility && under == 'Video')
          film()
        else
          sampleBackground(
            under,
            variant: under == 'Search' ? 'results' : 'main',
          ),
        Semantics(
          label: '关闭',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: close,
            child: ColoredBox(
              color: Color(
                confirm
                    ? 0x66060911
                    : compact
                    ? 0x38060911
                    : 0x4D060911,
              ),
            ),
          ),
        ),
        Positioned.fromRect(
          rect: rect,
          child: SurfacePanel64(
            bounds: rect,
            available: available,
            grouped: !confirm && !compact && !menu,
            compact: compact || menu,
            child: body,
          ),
        ),
      ],
    );
  }

  Widget taskConfirmation(VoidCallback close) {
    final t64 = _ru64Tokens();
    final help = (b.meta['note'] ?? '').toString();
    final verb = b.items.last;
    final destructive = RegExp('清空|删除|取消关注|移除|解除|取消定时|取消预设|恢复默认|清除|替换|退出应用|重置')
        .hasMatch(verb);
    void commit() {
      if (b.utility && {'进入房间', '打开应用', '重新选择', '去设置', '去开启'}.contains(verb)) {
        utilityRun(verb);
        return;
      }
      if (b.id == 'ui.home.pre-follow') {
        fire('ui.home.card-tags');
        return;
      }
      update(() => values['complete'] = verb + ' · 已确认');
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _ru64IconWell(
                t64,
                destructive
                    ? Icons.warning_amber_rounded
                    : Icons.info_outline_rounded,
                color: destructive ? t64.danger : t64.accent,
                size: 36,
                iconSize: 19,
                radius: 10,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: txt(
                  b.id == 'ui.record.task' ? utilityTitle : b.artwork,
                  size: 16.5,
                  bold: true,
                  color: t64.ink,
                  lines: 3,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: SingleChildScrollView(
              child: Text(
                help.isNotEmpty ? help : '此操作只影响当前工作台样本。',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.55,
                  color: t64.inkMuted,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  autofocus: true,
                  style: TextButton.styleFrom(
                    shape: SurfaceScale64.squircle(SurfaceScale64.control),
                  ),
                  onPressed: close,
                  child: Text(b.items.first),
                ),
                FilledButton(
                  style: destructive
                      ? FilledButton.styleFrom(
                          backgroundColor: t64.danger,
                          foregroundColor: colors.onError,
                          shape: SurfaceScale64.squircle(
                            SurfaceScale64.control,
                          ),
                        )
                      : FilledButton.styleFrom(
                          shape: SurfaceScale64.squircle(
                            SurfaceScale64.control,
                          ),
                        ),
                  onPressed: commit,
                  child: Text(verb),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget sampleResult(Widget body) {
    final t64 = _ru64Tokens();
    final source = widget.spec, id = source.id;
    if (values['hideStatus'] == true) return body;
    final status = {
      'detail.refresh': ('刷新关注中 · 7 / 12', '停止', Icons.sync_rounded),
      'detail.refreshStop': ('2 间未刷新，已保留原状态', '仅重试失败项', AstraIcons.refresh),
      'detail.undoDelete': ('已从观看历史移除「山野阿澈」', '撤销', Icons.history_rounded),
      'detail.clipboardCancel': (
        '已忽略剪贴板内容',
        '知道了',
        Icons.content_paste_off_rounded,
      ),
      'ui.home.cellular': (
        '正在使用移动数据',
        '不再显示',
        Icons.signal_cellular_alt_rounded,
      ),
      'ui.home.live-notice': ('山野阿澈开播了', '进入房间', AstraIcons.play),
      'detail.searchPartial': ('5 个平台已返回结果', '重试失败平台', AstraIcons.refresh),
      'ui.search.coverage': (
        '8 个平台中有 6 个支持主播搜索',
        '调整范围',
        Icons.filter_list_rounded,
      ),
    }[id];
    if (status == null) return body;
    void hide() => update(() => values['hideStatus'] = true);
    void run() {
      if (id == 'ui.home.live-notice') {
        fire('route.LivePlay');
        return;
      }
      if (id == 'ui.search.coverage') {
        fire('ui.search.scope');
        return;
      }
      if (id == 'detail.undoDelete') update(() => values['undone'] = true);
      hide();
    }

    final tone = switch (id) {
      'ui.home.live-notice' => t64.liveDot,
      'detail.refreshStop' ||
      'ui.home.cellular' ||
      'detail.searchPartial' => t64.warning,
      _ => t64.accent,
    };
    final slim = b.width < 372 || widget.fontScale > 1.3;
    final bannerFill = Color.alphaBlend(
      tone.withValues(alpha: t64.isDark ? 0.13 : 0.065),
      t64.surface,
    );
    final action = TextButton(
      style: TextButton.styleFrom(
        foregroundColor: ensureContrast64(
          tone,
          bannerFill,
          minRatio: t64.highContrast ? 7.0 : 4.6,
        ),
        shape: SurfaceScale64.squircle(SurfaceScale64.control),
      ),
      onPressed: run,
      child: Text(status.$2),
    );
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 5, inset, 6),
          child: _ru64Card(
            t64,
            radius: SurfaceScale64.card,
            color: bannerFill,
            borderColor: tone.withValues(alpha: t64.isDark ? 0.34 : 0.24),
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 4),
              child: Row(
                children: [
                  if (id == 'ui.home.live-notice')
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        face(1),
                        Positioned(
                          right: -1,
                          bottom: -1,
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: t64.liveDot,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: bannerFill,
                                width: 1.8,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    _ru64IconWell(
                      t64,
                      status.$3,
                      color: tone,
                      size: 32,
                      iconSize: 17,
                      radius: 9,
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _ru64TabularTxt(
                            status.$1,
                            lines: 2,
                            size: 13.5,
                            bold: true,
                            color: t64.ink,
                          ),
                          if ((source.meta['note'] ?? '')
                                  .toString()
                                  .isNotEmpty &&
                              b.height > 540)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: txt(
                                source.meta['note'],
                                lines: 2,
                                size: 12,
                                color: t64.inkMuted,
                              ),
                            ),
                          if (id == 'detail.refresh')
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: _ru64ProgressBar(
                                t64,
                                value: 7 / 12,
                                color: tone,
                                height: 4,
                              ),
                            ),
                          if (slim) action,
                        ],
                      ),
                    ),
                  ),
                  if (!slim) action,
                  IconButton(
                    tooltip: '关闭提示',
                    onPressed: hide,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: t64.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}
