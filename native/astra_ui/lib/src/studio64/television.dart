part of 'framework.dart';

/// A selected destination keeps its tint. Only the remote's current target
/// owns a luminous cinema focus ring, including when selection and focus differ.
class _TvTarget extends StatefulWidget {
  const _TvTarget({
    super.key,
    required this.child,
    required this.invoke,
    this.first = false,
    this.radius = SurfaceScale64.control,
    this.hold,
    this.onFocused,
  });
  final Widget child;
  final VoidCallback invoke;
  final VoidCallback? hold, onFocused;
  final bool first;
  final double radius;
  @override
  State<_TvTarget> createState() => _TvTargetState();
}

class _TvTargetState extends State<_TvTarget> {
  bool lit = false;
  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final cfg = InteractionConfig64.of(context);
    final reduced =
        cfg.reducedMotion || MediaQuery.disableAnimationsOf(context);
    final duration = MotionTokens64.menuDuration(cfg.motionProfile, reduced);
    final shape = SurfaceScale64.squircle(widget.radius);
    final ringWidth = tokens.highContrast ? 2.8 : 2.25;
    final focusColor = tokens.isDark ? Colors.white : tokens.accent;
    final ringShape = SurfaceScale64.squircle(
      widget.radius,
      side: BorderSide(
        color: lit ? focusColor : focusColor.withValues(alpha: 0.0),
        width: lit ? ringWidth : 0.0,
      ),
    );
    final halo = lit
        ? <BoxShadow>[
            BoxShadow(
              color: tokens.accent.withValues(
                alpha: tokens.highContrast ? 0.48 : 0.36,
              ),
              blurRadius: 18,
              spreadRadius: 1.0,
            ),
            BoxShadow(
              color: focusColor.withValues(alpha: 0.22),
              blurRadius: 6,
              spreadRadius: 0,
            ),
          ]
        : const <BoxShadow>[];

    return AnimatedContainer(
      duration: duration,
      curve: Curves64.emphasizedDecel,
      decoration: ShapeDecoration(shape: shape, shadows: halo),
      foregroundDecoration: ShapeDecoration(
        shape: ringShape,
        color: lit ? focusColor.withValues(alpha: 0.045) : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: shape,
          autofocus: widget.first,
          focusColor: Colors.transparent,
          hoverColor: Colors.white.withValues(alpha: 0.04),
          splashColor: tokens.accent.withValues(alpha: 0.14),
          highlightColor: Colors.transparent,
          onFocusChange: (on) {
            if (mounted && lit != on) setState(() => lit = on);
            if (on) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && lit) widget.onFocused?.call();
                if (mounted && lit) {
                  Scrollable.ensureVisible(
                    context,
                    alignmentPolicy:
                        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
                  );
                }
              });
            }
          },
          onTap: widget.invoke,
          onLongPress: widget.hold,
          child: ExcludeFocus(child: IgnorePointer(child: widget.child)),
        ),
      ),
    );
  }
}

Widget _tvKeys(Widget child) => FocusTraversalGroup(
  child: Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
        TraversalDirection.down,
      ),
      SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
        TraversalDirection.up,
      ),
      SingleActivator(LogicalKeyboardKey.arrowLeft): DirectionalFocusIntent(
        TraversalDirection.left,
      ),
      SingleActivator(LogicalKeyboardKey.arrowRight): DirectionalFocusIntent(
        TraversalDirection.right,
      ),
      SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
    },
    child: child,
  ),
);

const _tvPlatforms = ['全部平台', '哔哩哔哩', '斗鱼', '虎牙', '抖音', '快手'];
const _tvMenuCategories = <String, (String, IconData, List<String>)>{
  'appearance': ('外观与界面', Icons.palette_outlined, ['外观与界面', '背景与壁纸', '界面模式']),
  'navigation': (
    '导航与平台',
    AstraIcons.grid,
    ['导航显示', '平台显示与排序', 'IPTV 设置', '标签管理'],
  ),
  'playback': ('播放与录制', AstraIcons.play, ['播放偏好', '录制设置']),
  'danmaku': ('弹幕与屏蔽', AstraIcons.dan, ['弹幕显示', '屏蔽规则', '本地互动']),
  'translation': (
    '实时字幕翻译',
    Icons.subtitles_outlined,
    ['电视实时字幕焦点设置', '局域网翻译主机 (18765)', '离线模型与双语样式'],
  ),
  'proxy': (
    '代理与 VPN',
    Icons.vpn_lock_rounded,
    ['代理订阅与分流 (sing-box)', '节点延迟测速', '局域网桥接地址'],
  ),
  'accounts': (
    '账号与同步',
    Icons.devices_rounded,
    ['平台账号', 'WebDAV 云端备份', '局域网设备同步', '播放遥控', '备份与恢复'],
  ),
  'general': (
    '系统与关于',
    Icons.info_outline_rounded,
    ['日志管理', '检查更新', '版本历史', '关于'],
  ),
};

extension _Television on _Frame {
  PureLiveTokens64 get _tv64Tokens =>
      theme.extension<PureLiveTokens64>() ??
      PureLiveTokens64.resolve(
        brightness: theme.brightness,
        accent: colors.primary,
        oled: oled,
        materiality: widget.materiality,
        highContrast: widget.highContrast,
        television: true,
      );

  bool _tv64ShowTopRim(PureLiveTokens64 t) =>
      t.isDark &&
      !t.highContrast &&
      t.materiality != MaterialityTier64.solidContrast;

  Widget _tv64TopRimOverlay(PureLiveTokens64 t) => Positioned(
    left: 0,
    right: 0,
    top: 0,
    height: 1,
    child: IgnorePointer(
      child: DecoratedBox(decoration: BoxDecoration(gradient: t.topSpecularRim)),
    ),
  );

  Widget _tv64Txt(
    String s, {
    double size = 14,
    bool bold = false,
    FontWeight? weight,
    Color? color,
    int lines = 1,
    bool tabular = false,
    double height = 1.36,
    double? letterSpacing,
    List<Shadow>? shadows,
  }) => Text(
    s,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size,
      fontWeight: weight ?? (bold ? FontWeight.w600 : FontWeight.w400),
      color: color ?? _tv64Tokens.ink,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: tabular ? const [ui.FontFeature.tabularFigures()] : null,
      shadows: shadows,
    ),
  );

  Widget _tv64LiveDot(PureLiveTokens64 t, {double size = 7}) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: t.liveDot,
        boxShadow: [
          BoxShadow(
            color: t.liveDot.withValues(alpha: 0.62),
            blurRadius: 5,
            spreadRadius: 0.8,
          ),
        ],
      ),
      child: SizedBox.square(dimension: size),
    ),
  );

  Widget _tv64Badge(
    PureLiveTokens64 t,
    String text, {
    bool live = false,
    bool accent = false,
    bool danger = false,
    IconData? icon,
    double fontSize = 14,
    bool tabular = true,
  }) {
    final bg = danger
        ? Color.alphaBlend(t.danger.withValues(alpha: 0.20), t.surface)
        : accent
        ? t.accentSoft
        : const Color(0xC7080C15);
    final border = danger
        ? t.danger.withValues(alpha: 0.48)
        : accent
        ? t.accent.withValues(alpha: 0.46)
        : Colors.white.withValues(alpha: 0.22);
    final fg = danger
        ? t.danger
        : accent
        ? t.onAccentSoft
        : Colors.white;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: bg,
        shape: SurfaceScale64.squircle(
          8,
          side: BorderSide(color: border, width: 0.8),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (live) ...[
              _tv64LiveDot(t, size: 6.5),
              const SizedBox(width: 6),
            ],
            if (icon != null) ...[
              Icon(icon, size: fontSize + 2, color: fg),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: _tv64Txt(
                text,
                size: fontSize,
                bold: true,
                color: fg,
                tabular: tabular,
                height: 1.24,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tv64CinemaScrim({bool fullPlayer = false}) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: fullPlayer
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xBA04070E),
                  Color(0x2804070E),
                  Colors.transparent,
                  Color(0x6E04070E),
                  Color(0xF204070E),
                ],
                stops: [0.0, 0.19, 0.42, 0.74, 1.0],
              )
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Color(0x38050810),
                  Color(0xC2050810),
                ],
                stops: [0.36, 0.72, 1.0],
              ),
      ),
    ),
  );

  Widget _tv64SquircleCard({
    required PureLiveTokens64 t,
    required Widget child,
    double radius = SurfaceScale64.card,
    Color? color,
    Color? borderColor,
    double? borderWidth,
    bool showRim = true,
    bool expand = false,
    Clip clipBehavior = Clip.antiAlias,
  }) {
    final shape = SurfaceScale64.squircle(
      radius,
      side: BorderSide(
        color: borderColor ?? t.cardHairline,
        width: borderWidth ?? t.borderWidth,
      ),
    );
    final rim = showRim && _tv64ShowTopRim(t);
    return Material(
      color: color ?? t.surface,
      surfaceTintColor: Colors.transparent,
      shape: shape,
      clipBehavior: clipBehavior,
      child: rim
          ? Stack(
              fit: expand ? StackFit.expand : StackFit.passthrough,
              children: [child, _tv64TopRimOverlay(t)],
            )
          : child,
    );
  }

  Widget _tv64IconEmblem(
    PureLiveTokens64 t,
    IconData icon, {
    double size = 44,
    double iconSize = 23,
    bool destructive = false,
    bool onVideo = false,
  }) {
    final tone = onVideo
        ? (destructive ? const Color(0xFFFF8A90) : Colors.white)
        : (destructive ? t.danger : t.accent);
    final fill = onVideo
        ? const Color(0xCC121824)
        : destructive
        ? Color.alphaBlend(t.danger.withValues(alpha: 0.16), t.surfaceSecondary)
        : t.accentSoft;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: fill,
        shape: SurfaceScale64.squircle(
          size * 0.28,
          side: BorderSide(
            color: tone.withValues(alpha: 0.36),
            width: t.borderWidth,
          ),
        ),
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(child: Icon(icon, size: iconSize, color: tone)),
      ),
    );
  }

  Widget _tv64TogglePill(PureLiveTokens64 t, {required bool on}) => DecoratedBox(
    decoration: BoxDecoration(
      color: on ? t.accent : t.surfaceElevated,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(
        color: on ? t.accent : t.hairline,
        width: 1.0,
      ),
    ),
    child: SizedBox(
      width: 46,
      height: 26,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Align(
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: on ? t.onAccent : t.inkMuted,
              shape: BoxShape.circle,
            ),
            child: const SizedBox.square(dimension: 18),
          ),
        ),
      ),
    ),
  );

  Color _tv64FloatingFill(
    PureLiveTokens64 t, {
    required bool active,
    required bool destructive,
  }) {
    if (destructive) {
      return Color.alphaBlend(
        t.danger.withValues(alpha: active ? 0.34 : 0.22),
        const Color(0xDC0A0E17),
      );
    }
    if (active) {
      return Color.alphaBlend(
        t.accent.withValues(alpha: 0.34),
        const Color(0xE80A1120),
      );
    }
    return const Color(0xD40B101B);
  }

  Widget _tv64Avatar(int i, {double radius = 24}) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.20),
        width: 1.0,
      ),
    ),
    child: face(i, radius: radius),
  );

  InputDecoration _tv64InputDecoration(
    PureLiveTokens64 t, {
    String? labelText,
    String? hintText,
    Widget? prefixIcon,
    double radius = SurfaceScale64.control,
  }) => InputDecoration(
    labelText: labelText,
    labelStyle: TextStyle(color: t.inkMuted, fontSize: 17),
    floatingLabelStyle: TextStyle(
      color: t.accent,
      fontSize: 17,
      fontWeight: FontWeight.w600,
    ),
    floatingLabelBehavior: labelText == null
        ? FloatingLabelBehavior.auto
        : FloatingLabelBehavior.always,
    hintText: hintText,
    hintStyle: TextStyle(color: t.inkSubtle, fontSize: 18),
    prefixIcon: prefixIcon,
    filled: true,
    fillColor: t.surfaceSecondary,
    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: t.cardHairline, width: t.borderWidth),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: t.cardHairline, width: t.borderWidth),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(
        width: 2.2,
        color: t.isDark ? Colors.white : t.accent,
      ),
    ),
  );

  Widget _tv64Divider(PureLiveTokens64 t, {bool vertical = false}) => vertical
      ? VerticalDivider(
          width: 44,
          thickness: t.borderWidth.clamp(0.8, 1.5),
          color: t.hairline.withValues(alpha: 0.80),
        )
      : Divider(
          height: 1,
          thickness: t.borderWidth.clamp(0.8, 1.5),
          color: t.hairline.withValues(alpha: 0.82),
        );

  Widget _tv64ProgressBar(
    PureLiveTokens64 t, {
    required double value,
    double height = 5,
    String? semanticsLabel,
    String? semanticsValue,
    bool overVideo = false,
  }) => ClipRRect(
    borderRadius: BorderRadius.circular(999),
    child: LinearProgressIndicator(
      value: value.clamp(0.0, 1.0),
      minHeight: height,
      semanticsLabel: semanticsLabel,
      semanticsValue: semanticsValue,
      color: t.accent,
      backgroundColor: overVideo
          ? Colors.white.withValues(alpha: 0.22)
          : t.surfaceElevated,
    ),
  );

  Widget _tv64GridCard(int i, {required int mode, required bool areas}) {
    final t = _tv64Tokens;
    final row = _stories[i % _stories.length];
    final offline = mode == 2;
    final archive = mode == 1;
    final titleText = b.id == 'detail.tvLong' && i == 0
        ? '风起雪山，等日照金山 · 徒步穿越海拔四千米的山间步道，沿途记录晨光与云海'
        : areas
        ? ['户外', '音乐', '美食', '游戏', '生活', '旅行', '数码', '电影'][i % 8]
        : row.$2;
    final badgeText = areas
        ? '热门分区'
        : archive
        ? '01:36:52'
        : offline
        ? '未开播'
        : row.$4;
    final subtitleText = areas ? '${18 + i} 个直播间' : row.$3;

    return _tv64SquircleCard(
      t: t,
      radius: SurfaceScale64.card,
      color: t.surface,
      borderColor: t.cardHairline,
      expand: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                photo(i),
                if (offline) const ColoredBox(color: Color(0x52050810)),
                _tv64CinemaScrim(),
                Positioned(
                  left: 10,
                  bottom: archive ? 11 : 9,
                  child: _tv64Badge(
                    t,
                    badgeText,
                    live: !offline && !archive && !areas,
                    fontSize: 13.5,
                    tabular: true,
                  ),
                ),
                if (archive)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _tv64ProgressBar(
                      t,
                      value: 0.26,
                      height: 3.5,
                      overVideo: true,
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _tv64Txt(titleText, bold: true, size: 18.5, color: t.ink),
                const SizedBox(height: 5),
                Row(
                  children: [
                    if (!areas) ...[
                      _tv64Avatar(i, radius: 10),
                      const SizedBox(width: 7),
                    ],
                    Expanded(
                      child: _tv64Txt(
                        subtitleText,
                        size: 14.5,
                        color: t.inkMuted,
                        tabular: areas,
                      ),
                    ),
                    const SizedBox(width: 6),
                    mark(i, 16),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget tvKey(
    String id,
    String title,
    IconData? icon,
    VoidCallback run, {
    bool active = false,
    bool first = false,
    bool wide = false,
    bool floating = false,
    bool fixed = false,
    Widget? prefix,
    String? value,
    VoidCallback? hold,
    bool destructive = false,
    bool? toggle,
  }) {
    final t = _tv64Tokens;
    final bg = floating
        ? _tv64FloatingFill(t, active: active, destructive: destructive)
        : destructive
        ? Color.alphaBlend(
            t.danger.withValues(alpha: active ? 0.22 : 0.11),
            t.surface,
          )
        : active
        ? t.accentSoft
        : t.surface;
    final borderColor = floating
        ? (destructive
              ? t.danger.withValues(alpha: 0.56)
              : active
              ? t.accent.withValues(alpha: 0.72)
              : Colors.white.withValues(alpha: 0.18))
        : destructive
        ? t.danger.withValues(alpha: 0.44)
        : active
        ? t.accent.withValues(alpha: 0.52)
        : t.cardHairline;
    final fg = destructive
        ? t.danger
        : floating
        ? Colors.white
        : active
        ? t.onAccentSoft
        : t.ink;
    final iconColor = destructive
        ? t.danger
        : floating
        ? (active ? t.accent : Colors.white.withValues(alpha: 0.92))
        : active
        ? t.accent
        : t.inkMuted;
    final text = _tv64Txt(
      title,
      size: wide ? 18.5 : 17,
      lines: wide ? 2 : 1,
      bold: active || wide,
      color: fg,
      tabular: true,
    );
    final showTopRim = floating || _tv64ShowTopRim(t);
    final cardShape = SurfaceScale64.squircle(
      SurfaceScale64.control,
      side: BorderSide(
        color: borderColor,
        width: floating || active ? 1.05 : t.borderWidth,
      ),
    );
    final inner = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: wide
            ? 17
            : b.id == 'ui.tv.video-areas'
            ? 12
            : 16,
        vertical: wide ? 14 : 15,
      ),
      child: Row(
        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (wide && active && !floating) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                color: destructive ? t.danger : t.accent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: const SizedBox(width: 3.5, height: 20),
            ),
            const SizedBox(width: 9),
          ],
          if (prefix != null || icon != null) ...[
            prefix ?? Icon(icon, size: wide ? 23 : 21, color: iconColor),
            const SizedBox(width: 11),
          ],
          if (wide) Expanded(child: text) else text,
          if (toggle != null) ...[
            const SizedBox(width: 12),
            _tv64TogglePill(t, on: toggle),
          ] else if (value != null) ...[
            const SizedBox(width: 14),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: b.width * .22),
              child: _tv64Txt(
                value,
                size: 15.5,
                bold: active,
                color: floating
                    ? Colors.white.withValues(alpha: 0.90)
                    : t.accent,
                lines: 2,
                tabular: true,
              ),
            ),
          ],
        ],
      ),
    );
    final surfaceBox = Material(
      color: bg,
      surfaceTintColor: Colors.transparent,
      shape: cardShape,
      clipBehavior: Clip.antiAlias,
      child: showTopRim
          ? Stack(
              fit: StackFit.passthrough,
              children: [inner, _tv64TopRimOverlay(t)],
            )
          : inner,
    );
    final body = _TvTarget(
      key: ValueKey(id),
      invoke: run,
      first: first,
      hold: hold,
      child: surfaceBox,
    );
    return fixed
        ? body
        : individual(
            id,
            title,
            icon ?? Icons.tune_rounded,
            run,
            body,
            active: active,
            words: true,
          );
  }

  Widget tvStrip(List<Widget> children) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    primary: false,
    child: Row(
      children: [
        for (final (i, w) in children.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          w,
        ],
      ],
    ),
  );

  Future<void> tvPick(
    BuildContext ctx,
    String key,
    String label,
    List<String> choices, {
    int initial = 0,
  }) async {
    final result = await shortChoice(
      ctx,
      label,
      choices,
      values[key] ?? initial,
      sites: choices == _tvPlatforms,
    );
    if (result != null && mounted) update(() => values[key] = result);
  }

  Widget tvShell(BuildContext ctx) {
    final t = _tv64Tokens;
    final home =
            b.id == 'tv.route.Initial' ||
            const {
              'ui.tv.favorites',
              'ui.tv.popular',
              'ui.tv.areas',
              'ui.tv.settings',
              'ui.tv.history',
            }.contains(b.id),
        area = b.id == 'tv.route.AreaRooms',
        search = b.id == 'tv.route.Search' || b.id == 'ui.tv.search';
    final active = tvCurrent;
    void choose(String k) {
      if (k == 'Search') {
        fire('tv.route.Search');
        return;
      }
      if (!home) {
        fire('tv.route.Initial/' + k);
        return;
      }
      update(() {
        values['tvItem'] = k;
        tab = _tvOrder64.indexOf(k);
        values.remove('filter');
        values.remove('tv-platform');
      });
    }

    final nav = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 2, 4, 22),
          child: Row(
            children: [
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: t.surfaceSecondary,
                  shape: SurfaceScale64.squircle(
                    10,
                    side: BorderSide(color: t.cardHairline, width: t.borderWidth),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Image(image: img('brand.png'), width: 26, height: 26),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: _TvTarget(
                  key: const ValueKey('tv:mode'),
                  invoke: () => fire('ui.tv.mode'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _tv64Txt('PureLive', size: 20, bold: true),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _tv64Txt('直播 / 视频 / 音乐', color: t.inkMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            primary: false,
            children: [
              for (final k in tvItems.where((x) => x != 'Settings'))
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: tvKey(
                    'tv:' + k,
                    _main64[k]!.$1,
                    active == k ? _main64[k]!.$3 : _main64[k]!.$2,
                    () => choose(k),
                    active: active == k,
                    wide: true,
                  ),
                ),
              for (final (key, title, icon, route) in _tvShortcuts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: tvKey('tv:$key', title, icon, () => fire(route),
                      wide: true, fixed: true),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: _tv64Divider(t),
              ),
              if (tvItems.contains('Settings'))
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: tvKey(
                    'tv:Settings',
                    _main64['Settings']!.$1,
                    active == 'Settings'
                        ? _main64['Settings']!.$3
                        : _main64['Settings']!.$2,
                    () => choose('Settings'),
                    active: active == 'Settings',
                    wide: true,
                  ),
                ),
              tvKey(
                'tv-arrange',
                '调整导航',
                Icons.tune_rounded,
                () => customize(ctx, section: 2),
                wide: true,
                fixed: true,
              ),
            ],
          ),
        ),
      ],
    );
    final heading = home
        ? _main64[active]!.$1
        : search
        ? '搜索'
        : area
        ? '户外旅行'
        : b.id == 'tv.shell.Mine'
        ? '本机数据'
        : b.artwork;
    final content = search
        ? tvFind(ctx)
        : area || home && active != 'Settings'
        ? tvShelf(ctx, area, active)
        : tvPreferences(ctx, home);
    return _tvKeys(
      Material(
        color: t.canvas,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: b.width * .046,
            vertical: b.height * .049,
          ),
          child: Row(
            textDirection: shared['tvSide'] == 1
                ? TextDirection.rtl
                : TextDirection.ltr,
            children: [
              SizedBox(width: b.profile == 'fire' ? 230 : 204, child: nav),
              _tv64Divider(t, vertical: true),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (!home) ...[
                          tvKey(
                            'leave',
                            '返回',
                            Icons.arrow_back_rounded,
                            () => fire('back'),
                            first: area && b.stage == 'loading',
                            fixed: true,
                          ),
                          const SizedBox(width: 15),
                        ],
                        Expanded(
                          child: _tv64Txt(
                            heading,
                            size: 27,
                            bold: true,
                            color: t.ink,
                            letterSpacing: -0.3,
                          ),
                        ),
                        if (home) _tvClock(),
                        if (values['more'] ?? b.stage.startsWith('scroll'))
                          _tv64Badge(
                            t,
                            '更多选项',
                            accent: true,
                            fontSize: 15,
                            tabular: false,
                          ),
                      ],
                    ),
                    const SizedBox(height: 19),
                    Expanded(child: content),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget tvStatus(
    String label,
    IconData icon,
    String hint, {
    String? action,
    VoidCallback? run,
    bool onVideo = false,
    bool first = true,
  }) {
    final t = _tv64Tokens;
    final titleColor = onVideo ? Colors.white : t.ink;
    final hintColor = onVideo ? const Color(0xFFD0D9E8) : t.inkMuted;
    return Center(
      child: SingleChildScrollView(
        primary: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _tv64IconEmblem(
              t,
              icon,
              size: 74,
              iconSize: 36,
              onVideo: onVideo,
            ),
            const SizedBox(height: 16),
            _tv64Txt(label, size: 24, bold: true, color: titleColor),
            const SizedBox(height: 7),
            _tv64Txt(hint, size: 17, color: hintColor, lines: 2),
            if (run != null) ...[
              const SizedBox(height: 22),
              tvKey(
                'retry',
                action!,
                null,
                run,
                first: first,
                fixed: true,
                active: true,
                floating: onVideo,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget tvShelf(BuildContext ctx, bool area, String active) {
    final filter = values['filter'] ?? 0;
    final filters = <String, List<String>>{
      'Favorite': ['已开播', '录播', '未开播'],
      'History': ['全部', '直播', '回放'],
    }[active];
    final int platform = values['tv-platform'] ?? 0;
    final int order = values['tv-sort'] ?? 0;
    const sorts = ['综合', '热度优先', '主播名排序'];
    final cols = b.profile == 'fire' ? 3 : 4;
    final staged = area && b.stage != 'main';
    final bool following = values['watchArea'] == true;
    final toolbar = tvStrip([
      if (area) ...[
        tvKey(
          'tool:batch',
          '批量关注',
          Icons.checklist_rounded,
          () => fire('ui.tv.batch'),
        ),
        tvKey(
          'tool:watch',
          following ? '已关注分区' : '关注分区',
          following ? AstraIcons.heartActive : AstraIcons.heart,
          () => update(() => values['watchArea'] = !following),
          active: following,
        ),
      ] else if (filters != null)
        for (final (i, label) in filters.indexed)
          tvKey(
            'tab:tv' + i.toString(),
            label,
            null,
            () => update(() => values['filter'] = i),
            active: filter == i,
          )
      else
        for (final (i, label) in _tvPlatforms.indexed)
          tvKey(
            'tab:tvsite' + i.toString(),
            label,
            null,
            () => update(() => values['tv-platform'] = i),
            active: platform == i,
            prefix: i > 0 ? mark(i - 1, 21) : null,
          ),
      if (filters != null)
        tvKey(
          'tool:tvsite',
          _tvPlatforms[platform],
          Icons.filter_list_rounded,
          () => tvPick(ctx, 'tv-platform', '直播平台', _tvPlatforms),
        ),
      if (area || filters != null)
        tvKey(
          'tool:tvsort',
          order == 0 ? '排序' : sorts[order],
          Icons.sort_rounded,
          () => tvPick(ctx, 'tv-sort', '排列方式', sorts),
        ),
      if (!area && active == 'Areas')
        tvKey(
          'tool:followAreas',
          '已关注分区',
          Icons.bookmarks_outlined,
          () => fire('ui.tv.followed-areas'),
        ),
      if (active == 'History') ...[
        tvKey(
          'tool:historyLimit',
          '保留数量',
          Icons.timelapse_rounded,
          () => fire('ui.tv.history-limit'),
        ),
        tvKey(
          'clear',
          '清空历史',
          Icons.delete_outline_rounded,
          () => fire('ui.tv.clear-history'),
          destructive: true,
          fixed: true,
        ),
      ],
      if (active == 'Favorite')
        tvKey(
          'tool:tvrefresh',
          '刷新',
          AstraIcons.refresh,
          () => fire('ui.tv.refresh'),
        ),
    ]);
    final candidates = List<int>.generate(_stories.length, (i) => i)
        .where(
          (i) =>
              _tvMatchesPlatform(i, platform) &&
              (active != 'History' || filter == 0 || i % 2 + 1 == filter),
        )
        .toList();
    if (order == 1)
      candidates.sort(
        (a, z) =>
            double.parse(_stories[z].$4.replaceAll('万', ''))
                .compareTo(double.parse(_stories[a].$4.replaceAll('万', ''))),
      );
    if (order == 2)
      candidates.sort((a, z) => _stories[a].$3.compareTo(_stories[z].$3));
    final result = !staged
        ? tvGrid(
            candidates,
            cols: cols,
            mode: active == 'Favorite'
                ? filter
                : active == 'History'
                ? 1
                : 0,
            areas: !area && active == 'Areas',
            history: active == 'History',
          )
        : b.stage == 'loading'
        ? tvGrid([0, 1, 2, 3, 4, 5, 6, 7], cols: cols, loading: true)
        : b.stage == 'empty'
        ? tvStatus(
            '这个分区暂时没有直播',
            AstraIcons.emptyFollowing,
            '在其他分区找找正在开播的主播',
            action: '浏览分区',
            run: () => fire('tv.route.Initial/Areas'),
          )
        : tvStatus(
            '分区加载失败',
            AstraIcons.loadError,
            '连接恢复后可以重新加载当前分区',
            action: '重新加载',
            run: () => fire('stage:main'),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!staged) ...[toolbar, const SizedBox(height: 16)],
        Expanded(child: result),
      ],
    );
  }

  Widget tvGrid(
    List<int> rows, {
    int cols = 4,
    int mode = 0,
    bool areas = false,
    bool loading = false,
    bool history = false,
    bool people = false,
    bool first = true,
  }) {
    final t = _tv64Tokens;
    if (rows.isEmpty)
      return tvStatus('没有匹配的内容', AstraIcons.emptyFollowing, '请切换平台或调整筛选条件');
    final count = people ? 2 : cols;
    return LayoutBuilder(
      builder: (context, box) {
        final cell = (box.maxWidth - 14 * (count - 1)) / count;
        final scale = MediaQuery.textScalerOf(context).scale(18) / 18;
        return GridView.builder(
          primary: false,
          padding: const EdgeInsets.only(bottom: 16),
          itemCount: rows.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: count,
            mainAxisExtent: people
                ? 96 * scale
                : cell * 9 / 16 + 35 + 51 * scale,
            crossAxisSpacing: 14,
            mainAxisSpacing: 15,
          ),
          itemBuilder: (context, j) {
            final i = rows[j], row = _stories[i];
            final type = history ? (i.isEven ? 0 : 1) : mode;
            if (loading) {
              return _tv64SquircleCard(
                t: t,
                radius: SurfaceScale64.card,
                color: t.surface,
                borderColor: t.cardHairline,
                expand: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: ColoredBox(color: t.surfaceSecondary)),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: t.surfaceElevated,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: SizedBox(width: cell * 0.68, height: 14),
                          ),
                          const SizedBox(height: 8),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: t.surfaceElevated.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: SizedBox(width: cell * 0.42, height: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }
            void visit() {
              if (!areas && type == 0) return _openTvRoom(i);
              fire(areas ? 'tv.route.AreaRooms'
                  : type == 1 ? 'ui.tv.video-player' : 'ui.tv.favorites');
            }
            return _TvTarget(
              key: ValueKey('result-$i-$people-$type'),
              onFocused: b.id == 'detail.tvLong'
                  ? () {
                      final title = i == 0
                          ? '风起雪山，等日照金山 · 徒步穿越海拔四千米的山间步道，沿途记录晨光与云海'
                          : row.$2;
                      if (values['long'] != title)
                        update(() => values['long'] = title);
                    }
                  : null,
              first:
                  j ==
                      (b.id == 'detail.tvEdge'
                          ? math.min(count - 1, rows.length - 1)
                          : 0) &&
                  first,
              invoke: visit,
              radius: SurfaceScale64.card,
              child: people
                  ? _tv64SquircleCard(
                      t: t,
                      radius: SurfaceScale64.card,
                      color: t.surface,
                      borderColor: t.cardHairline,
                      expand: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Row(
                          children: [
                            _tv64Avatar(i, radius: 26),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _tv64Txt(
                                    row.$3,
                                    size: 19,
                                    bold: true,
                                    color: t.ink,
                                  ),
                                  const SizedBox(height: 3),
                                  _tv64Txt(
                                    row.$2,
                                    size: 15,
                                    color: t.inkMuted,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            DecoratedBox(
                              decoration: ShapeDecoration(
                                color: t.surfaceSecondary,
                                shape: SurfaceScale64.squircle(
                                  10,
                                  side: BorderSide(
                                    color: t.cardHairline,
                                    width: t.borderWidth,
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(7),
                                child: mark(i, 22),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _tv64GridCard(i, mode: type, areas: areas),
            );
          },
        );
      },
    );
  }

  Widget tvFind(BuildContext ctx) {
    final t = _tv64Tokens;
    final int channel = values['tv-platform'] ?? 0;
    final String stage = values['find'] ?? b.stage;
    final people = stage == 'people', recent = stage == 'recent';
    void go(String s) => update(() {
      values['find'] = s;
      if (s == 'main' || s == 'people') values['term'] = finder.text.trim();
    });
    void search() {
      final term = finder.text.trim();
      update(() {
        values['term'] = term;
        values['find'] = term.isEmpty
            ? 'recent'
            : people
            ? 'people'
            : 'results';
        if (term.isNotEmpty) {
          final recent = List<String>.from(values['recent'] ?? _recentTv);
          recent.remove(term);
          recent.insert(0, term);
          values['recent'] = recent.take(8).toList();
        }
      });
    }

    final term = values['term'] ?? (b.stage == 'people' ? '阿' : '');
    final matches = [
      for (final (i, row) in _stories.indexed)
        if (_tvMatchesPlatform(i, channel) &&
            ('${row.$2}${row.$3}'.contains(term) ||
                term == '户外旅行' && [0, 2, 3, 5, 6, 7].contains(i) ||
                term == '音乐现场' && i == 4))
          i,
    ];
    final words = List<String>.from(values['recent'] ?? _recentTv);
    final results = stage == 'loading'
        ? tvStatus(
            '正在搜索',
            Icons.search_rounded,
            '从' + _tvPlatforms[channel] + '查找“' + finder.text + '”',
            action: '取消搜索',
            run: () => go('recent'),
          )
        : stage == 'error'
        ? tvStatus(
            '搜索未完成',
            AstraIcons.loadError,
            '已保留关键词，可以直接重试',
            action: '重新搜索',
            run: search,
          )
        : stage == 'empty' || !recent && matches.isEmpty
        ? tvStatus(
            '没有匹配结果',
            AstraIcons.emptyFollowing,
            '换个平台，或输入其他关键词',
            action: '修改关键词',
            first: stage != 'main' && !people,
            run: () => settingsFocus.requestFocus(),
          )
        : recent
        ? ListView(
            primary: false,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _tv64Txt('最近搜索', bold: true, size: 21, color: t.ink),
                  ),
                  if (words.isNotEmpty)
                    tvKey(
                      'clear',
                      '清空历史',
                      Icons.delete_outline_rounded,
                      () async {
                        if (await tvConfirm(
                          ctx,
                          '清空搜索历史',
                          '将移除本页的 ${words.length} 条搜索记录。',
                          '清空',
                        ))
                          update(() => values['recent'] = <String>[]);
                      },
                      destructive: true,
                      fixed: true,
                    ),
                ],
              ),
              const SizedBox(height: 13),
              if (words.isEmpty)
                _tv64Txt('暂无历史记录', color: t.inkMuted, size: 19),
              for (final (i, word) in words.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: tvKey(
                    'word-' + word,
                    word,
                    Icons.history_rounded,
                    () {
                      finder.text = word;
                      search();
                    },
                    first: i == 0,
                    wide: true,
                    fixed: true,
                    hold: () =>
                        update(() => values['recent'] = words..remove(word)),
                  ),
                ),
            ],
          )
        : tvGrid(
            matches,
            people: people,
            cols: b.profile == 'fire' ? 3 : 4,
            first: stage != 'main' && stage != 'people',
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: finder,
                focusNode: settingsFocus,
                textInputAction: TextInputAction.search,
                style: TextStyle(fontSize: 19, color: t.ink),
                cursorColor: t.accent,
                decoration: _tv64InputDecoration(
                  t,
                  hintText: '房间标题或主播名称',
                  prefixIcon: Icon(AstraIcons.search, color: t.inkMuted),
                  radius: SurfaceScale64.card,
                ),
                onSubmitted: (_) => search(),
              ),
            ),
            const SizedBox(width: 12),
            tvKey('go', '搜索', null, search, active: true, fixed: true),
            const SizedBox(width: 12),
            tvKey(
              'browse:phone',
              '手机输入',
              Icons.phone_android_rounded,
              () => fire('ui.tv.phone-input'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        tvStrip([
          tvKey(
            'tab:rooms',
            '直播间',
            AstraIcons.play,
            () => go('main'),
            first: stage == 'main',
            active: stage == 'main' || stage == 'results',
          ),
          tvKey(
            'tab:people',
            '主播',
            Icons.person_outline_rounded,
            () => go('people'),
            first: people,
            active: people,
          ),
          tvKey(
            'tool:searchScope',
            _tvPlatforms[channel],
            Icons.layers_outlined,
            () => tvPick(ctx, 'tv-platform', '查找范围', _tvPlatforms),
          ),
          tvKey(
            'tab:recent',
            '最近搜索',
            Icons.history_rounded,
            () => go('recent'),
            active: recent,
          ),
        ]),
        const SizedBox(height: 19),
        Expanded(child: results),
      ],
    );
  }

  static const _recentTv = ['户外旅行', '音乐现场', '游戏直播'];

  Widget tvLive(BuildContext ctx) {
    final t = _tv64Tokens;
    final int room = _preferences.watch['tvRoom'] ?? 0;
    final story = _stories[room];
    if (waitingRoom)
      return _tvKeys(
        Stack(
          fit: StackFit.expand,
          children: [
            photo(room),
            const ColoredBox(color: Color(0xD8080C14)),
            if (b.stage == 'error')
              tvStatus(
                '直播暂时中断',
                AstraIcons.loadError,
                '检查网络后可重新连接当前房间',
                action: '重新连接',
                run: () => fire('stage:main'),
                onVideo: true,
              )
            else
              tvStatus(
                '正在连接直播源',
                Icons.graphic_eq_rounded,
                story.$2,
                onVideo: true,
              ),
            Positioned(
              left: b.width * .05,
              top: b.height * .05,
              child: tvKey(
                'leave',
                '返回',
                Icons.arrow_back_rounded,
                () => fire('back'),
                floating: true,
                fixed: true,
                first: b.stage == 'loading',
              ),
            ),
          ],
        ),
      );
    if (b.stage == 'lock')
      return _tvKeys(
        Stack(
          fit: StackFit.expand,
          children: [
            photo(room),
            Positioned(
              right: b.width * .05,
              top: b.height * .45,
              child: tvKey(
                'unlock',
                '解锁',
                AstraIcons.lockActive,
                () => fire('stage:main'),
                floating: true,
                fixed: true,
                first: true,
              ),
            ),
          ],
        ),
      );
    if (b.stage == 'clean' || !show)
      return InkWell(
        autofocus: true,
        onTap: () =>
            b.stage == 'clean' ? fire('stage:main') : update(() => show = true),
        child: _tvRoomFilm(room),
      );
    final int quality = values['quality'] ?? 0, line = values['line'] ?? 0;
    return _tvKeys(
      Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: () => update(() => show = false),
            child: _tvRoomFilm(room),
          ),
          _tv64CinemaScrim(fullPlayer: true),
          if (paused)
            Center(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: const Color(0xD6080C15),
                  shape: SurfaceScale64.squircle(
                    SurfaceScale64.panel,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 1.0,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 26,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.pause_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                      const SizedBox(width: 10),
                      _tv64Txt(
                        '已暂停',
                        size: 22,
                        bold: true,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: b.width * .05,
              vertical: b.height * .05,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    tvKey(
                      'back',
                      '返回',
                      Icons.arrow_back_rounded,
                      () => fire('back'),
                      fixed: true,
                      floating: true,
                    ),
                    const Spacer(),
                    tvKey(
                      'tool:refresh',
                      values['refreshes'] == null
                          ? '刷新'
                          : '已刷新 · ' + values['refreshes'].toString(),
                      AstraIcons.refresh,
                      () => update(
                        () => values['refreshes'] =
                            (values['refreshes'] ?? 0) + 1,
                      ),
                      floating: true,
                    ),
                    const SizedBox(width: 12),
                    tvKey(
                      'tool:play',
                      paused ? '继续播放' : '暂停',
                      paused ? AstraIcons.play : Icons.pause_rounded,
                      () => update(() => paused = !paused),
                      floating: true,
                    ),
                  ],
                ),
                const Spacer(),
                _tv64Txt(
                  story.$2,
                  size: 32,
                  bold: true,
                  color: Colors.white,
                  letterSpacing: -0.35,
                  shadows: const [
                    Shadow(
                      color: Color(0x99000000),
                      blurRadius: 14,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _tv64Avatar(room, radius: 17),
                    const SizedBox(width: 12),
                    _tv64LiveDot(t, size: 7.5),
                    const SizedBox(width: 8),
                    Flexible(
                      child: _tv64Txt(
                        story.$3 + '   ·   ' + story.$4 + ' 人气',
                        size: 18,
                        bold: true,
                        color: Colors.white.withValues(alpha: 0.92),
                        tabular: true,
                        shadows: const [
                          Shadow(
                            color: Color(0x8A000000),
                            blurRadius: 10,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                tvStrip([
                  tvKey(
                    'tool:quality',
                    _quality64[quality],
                    AstraIcons.quality,
                    () => tvPick(ctx, 'quality', '画质', _quality64),
                    first: true,
                    floating: true,
                  ),
                  tvKey(
                    'tool:line',
                    _routes64[line],
                    Icons.alt_route_rounded,
                    () => tvPick(ctx, 'line', '线路', _routes64),
                    floating: true,
                  ),
                  tvKey(
                    'tool:dan',
                    dan ? '弹幕开' : '弹幕关',
                    AstraIcons.dan,
                    () => update(() => dan = !dan),
                    floating: true,
                    active: dan,
                  ),
                  tvKey(
                    'tool:follow',
                    followed ? '已关注' : '关注',
                    followed ? AstraIcons.heartActive : AstraIcons.heart,
                    () => update(() => followed = !followed),
                    floating: true,
                    active: followed,
                  ),
                  tvKey(
                    'tool:rooms',
                    '房间列表',
                    Icons.view_list_rounded,
                    () => fire('ui.tv.room-list'),
                    floating: true,
                  ),
                  tvKey(
                    'tool:prefs',
                    '更多设置',
                    AstraIcons.prefs,
                    () => fire('ui.tv.room-settings'),
                    floating: true,
                  ),
                  for (final (route, label, icon) in const [
                    ('proxy.tv', '代理与 VPN', Icons.vpn_lock_rounded),
                    ('translation.companion_host', '翻译主机', Icons.devices_rounded),
                    ('tv.issue362_caption_focus', '字幕焦点', Icons.subtitles_outlined),
                  ])
                    tvKey('tool:$route', label, icon, () => fire(route),
                        floating: true, fixed: true),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
