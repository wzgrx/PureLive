part of 'framework.dart';

const _tvOrder64 = [
  'Favorite',
  'Popular',
  'Areas',
  'Search',
  'History',
  'Settings',
];

const _areas64 = [
  'appearance',
  'navigation',
  'playback',
  'danmaku',
  'recording',
  'accounts',
  'platforms',
  'iptv',
  'backupSync',
  'remoteCast',
  'general',
  'about',
];
const _options64 = [
  '外观与主题',
  '导航与布局',
  '播放与解码',
  '弹幕与屏蔽',
  '录制设置',
  '平台账号',
  '平台与刷新',
  'IPTV 直播源',
  '备份与同步',
  '遥控与投屏',
  '通用与网络',
  '关于与更新',
];
const _examples64 = [
  '主题、纯黑、配色、材质、动效与字体',
  '首页底栏与侧栏、多画面入口与列表分页',
  '清晰度、画面比例、快捷槽、解码内核与 HUD',
  '实时预览、样式预设、屏蔽词、小窗与互动',
  '默认清晰度、弹幕录制、目录与空间上限',
  'B站扫码与多账号、斗鱼、虎牙、抖音等 9 站',
  '平台排序、首选平台、自动刷新、提醒与人数',
  '播放列表、EPG 节目单与订阅源同步',
  'WebDAV 云端同步、局域网互传与本地备份',
  '局域网播放遥控与跨设备屏幕镜像',
  '刷新率、手动代理、定时退出、剪贴板与诊断',
  '当前版本 6.4、多镜像在线更新与版本历史',
];
const _icons64 = [
  Icons.palette_outlined,
  AstraIcons.grid,
  AstraIcons.play,
  AstraIcons.dan,
  AstraIcons.rec,
  Icons.person_outline_rounded,
  Icons.layers_outlined,
  Icons.live_tv_rounded,
  Icons.cloud_outlined,
  AstraIcons.cast,
  AstraIcons.prefs,
  Icons.info_outline_rounded,
];

extension _Options on _Frame {
  Widget splash() => Builder(
    builder: (ctx) {
      final tokens = PureLiveTokens64.of(ctx);
      final cfg = InteractionConfig64.of(ctx);
      final quiet = widget.reduce ||
          cfg.reducedMotion ||
          cfg.motionProfile == MotionProfile64.ink;
      final side = (math.min(b.width, b.height) * .24).clamp(72.0, 124.0);
      final badgeRadius = (side * 0.24).clamp(18.0, 28.0);
      final showTagline = b.height >= 420 && b.width >= 280;
      final emblemShape = SurfaceScale64.squircle(
        badgeRadius,
        side: BorderSide(
          color: tokens.isDark
              ? tokens.cardHairline.withValues(alpha: 0.92)
              : tokens.cardHairline,
          width: tokens.borderWidth,
        ),
      );
      final showTopRim = tokens.isDark &&
          !tokens.highContrast &&
          tokens.materiality != MaterialityTier64.solidContrast;

      return DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.canvas,
          gradient: tokens.isOled
              ? null
              : RadialGradient(
                  center: const Alignment(0, -0.35),
                  radius: 1.05,
                  colors: [
                    Color.alphaBlend(
                      tokens.accent.withValues(alpha: tokens.isDark ? 0.14 : 0.08),
                      tokens.canvas,
                    ),
                    tokens.canvas,
                  ],
                  stops: const [0.0, 0.78],
                ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tokens.surface,
                    shape: emblemShape,
                    shadows: tokens.softShadows,
                ),
                child: ClipPath(
                  clipper: ShapeBorderClipper(shape: emblemShape),
                  child: SizedBox.square(
                    dimension: side + 20,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(10),
                          child: Image(
                            image: img('brand.png'),
                            width: side,
                            height: side,
                          ),
                        ),
                        if (showTopRim)
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            height: 1,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: tokens.topSpecularRim,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'PureLive',
                style: TextStyle(
                  fontSize: b.wide ? 30 : 25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: tokens.ink,
                  height: 1.2,
                ),
              ),
              if (showTagline) ...[
                const SizedBox(height: 8),
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tokens.surfaceSecondary,
                    shape: SurfaceScale64.squircle(
                      12,
                      side: BorderSide(
                        color: tokens.cardHairline.withValues(alpha: 0.7),
                        width: 0.75,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 4,
                    ),
                    child: Text(
                      '多平台直播聚合',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.inkMuted,
                        height: 1.3,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 26),
              SizedBox(
                width: (side * 1.48).clamp(112.0, 192.0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    semanticsLabel: '启动中',
                    value: quiet ? 0.44 : null,
                    minHeight: 3.5,
                    color: tokens.accent,
                    backgroundColor: tokens.accentSoft,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    },
  );

  Widget guard(BuildContext ctx) {
    final tokens = PureLiveTokens64.of(ctx);
    final medallionShape = SurfaceScale64.squircle(
      20,
      side: BorderSide(
        color: tokens.accent.withValues(alpha: tokens.isDark ? 0.34 : 0.22),
        width: tokens.borderWidth,
      ),
    );
    return frame(
      ctx,
      b.title,
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 415),
            child: Column(
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tokens.accentSoft,
                    shape: medallionShape,
                  ),
                  child: SizedBox.square(
                    dimension: 68,
                    child: Icon(
                      b.id.contains('QR') || b.id == 'route.QrScan'
                          ? Icons.qr_code_scanner_rounded
                          : Icons.lock_outline_rounded,
                      size: 34,
                      color: tokens.accent,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                txt(b.title, size: 20, bold: true, lines: 3, color: tokens.ink),
                const SizedBox(height: 14),
                if (b.stage == 'error')
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: tokens.danger.withValues(alpha: 0.12),
                      shape: SurfaceScale64.squircle(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: txt('连接失败，请稍后重试', color: tokens.danger, bold: true),
                    ),
                  )
                else if (b.stage == 'loading')
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: .57,
                      minHeight: 3.5,
                      color: tokens.accent,
                      backgroundColor: tokens.accentSoft,
                    ),
                  ),
                const SizedBox(height: 16),
                if (b.stage.startsWith('scroll')) ...[
                  note('连接与校验'),
                  RoomSettingGroup(
                    children: [setting('校验登录状态'), setting('只保存在本机+')],
                  ),
                ] else
                  RoomSettingGroup(
                    children: [for (final s in b.items) setting(s)],
                  ),
                const SizedBox(height: 16),
                txt('仅用于界面预览，不收集账号资料', color: tokens.inkMuted, size: 12),
              ],
            ),
          ),
        ),
      ),
      dock: false,
    );
  }
  Widget setting(
    String raw, {
    IconData? icon,
    String? hint,
    String? to,
    bool? checked,
  }) {
    final sep = raw.indexOf(RegExp('[>=]'));
    final flip = raw.endsWith('+') || raw.endsWith('-') || checked != null;
    final name = sep > 0
        ? raw.substring(0, sep)
        : flip && checked == null && raw.length > 1
        ? raw.substring(0, raw.length - 1)
        : raw;
    final val = sep > 0 ? raw.substring(sep + 1) : '';
    final on = values[raw] ?? (checked ?? raw.endsWith('+'));
    void run() {
      if (flip) {
        update(() {
          values[raw] = !on;
          if (b.id == 'route.RemoteSync') values.remove('deviceNote');
        });
        return;
      }
      if (name == '导航与布局') {
        customize(viewport.currentContext!);
        return;
      }
      if (name == '房间卡片') {
        launchTool(viewport.currentContext!, 'cards');
        return;
      }
      if (name == '关于与更新') {
        fire('route.About');
        return;
      }
      fire(to ?? name);
    }

    final row = ListTile(
      minTileHeight:
          b.id == 'route.Toolbox' && (b.height < 460 || b.width < 350)
          ? 60
          : null,
      onTap: run,
      leading: icon == null ? null : Icon(icon, size: 21),
      title: txt(name, lines: 3, bold: b.tv, size: b.tv ? 18 : 15),
      subtitle: hint == null || hint.isEmpty
          ? null
          : txt(
              hint,
              lines: 3,
              size: b.tv ? 15 : 12,
              color: colors.onSurfaceVariant,
            ),
      trailing: flip
          ? Switch.adaptive(value: on == true, onChanged: (_) => run())
          : val.isEmpty
          ? Icon(
              Icons.chevron_right_rounded,
              color: colors.onSurfaceVariant,
              size: 19,
            )
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.min(113, b.width * .25),
              ),
              child: Text(
                val,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: colors.primary,
                  height: 1.4,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
    );
    if (!itemEnabled ||
        name.isEmpty ||
        name.length > 35 ||
        RegExp(
          r'验证码|密钥|授权|同意|登录|绑定|注销|密码|令牌|口令|清空|重置|移除|删除|付款|退出|确认|配对|复制|导出|安全|Cookie|https?://|^\d\d:',
        ).hasMatch(name) ||
        [
          'translation.original',
          'translation.chat',
          'translation.history',
        ].contains(b.id))
      return row;
    final id = 'setting:' + (to ?? name);
    if (bits.containsKey(id)) return row;
    return individual(
      id,
      name,
      icon ?? (flip ? Icons.toggle_on_outlined : Icons.tune_rounded),
      run,
      row,
      words: true,
      active: flip && on == true,
    );
  }

  Widget options(BuildContext ctx) {
    final cfg = b.config;
    final page = b.id.startsWith('category.');
    final panel =
        ['dialog', 'sheet', 'menu', 'overlay'].contains(b.record['type']) &&
        cfg.isEmpty &&
        !page;
    final items = b.items;
    final start = b.stage.startsWith('scroll')
        ? math.min(
            math.max(0, items.length - 1),
            (int.tryParse(b.stage.substring(6)) ?? 0) * 4,
          )
        : 0;
    final help = b.meta['note']?.toString() ?? '';
    final body = scroll([
      if (!panel)
        note(
          b.stage != 'main'
              ? b.label
              : b.artwork != b.title
              ? b.artwork
              : groupTitle(b.group),
        ),
      if (b.kind == 'form' || b.kind == 'editor' || b.kind == 'proxy')
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            decoration: InputDecoration(
              hintText: items.firstOrNull ?? b.title,
              filled: true,
              fillColor: PureLiveTokens64.of(ctx).surface,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(SurfaceScale64.control),
                borderSide: BorderSide(
                  color: PureLiveTokens64.of(ctx).cardHairline,
                  width: PureLiveTokens64.of(ctx).borderWidth,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(SurfaceScale64.control),
                borderSide: BorderSide(
                  color: PureLiveTokens64.of(ctx).accent,
                  width: 1.4,
                ),
              ),
            ),
          ),
        ),
      if (b.kind == 'progress')
        Padding(
          padding: const EdgeInsets.all(12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: .62,
              minHeight: 4,
              color: PureLiveTokens64.of(ctx).accent,
              backgroundColor: PureLiveTokens64.of(ctx).accentSoft,
            ),
          ),
        ),
      if (b.kind == 'confirm' || b.kind == 'wipe' || b.kind == 'quit')
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: txt(help.isEmpty ? b.artwork : help, size: 15, lines: 5),
        ),
      if (items.isNotEmpty)
        RoomSettingGroup(
          children: [
            for (final (i, t) in items.skip(start).indexed)
              setting(
                t,
                icon: page ? _icons64[(i + start) % _icons64.length] : null,
              ),
          ],
        ),
      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: txt(b.artwork, size: 16, bold: true, lines: 4),
        ),
      if (help.isNotEmpty && b.kind != 'confirm')
        Padding(
          padding: const EdgeInsets.all(12),
          child: txt(help, lines: 5, size: 13, color: colors.onSurfaceVariant),
        ),
      if (['confirm', 'wipe', 'quit'].contains(b.kind))
        FilledButton.tonal(
          onPressed: () => fire('confirm'),
          child: const Text('确认'),
        ),
    ]);
    if (panel) {
      final video = ['room', 'chat', 'media', 'multi'].contains(b.group);
      final confirmation = {'confirm', 'quit', 'wipe'}.contains(b.kind);
      final rect = confirmation
          ? Rect.fromCenter(
              center: canvasSize.center(Offset.zero),
              width: math.min(420, b.width - 24),
              height: math.min(
                b.height - 24,
                252.0 + math.min(3, items.length) * 56,
              ),
            )
          : PanelGeometry64.bounds(
              canvasSize,
              PanelMode64.tools,
              left: widget.hand,
              preferredWidth: 414,
            );
      return Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(child: video ? film() : libraryGrid()),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => fire('back'),
            child: const ColoredBox(color: Color(0x5206101d)),
          ),
          Positioned.fromRect(
            rect: rect,
            child: SurfacePanel64(
              bounds: rect,
              available: canvasSize,
              grouped: true,
              child: Column(
                children: [
                  PanelTitle64(b.artwork, close: () => fire('back')),
                  Divider(
                    height: 1,
                    thickness: PureLiveTokens64.of(ctx).borderWidth,
                    color: PureLiveTokens64.of(ctx).hairline,
                  ),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return frame(
      ctx,
      b.title,
      Column(
        children: [
          if (b.group == 'room' && b.height > 570 && cfg.isEmpty)
            SizedBox(height: math.min(198, b.width * 9 / 16), child: film()),
          if (b.stage != 'main' && !b.stage.startsWith('scroll'))
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 16, top: 10),
                child: capsule(b.label),
              ),
            ),
          Expanded(
            child: ['empty', 'loading', 'error'].contains(b.stage)
                ? stateView()
                : body,
          ),
        ],
      ),
    );
  }

  String groupTitle(String s) =>
      const {
        'room': '播放与画面',
        'home': '关注与导航',
        'account': '账号管理',
        'settings': '选项',
        'record': '录制与文件',
        'remote': '连接与设备',
        'data': '数据管理',
        'system': '系统',
        'chat': '样式与互动',
        'iptv': '频道与节目',
      }[s] ??
      b.title;
  Widget television(BuildContext ctx) => tvShell(ctx);
}
