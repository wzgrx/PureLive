part of 'framework.dart';

/// Display choices for Studio's catalog, menus and sample images. Keep the
/// order of videoFitIndex and the names of portraitFullscreenDisplayMode.
abstract final class StudioVideoModes64 {
  static const labels = ['完整显示', '居中裁剪', '拉伸铺满', '按高度', '按宽度', '仅缩小'];
  static const fits = [
    BoxFit.contain,
    BoxFit.cover,
    BoxFit.fill,
    BoxFit.fitHeight,
    BoxFit.fitWidth,
    BoxFit.scaleDown,
  ];
  static const portrait = {
    'complete': '完整显示',
    'ambient': '氛围背景',
    'balanced': '适度裁剪',
    'cover': '铺满画面',
  };
  static const wallLabels = ['跟随全局画面比例', ...labels];

  // The category directory keeps its existing short default summaries.
  static String settingLabel(String key, String option) =>
      switch ((key, option)) {
        ('setting.video_fit', '默认比例') => labels.first,
        ('setting.portrait_display', '氛围填充') => portrait['ambient']!,
        _ => option,
      };

  static int fitIndex(Object? value) =>
      value is int && value >= 0 && value < fits.length ? value : 0;

  static BoxFit portraitFit(String mode, double source, double viewport) {
    final ratio = source / viewport;
    return mode == 'cover' || mode == 'balanced' && ratio > .82 && ratio < 1.22
        ? BoxFit.cover
        : BoxFit.contain;
  }
}

// This preview uses the bundled fly_2.jpg at its native aspect ratio. An
// injected player has its own sizing and decoder, so never wrap or mirror it.
Widget _fitSample64(
  ImageProvider image, {
  int index = 0,
  String? portrait,
  bool mirrored = false,
}) => LayoutBuilder(
  builder: (context, constraints) {
    final fit = portrait == null
        ? StudioVideoModes64.fits[StudioVideoModes64.fitIndex(index)]
        : StudioVideoModes64.portraitFit(
            portrait,
            1200 / 1182,
            constraints.biggest.aspectRatio,
          );
    final foreground = Image(
      key: const ValueKey('fit-preview'),
      image: image,
      fit: fit,
      gaplessPlayback: true,
    );
    return ColoredBox(
      color: Colors.black,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (portrait == 'ambient' &&
                !MediaQuery.disableAnimationsOf(context)) ...[
              ImageFiltered(
                key: const ValueKey('fit-ambient'),
                imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Image(image: image, fit: BoxFit.cover),
              ),
              const ColoredBox(color: Colors.black54),
            ],
            if (mirrored)
              Transform.flip(
                key: const ValueKey('fit-mirror'),
                flipX: true,
                child: foreground,
              )
            else
              foreground,
          ],
        ),
      ),
    );
  },
);

const _dialogue = [
  ('海风', '这里是哪里呀？'),
  ('山野来信', '今天的云好漂亮，像一幅画。'),
  ('小橘子', '终于赶上直播了！'),
  ('北纬三十度', '能听到风吹经幡的声音'),
  ('阿岚在路上', '今天在雪山脚下，等太阳出来。'),
  ('十七', '风好大，注意保暖呀'),
  ('新月', '送出 星光 × 5'),
  ('青柠汽水', '这就是我想去的地方'),
  ('远行的猫', '开到原画太清楚了'),
  ('南岛', '等一场金色的日落。'),
];

extension _Watch on _Frame {
  bool get channelGuide => b.id == 'site.iptv';

  // These provider routes have no remote stream in SourceRegistry.chat.
  // IPTV owns the programme guide instead of a discussion panel.
  bool get localChatOnly =>
      const {'site.inke', 'site.weibo', 'site.liveme'}.contains(b.id);

  int? get currentRoom {
    final picked = values['activeRoom'];
    if (picked is int && picked >= 0 && picked < _stories.length) return picked;
    if (b.id == 'route.LivePlay' && _preferences.watch.containsKey('activeRoom')) {
      return _preferences.watch['activeRoom'];
    }
    final ref = widget.entrySection;
    if (b.id != 'route.LivePlay' || ref == null || !ref.startsWith('history:'))
      return null;
    final i = int.tryParse(ref.substring(8));
    return i != null && i >= 0 && i < _watchMinutes.length && i.isEven
        ? i
        : null;
  }

  bool get _roomFollowing {
    final id = currentRoom;
    return id == null ? followed : _subscribed.contains(id);
  }

  String get _roomMessage => switch (currentRoom) {
    2 => '这边的灯塔看得真清楚！',
    4 => '这首歌好听！',
    null || 0 => '好清楚的雪山！',
    final id => _stories[id].$2,
  };

  List<(String, String)> get _roomDialogue {
    final id = currentRoom;
    if (id == null || id == 0) return _dialogue;
    if (id != 2 && id != 4) {
      final story = _stories[id];
      return [..._dialogue]
        ..[1] = ('山野来信', story.$2)
        ..[3] = ('北纬三十度', '刚刚赶上！')
        ..[4] = (story.$3, '欢迎来到直播间！')
        ..[5] = ('十七', '谢谢分享！')
        ..[9] = ('南岛', '下次什么时候开播？');
    }
    final sea = id == 2;
    return [
      _dialogue.first,
      ('山野来信', sea ? '海面真平静。' : '这个现场太棒了。'),
      _dialogue[2],
      ('北纬三十度', sea ? '听见海浪声了' : '刚好赶上喜欢的歌'),
      (_stories[id].$3, sea ? '我们在灯塔旁边。' : '欢迎来到周五屋顶音乐会。'),
      ('十七', sea ? '风有点大，注意安全。' : '谢谢分享！'),
      _dialogue[6],
      _dialogue[7],
      _dialogue[8],
      ('南岛', sea ? '等一场金色的日落。' : '下一首是什么？'),
    ];
  }

  Widget stationGuide() {
    final tokens = tokens64;
    final int day = values['guideDay'] ?? 1;
    final Set<String> reminders = values['guideReminders'] ??= <String>{};
    const shows = [
      '云海之上',
      '山谷里的清晨',
      '风起雪山，等日照金山',
      '穿过林间小径',
      '此刻的海岸',
      '黄昏里的城市',
      '夜宿帐篷',
    ];
    return Material(
      color: tokens.surface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 6),
            child: Row(
              children: [
                Expanded(child: txt('节目单', bold: true, size: 16, color: tokens.ink)),
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tokens.surfaceSecondary,
                    shape: SurfaceScale64.squircle(
                      8,
                      side: BorderSide(
                        color: tokens.cardHairline,
                        width: tokens.borderWidth,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: txt('自然频道 · 示例', color: tokens.inkMuted, size: 11.5),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: looseSegments(
              ['昨天', '今天', '明天'],
              day,
              (i) => update(() => values['guideDay'] = i),
            ),
          ),
          Divider(height: 1, thickness: tokens.borderWidth, color: tokens.hairline),
          Expanded(
            child: ListView.builder(
              key: ValueKey(day),
              primary: false,
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 12),
              itemCount: shows.length,
              itemBuilder: (ctx, i) {
                final live = day == 1 && i == 2;
                final future = day > 1 || day == 1 && i > 2;
                final key = '$day/$i';
                final selected = reminders.contains(key);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: ListTile(
                    selected: live,
                    selectedColor: tokens.accent,
                    selectedTileColor: tokens.accentSoft,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    minLeadingWidth: 40,
                    horizontalTitleGap: 10,
                    shape: SurfaceScale64.squircle(
                      SurfaceScale64.control,
                      side: live
                          ? BorderSide(
                              color: tokens.accent.withValues(alpha: 0.34),
                              width: tokens.borderWidth,
                            )
                          : BorderSide.none,
                    ),
                    leading: Text(
                      '${(i + 7).toString().padLeft(2, "0")}:00',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: live ? FontWeight.w700 : FontWeight.w500,
                        color: live ? tokens.accent : tokens.inkMuted,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                    title: txt(
                      shows[i],
                      lines: 2,
                      size: 14,
                      bold: live,
                      color: live ? tokens.accent : tokens.ink,
                    ),
                    subtitle: live
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                margin: const EdgeInsets.only(right: 5),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: tokens.liveDot,
                                ),
                              ),
                              txt(
                                waitingRoom ? '当前时段' : '正在播出',
                                size: 12,
                                color: tokens.accent,
                              ),
                            ],
                          )
                        : null,
                    trailing: future
                        ? IconButton(
                            tooltip: selected ? '取消提醒' : '提醒我',
                            onPressed: () => update(() {
                              selected
                                  ? reminders.remove(key)
                                  : reminders.add(key);
                            }),
                            icon: Icon(
                              selected
                                  ? Icons.notifications_active_rounded
                                  : Icons.notifications_none_rounded,
                              size: 19,
                              color: selected
                                  ? tokens.accent
                                  : tokens.inkMuted,
                            ),
                          )
                        : null,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  bool get providerRoom => b.id.startsWith('site.');
  bool get pendingLive =>
      b.id == 'route.LivePlay' && const {'loading', 'error'}.contains(b.stage);
  bool get waitingRoom =>
      (providerRoom || b.id == 'tv.route.LivePlay') &&
      const {'loading', 'error'}.contains(b.stage);
  bool get exampleRoom => b.id == 'route.LivePlay' || providerRoom;
  Widget hostBadge(double radius) {
    final tokens = tokens64;
    return SizedBox.square(
      dimension: radius * 2,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: tokens.cardHairline,
                width: 0.8,
              ),
            ),
            child: face(currentRoom ?? 7, radius: radius),
          ),
          if (providerRoom)
            Positioned(
              bottom: -2,
              right: -2,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: tokens.surface,
                  shape: SurfaceScale64.squircle(
                    6,
                    side: BorderSide(color: tokens.cardHairline, width: 0.7),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(1.5),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4.5),
                    child: Image(
                      image: img(b.id.substring(5) + '.webp'),
                      width: radius * .84,
                      height: radius * .84,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget pendingVideo() {
    return Stack(
      fit: StackFit.expand,
      children: [
        film(),
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 82,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x9E080B12), Color(0x36080B12), Colors.transparent],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: b.tv ? 18 : 6,
          left: b.tv ? 22 : 6,
          right: 12,
          child: Row(
            children: [
              IconButton(
                tooltip: '返回',
                autofocus: b.tv && b.stage == 'loading',
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xA30B0F18),
                  side: b.tv && b.stage == 'loading'
                      ? const BorderSide(width: 2, color: Colors.white)
                      : BorderSide(
                          width: 0.7,
                          color: Colors.white.withValues(alpha: 0.2),
                        ),
                  shape: SurfaceScale64.squircle(12),
                ),
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                onPressed: () => fire('back'),
              ),
              if (providerRoom) ...[
                const SizedBox(width: 6),
                siteMark(b.id.substring(5)),
                const SizedBox(width: 8),
                Expanded(
                  child: txt(
                    b.title,
                    bold: true,
                    color: Colors.white,
                    size: b.tv ? 19 : 15,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  List<String> get visibleLocal =>
      values['blockRepeats'] == false ? local : local.toSet().toList();

  Widget comments(BuildContext ctx) {
    final tokens = PureLiveTokens64.of(ctx);
    final messages = visibleLocal;
    if (localChatOnly) {
      if (local.isEmpty) {
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tokens.accentSoft,
                    shape: SurfaceScale64.squircle(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Icon(
                      AstraIcons.localTools,
                      color: tokens.accent,
                      size: 22,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                txt('当前平台仅支持本地弹幕', bold: true, lines: 2, color: tokens.ink),
                const SizedBox(height: 4),
                txt(
                  '仅自己可见，不会发送到直播间',
                  size: 13,
                  color: tokens.inkMuted,
                  lines: 2,
                ),
              ],
            ),
          ),
        );
      }
      return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        reverse: true,
        itemCount: messages.length,
        itemBuilder: (_, i) {
          final text = messages[messages.length - 1 - i];
          if (_blocked(text)) return const SizedBox.shrink();
          return GestureDetector(
            onDoubleTap: () => Clipboard.setData(ClipboardData(text: text)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(text, style: TextStyle(color: tokens.ink, height: 1.5)),
            ),
          );
        },
      );
    }
    if (waitingRoom || pendingLive)
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: tokens.surfaceSecondary,
                  shape: SurfaceScale64.squircle(
                    12,
                    side: BorderSide(
                      color: tokens.cardHairline,
                      width: tokens.borderWidth,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Icon(
                    waitingRoom
                        ? (b.stage == 'error'
                              ? Icons.cloud_off_rounded
                              : Icons.hourglass_top_rounded)
                        : AstraIcons.dan,
                    color: tokens.inkMuted,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                pendingLive
                    ? (b.stage == 'error' ? '重新连接后显示' : '连接成功后显示') +
                          (featured ? '醒目留言' : '弹幕')
                    : (b.stage == 'error' ? '重新连接后继续接收' : '正在等待连接 · ') +
                          (featured ? '醒目留言' : '弹幕'),
                textAlign: TextAlign.center,
                style: TextStyle(color: tokens.inkMuted, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    if (values['showChat'] == false)
      return Center(
        child: TextButton(
          onPressed: () => update(() => values['showChat'] = true),
          child: const Text('显示消息列表'),
        ),
      );
    final p = Room64Scope.of(ctx)?.plan ?? RoomPlan.standard();
    if (featured && unit == 'superEmpty')
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: tokens.accentSoft,
                  shape: SurfaceScale64.squircle(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Icon(
                    Icons.forum_outlined,
                    color: tokens.accent,
                    size: 28,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              txt('本场还没有醒目留言', bold: true, color: tokens.ink),
              helpU('收到的新留言会显示在这里。'),
            ],
          ),
        ),
      );
    final filter = values['chatFilter'] ?? 0;
    final names = readSetting64('showName', true) == true;
    final dialogue = _roomDialogue;
    if (filter == 1 || (exampleRoom || b.watchSample) && featured) {
      final (author, body) = dialogue[1];
      final message = body + '下一站准备去哪里？';
      if (filter == 2 && !(values['gifts'] ?? p.flag('gifts'))) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: txt('当前已隐藏礼物消息', color: tokens.inkMuted, size: 13),
        ),
      );
    }
    return ListView(
        primary: false,
        padding: const EdgeInsets.all(14),
        children: [
          if (!_blocked(message))
            GestureDetector(
              onDoubleTap: () => Clipboard.setData(ClipboardData(text: message)),
              child: LiveHighlightCard(
                avatar: names ? face(3, radius: 18) : const SizedBox.shrink(),
                name: names ? author : '',
                amount: '¥30',
                time: '09:41',
                message: message,
              ),
            ),
        ],
      );
    }
    if (filter == 2 && !(values['gifts'] ?? p.flag('gifts'))) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: txt('当前已隐藏礼物消息', color: tokens.inkMuted, size: 13),
        ),
      );
    }
    return ListView(
      primary: false,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      children: [
        for (final (i, m) in [
          if (unit == 'guest') ('访客', '今天的雪山好美。'),
          if (unit == 'chatMixed')
            ('雪山 12 · 山野路上的每一次日落都值得期待', '这段山路走过两次。风景很美，也请注意脚下的积雪，等你下一次出发。'),
          if (unit == 'giftCombo') ('新月', '送出 星光 ×999'),
          if (unit == 'emote') ('海风', '[喜欢]  这就是我想去的地方  [鼓掌]'),
          for (final row in dialogue)
            if (!p.flag('giftMerge') && row.$2 == '送出 星光 × 5')
              for (var n = 0; n < 5; n++) (row.$1, '送出 星光 × 1')
            else
              row,
          if (filter == 3 || values['cc'] == true && prefs64['chat'] != false)
            ('山野来信', '译文 · 我们来得正好。'),
          for (final text in messages) ('本地', text),
        ].indexed)
          if ((!featured || i == 4) &&
              (filter != 2 || m.$2.startsWith('送出 ')) &&
              (filter != 3 || m.$2.startsWith('译文 · ')) &&
              ((values['gifts'] ?? p.flag('gifts')) || !m.$2.startsWith('送出 ')) &&
              !_blocked(m.$2))
            GestureDetector(
              onDoubleTap: () => Clipboard.setData(ClipboardData(text: m.$2)),
              onLongPress: () {
                values['pickedMessage'] = m;
                launchTool(ctx, 'message');
              },
              onSecondaryTap: () {
                values['pickedMessage'] = m;
                launchTool(ctx, 'inspect');
              },
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: pref('chatRows') == 0
                      ? [8.0, 5.0, 2.0][p.getValue('density')]
                      : pref('chatRows') == 1
                      ? 9
                      : 2,
                ),
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (values['stamp'] ?? p.flag('stamp'))
                        TextSpan(
                          text: '09:41  ',
                          style: TextStyle(
                            color: tokens.inkSubtle,
                            fontSize: 12,
                            fontFeatures: const [ui.FontFeature.tabularFigures()],
                          ),
                        ),
                      if (names) ...room64Metadata(
                        p,
                        badges: [
                          if (providerRoom &&
                              p.flag('badge') &&
                              (i == 4 || i == 2 || i == 6))
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 5),
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    color: i == 4
                                        ? tokens.accentSoft
                                        : i == 2
                                        ? tokens.surfaceSecondary
                                        : tokens.warning.withValues(
                                            alpha: tokens.isDark ? 0.18 : 0.12,
                                          ),
                                    shape: SurfaceScale64.squircle(
                                      6,
                                      side: BorderSide(
                                        color: i == 4
                                            ? tokens.accent.withValues(alpha: 0.28)
                                            : i == 2
                                            ? tokens.cardHairline
                                            : tokens.warning.withValues(alpha: 0.34),
                                        width: 0.6,
                                      ),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5.5,
                                      vertical: 1.5,
                                    ),
                                    child: Text(
                                      i == 4
                                          ? '主播'
                                          : i == 2
                                          ? '雪山 12'
                                          : '礼物',
                                      style: TextStyle(
                                        fontSize: 11,
                                        height: 1.25,
                                        fontWeight: FontWeight.w700,
                                        color: i == 4
                                            ? tokens.onAccentSoft
                                            : i == 2
                                            ? tokens.inkMuted
                                            : tokens.warning,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (!providerRoom &&
                              p.flag('badge') &&
                              (i == 4 || i == 2))
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    color: i == 4
                                        ? tokens.accentSoft
                                        : tokens.surfaceSecondary,
                                    shape: SurfaceScale64.squircle(
                                      6,
                                      side: BorderSide(
                                        color: i == 4
                                            ? tokens.accent.withValues(alpha: 0.28)
                                            : tokens.cardHairline,
                                        width: 0.6,
                                      ),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5.5,
                                      vertical: 1.5,
                                    ),
                                    child: Text(
                                      i == 4
                                          ? '主播'
                                          : switch (currentRoom) {
                                              2 => '海风 12',
                                              4 => '音符 12',
                                              null || 0 => '雪山 12',
                                              _ => '粉丝 12',
                                            },
                                      style: TextStyle(
                                        color: i == 4
                                            ? tokens.onAccentSoft
                                            : tokens.inkMuted,
                                        fontSize: 11,
                                        height: 1.25,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                        author: [
                          TextSpan(
                            text: m.$1 + '  ',
                            style: TextStyle(
                              color: room64NameColor(colors, p, m.$1),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      if (names && p.flag('breakLine')) const TextSpan(text: '\n'),
                      if (unit == 'emote' && i == 0) ...[
                        WidgetSpan(
                          child: Icon(
                            Icons.favorite_rounded,
                            color: tokens.danger,
                            size: 18,
                          ),
                        ),
                        const TextSpan(text: '  这就是我想去的地方  '),
                        WidgetSpan(
                          child: Icon(
                            Icons.waving_hand_rounded,
                            color: tokens.accent,
                            size: 18,
                          ),
                        ),
                      ] else
                        TextSpan(
                          text: m.$2,
                          style: TextStyle(color: tokens.ink),
                        ),
                    ],
                  ),
                  style: TextStyle(
                    height: 1.52,
                    fontSize: 14.5,
                    color: tokens.ink,
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Widget composerBit({String? draft, bool compact = false}) {
    addBit(
      'chat:send',
      '发送本地弹幕',
      AstraIcons.sendActive,
      () => localComposer.currentState?.send(),
    );
    return LocalMessageBar.checked(
      key: localComposer,
      compactLabel: compact,
      initialDraft: draft ?? '',
      sendSlot: itemEnabled ? (button) => inlineBit('chat:send', button) : null,
      onSend: (text) {
        if (b.watchSample && draft != null) {
          update(() => local.add(text));
        } else if (draft == null) {
          update(() => local.add(text));
        } else {
          fire('local');
        }
        return null;
      },
    );
  }

  // A transport failure belongs to the session, not the scrollable message log.
  Widget? get chatConnection {
    if (b.stage != 'lost' || values['connected'] == true) return null;
    final tokens = tokens64;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surfaceSecondary,
        border: Border(
          bottom: BorderSide(color: tokens.hairline, width: tokens.borderWidth),
        ),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: 16,
          end: 8,
          top: 2,
          bottom: 2,
        ),
        child: Row(
          children: [
            Icon(
              Icons.cloud_off_rounded,
              color: tokens.warning,
              size: 17,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: txt(
                '弹幕连接中断',
                color: tokens.inkMuted,
                size: 13,
                lines: 2,
              ),
            ),
            TextButton(
              onPressed: () {
                update(() => values['connected'] = true);
                fire('reconnect');
              },
              child: const AstraText('重新连接'),
            ),
          ],
        ),
      ),
    );
  }

  Widget conversation(BuildContext context) {
    if (channelGuide) return stationGuide();
    final liveRoomOn = values['cc'] == true || prefs64['liveRoomEnabled'] == true;
    // Keep the switch reachable even when the user hides translations.
    final liveControls = !localChatOnly && (liveRoomOn || b.id == 'translation.live');
    if (nativeRoom || playerPage || liveControls)
      return LiveDiscussionPanel(
        trailingSlot: liveControls ? ccLiveHeaderControls(context) : null,
        retry: chatConnection,
        scTicker: liveScTicker(context),
        filterStrip: liveFilterStrip(context),
        messagesLabel: localChatOnly ? '本地弹幕' : '弹幕列表',
        featured: !localChatOnly && featured,
        count: b.stage == 'super' && !localChatOnly ? 1 : 0,
        onMessages: () => update(() {
          featured = false;
          if (values['chatFilter'] == 1) values['chatFilter'] = 0;
        }),
        onHighlights: localChatOnly
            ? null
            : () => update(() {
                featured = true;
                if (values['chatFilter'] == 1) values['chatFilter'] = 0;
              }),
        settings: DiscussionAction(
          '消息设置',
          const Icon(AstraIcons.prefs, size: 21),
          () => chatOptions(context),
        ),
        messages: Builder(builder: liveControls ? ccLiveBilingualComments : comments),
        composer: liveControls ? composerBit() : LocalMessageBar(
          onSend: (text) => update(() => local.add(text)),
        ),
      );

    final plan =
        Room64Scope.of(context)?.plan ??
        (widget.roomKey ?? _roomKey).currentState?.plan ??
        widget.roomPlan;
    final showHighlights =
        !localChatOnly && (plan == null || plan.flag('highlights') || featured);
    final reversed = plan?.flag('reverse') == true;
    final centered = plan?.flag('centerTabs') == true;
    Widget tabButton(bool superChat) {
      final title = superChat
          ? (unit == 'superUnread' && values['readSc'] != true
                ? '醒目留言  3'
                : '醒目留言')
          : localChatOnly
          ? '本地弹幕'
          : '弹幕列表';
      final on = featured == superChat;
      void pick() => update(() {
        featured = superChat;
        if (superChat) values['readSc'] = true;
      });
      final tokens = PureLiveTokens64.of(context);
      return individual(
        superChat ? 'chat:sc' : 'chat:messages',
        title,
        superChat ? Icons.star_outline_rounded : AstraIcons.discussion,
        pick,
        InkWell(
          onTap: pick,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: 2.5,
                  color: on ? tokens.accent : Colors.transparent,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                txt(
                  title,
                  size: 14.5,
                  bold: on,
                  color: on ? tokens.accent : tokens.inkMuted,
                ),
                if (superChat && b.stage == 'super') ...[
                  const SizedBox(width: 5),
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: tokens.accent,
                      shape: SurfaceScale64.squircle(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
                        vertical: 1,
                      ),
                      child: Text(
                        '1',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: tokens.onAccent,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        active: on,
        words: true,
      );
    }

    final list = tabButton(false);
    final sc = showHighlights ? tabButton(true) : null;
    final controls = b.id == 'translation.chat'
        ? ccButton('切换译文', Icons.translate, () {
            final key = featured ? 'sc' : 'chat';
            setSub(key, !(prefs64[key] ?? true));
          })
        : bitIcon(
            'discussionSettings',
            '消息设置',
            IconButton(
              tooltip: '消息设置',
              icon: const Icon(AstraIcons.prefs, size: 21),
              onPressed: () => chatOptions(context),
            ),
          );
    return LiveDiscussionPanel(
      retry: chatConnection,
      scTicker: liveScTicker(context),
      filterStrip: liveFilterStrip(context),
      headerSlot: itemEnabled || localChatOnly
          ? Material(
              color: colors.surface,
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: centered
                          ? Alignment.center
                          : Alignment.centerLeft,
                      child: SingleChildScrollView(
                        primary: false,
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!reversed) list,
                            if (sc != null) sc,
                            if (reversed) list,
                          ],
                        ),
                      ),
                    ),
                  ),
                  controls,
                ],
              ),
            )
          : null,
      messagesLabel: '弹幕列表',
      featured: featured,
      count: b.stage == 'super' ? 1 : 0,
      onMessages: () => update(() {
        featured = false;
        if (values['chatFilter'] == 1) values['chatFilter'] = 0;
      }),
      onHighlights: localChatOnly
          ? null
          : () => update(() {
              featured = true;
              if (values['chatFilter'] == 1) values['chatFilter'] = 0;
            }),
      settings: DiscussionAction(
        '消息设置',
        const Icon(AstraIcons.prefs, size: 21),
        () => chatOptions(context),
      ),
      messages: b.id == 'translation.chat'
          ? ccChatLines()
          : Builder(builder: comments),
      composer: composerBit(
        compact: providerRoom && b.width > b.height && !b.tv && chatSize < 320,
      ),
    );
  }

  Future<void> chatOptions(BuildContext context) => launchTool(context, 'chat');

  void action(BuildContext context, String id) {
    if (b.id == 'translation.live') {
      if (id == 'cap' || id == 'translation') {
        fire(id == 'cap' ? 'translation.controls' : 'translation.history');
        return;
      }
      if (id == 'full') {
        fire('translation.player');
        return;
      }
    }
    if (b.id == 'route.ArchivePlayer') {
      if (id == 'full') {
        update(() => values['expanded'] = !recordingFull);
        return;
      }
      if (id == 'cap') {
        launchTool(context, 'captions');
        return;
      }
      if (id == 'listen') {
        update(() => values['audioOnly'] = !(values['audioOnly'] ?? false));
        return;
      }
      if (id == 'reload') {
        update(() => values['replayReady'] = true);
        return;
      }
    }
    if (b.id == 'route.LivePlay' && id == 'pip') {
      _preferences.watch['activeRoom'] = currentRoom;
      fire('stage:pip');
      return;
    }
    final linked = const {
      'quality': 'quality',
      'line': 'line',
      'cast': 'cast',
      'cap': 'translate',
      'record': 'roomRecord',
      'recent': 'insights',
      'filter': 'blocks',
      'stats': 'insights',
      'style': 'local',
      'phrases': 'composer',
      'translation': 'transcript',
      'flip': 'rooms',
      'vpn': 'vpn',
    }[id];
    if (linked != null) {
      if (linked == 'insights') values['toolSection'] = id == 'recent' ? 1 : 0;
      launchTool(context, linked);
      return;
    }
    if (id == 'tune') {
      chatOptions(context);
      return;
    }
    if (id == 'full') {
      if (b.id == 'route.LivePlay') _preferences.watch['activeRoom'] = currentRoom;
      fire(
        b.stage == 'full' || b.stage == 'vertical'
            ? 'stage:main'
            : 'stage:full',
      );
      return;
    }
    update(() {
      if (id == 'play') paused = !paused;
      if (id == 'listen' && exampleRoom) {
        values['audioOnly'] = values['audioOnly'] != true;
      }
      if (id == 'reload' || id == 'snap') {
        if (id == 'reload') paused = false;
        values['roomToast'] = id == 'reload' ? '已刷新直播流 · 1080P60' : '已保存高清截图（演示）';
      }
      if (id == 'follow') {
        final room = currentRoom;
        if (room == null) {
          followed = !followed;
        } else {
          _preferences.watch['following'] = _subscribed.contains(room)
              ? (_subscribed.toSet()..remove(room))
              : {..._subscribed, room};
        }
      }
      if (id == 'dan') dan = !dan;
    });
    fire(id);
  }

  // The original untreated Studio postcard is cropped. Retain its framing
  // until a display choice is made. Existing transient mode indices predate
  // videoFitIndex and have a different order.
  int get sampleFitIndex {
    if (values.containsKey('videoFitIndex')) {
      return StudioVideoModes64.fitIndex(values['videoFitIndex']);
    }
    return switch (values['mode']) {
      0 => 1,
      1 => 2,
      2 => 4,
      3 => 0,
      _ => b.id == 'ui.room.fit' ? 0 : 1,
    };
  }

  bool get portraitFitScene =>
      b.id == 'ui.room.portrait-fit' ||
      b.portraitPlayer ||
      b.stage == 'vertical';
  String get samplePortraitMode =>
      values['portraitFullscreenDisplayMode'] ??
      (b.id == 'ui.room.portrait-fit' || b.portraitPlayer
          ? 'ambient'
          : 'cover');

  Widget sampleFilm() {
    if (widget.media != null) return widget.media!;
    if (!b.portraitPlayer &&
        b.id != 'ui.room.fit' &&
        b.id != 'ui.room.portrait-fit' &&
        !values.containsKey('videoFitIndex') &&
        !values.containsKey('mode') &&
        !values.containsKey('portraitFullscreenDisplayMode')) {
      return photo(currentRoom ?? 0);
    }
    return _fitSample64(
      img(_stories[currentRoom ?? 0].$1 + '.jpg'),
      index: sampleFitIndex,
      portrait: portraitFitScene ? samplePortraitMode : null,
      mirrored: values['水平镜像-'] == true,
    );
  }

  Widget film({bool controls = false, bool subtitle = false}) {
    final loading = b.stage == 'loading', failure = b.stage == 'error';
    final liveCaptionsOn = subtitle || b.id == 'translation.live' ||
        values['cc'] == true || prefs64['liveRoomEnabled'] == true;
    final lock =
        b.stage == 'lock' ||
        b.scene == '0.locked' ||
        values['screenLocked'] == true;
    final simple = b.stage == 'clean' || b.scene == '0.off';
    // Hiding chrome keeps the landscape readout. Clean portrait video has
    // no duplicate system clock. Overlay comments respect their own switch.
    final hiddenWide =
        b.id == 'route.LivePlay' &&
        b.width > b.height &&
        (b.stage == 'clean' || b.stage == 'full' && !show);
    if (controls && !simple && !lock) {
      addBit(
        'button:pause',
        paused ? '继续播放' : '暂停',
        paused ? AstraIcons.play : Icons.pause_rounded,
        () => update(() => paused = !paused),
      );
      if (b.width > 352)
        addBit(
          'button:refresh',
          '刷新',
          AstraIcons.refresh,
          () => fire('refresh'),
        );
      addBit(
        'button:dan',
        '弹幕开关',
        AstraIcons.dan,
        () => update(() => dan = !dan),
        active: dan,
      );
      if (b.width > 330)
        addBit(
          'button:chat',
          '弹幕设置',
          AstraIcons.tune,
          () => chatOptions(viewport.currentContext!),
        );
      if (b.width > 460)
        addBit(
          'button:translation',
          '实时字幕',
          AstraIcons.captions,
          () => fire('translation.live'),
        );
      addBit('button:full', '全屏', AstraIcons.full, () => fire('stage:main'));
      addBit(
        'button:audio',
        '听播',
        AstraIcons.listen,
        () => action(viewport.currentContext!, 'listen'),
      );
      addBit(
        'button:quality',
        '画质',
        AstraIcons.quality,
        () => launchTool(viewport.currentContext!, 'quality'),
      );
    }
    final site = b.id.startsWith('site.');
    return Stack(
      fit: StackFit.expand,
      children: [
        if (values['audioOnly'] != true || !exampleRoom || loading || failure)
          sampleFilm(),
        if (exampleRoom && paused && show && !lock && !loading && !failure)
          Center(
            child: Material(
              color: const Color(0xB80E121B),
              shape: CircleBorder(
                side: BorderSide(
                  color: Colors.white.withValues(alpha: 0.24),
                  width: 0.75,
                ),
              ),
              child: IconButton(
                tooltip: '继续播放',
                iconSize: 26,
                padding: const EdgeInsets.all(13),
                onPressed: () => action(context, 'play'),
                icon: const Icon(AstraIcons.play, color: Colors.white),
              ),
            ),
          ),
        if (exampleRoom && !loading && !failure && show && !simple && !lock)
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x78060910),
                    Color(0x20060910),
                    Colors.transparent,
                    Colors.transparent,
                    Color(0x2E060910),
                    Color(0x96060910),
                  ],
                  stops: [0.0, 0.14, 0.28, 0.66, 0.84, 1.0],
                ),
              ),
            ),
          ),
        if (loading || failure)
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  failure ? AstraIcons.loadError : Icons.graphic_eq_rounded,
                  color: Colors.white,
                  size: 30,
                ),
                txt(
                  failure ? '暂时无法播放' : '正在连接直播源',
                  color: Colors.white,
                  size: b.tv ? 22 : 15,
                  bold: true,
                ),
                if (failure && pendingLive) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(84, 44),
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black87,
                        ),
                        onPressed: () => fire('stage:main'),
                        icon: const Icon(AstraIcons.refresh, size: 17),
                        label: const Text('重试'),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(120, 44),
                          backgroundColor: Colors.black38,
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                        ),
                        onPressed: () => fire('route.Favorite'),
                        icon: const Icon(AstraIcons.switchRoom, size: 17),
                        label: const Text('切换直播间'),
                      ),
                    ],
                  ),
                ] else if (failure)
                  TextButton(
                    autofocus: waitingRoom && b.tv,
                    style: TextButton.styleFrom(
                      side: waitingRoom && b.tv
                          ? const BorderSide(width: 2, color: Colors.white)
                          : null,
                      backgroundColor: Colors.white.withValues(alpha: .17),
                      minimumSize: const Size(112, 44),
                    ),
                    onPressed: () => fire(
                      exampleRoom || b.id == 'tv.route.LivePlay'
                          ? 'stage:main'
                          : 'retry',
                    ),
                    child: const Text(
                      '重新连接',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        if (!failure &&
            !loading &&
            (!simple || hiddenWide) &&
            !subtitle &&
            (!lock || b.id == 'route.LivePlay') &&
            !channelGuide &&
            b.id != 'translation.live' &&
            dan)
          _danOverlay(),
        if (hiddenWide ||
            lock && b.id == 'route.LivePlay' && b.width > b.height)
          Positioned(
            left: 16,
            top: 12,
            child: playbackReadout(const ['82%', '09:41']),
          ),
        if (!loading && !failure) ...ccLiveMediaOverlays(),
        if (lock)
          Align(
            alignment: Alignment(widget.hand ? -.9 : .9, 0),
            child: Material(
              color: const Color(0xB80E121B),
              shape: CircleBorder(
                side: BorderSide(
                  color: Colors.white.withValues(alpha: 0.24),
                  width: 0.75,
                ),
              ),
              child: IconButton(
                padding: const EdgeInsets.all(14),
                tooltip: '解锁',
                autofocus: b.id == 'tv.route.LivePlay',
                onPressed: () {
                  if (values['screenLocked'] == true) {
                    update(() => values['screenLocked'] = false);
                  } else {
                    fire(
                      b.id == 'tv.route.LivePlay' ? 'stage:main' : 'stage:full',
                    );
                  }
                },
                icon: const Icon(
                  AstraIcons.lockActive,
                  color: Colors.white,
                  size: 25,
                ),
              ),
            ),
          ),
        if (liveCaptionsOn && !lock && !simple && !loading && !failure &&
            !(exampleRoom && values['audioOnly'] == true))
          captionLayer(edit: values['adjust'] == true, vertical: b.stage == 'vertical'),
        if (controls && !simple && !lock) ...[
          Align(
            alignment: Alignment.topCenter,
            child: Container(
              height: b.tv ? 80 : 58,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xA6060910),
                    Color(0x38060910),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => fire('stage:main'),
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                  ),
                  Expanded(
                    child: txt(
                      site
                          ? b.title + ' · ' + _stories[0].$2
                          : _stories[currentRoom ?? 0].$2,
                      color: Colors.white,
                      size: b.tv ? 21 : 15,
                      bold: true,
                    ),
                  ),
                  if (b.width >= 380)
                    const Text(
                      '19:24',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        fontFeatures: [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  const SizedBox(width: 8),
                  inlineBit(
                    'button:audio',
                    IconButton(
                      tooltip: '听播',
                      onPressed: () =>
                          action(viewport.currentContext!, 'listen'),
                      icon: const Icon(
                        AstraIcons.listen,
                        color: Colors.white,
                        size: 21,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Color(0x5C060910),
                    Color(0xBA060910),
                  ],
                ),
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: b.tv ? 80 : 58,
                  child: LayoutBuilder(
                    builder: (ctx, l) => Row(
                      children: [
                        bitIcon(
                          'pause',
                          paused ? '继续播放' : '暂停',
                          IconButton(
                            onPressed: () => update(() => paused = !paused),
                            icon: Icon(
                              paused ? AstraIcons.play : Icons.pause_rounded,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (l.maxWidth > 352)
                          bitIcon(
                            'refresh',
                            '刷新',
                            IconButton(
                              onPressed: () => fire('refresh'),
                              icon: const Icon(
                                AstraIcons.refresh,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        bitIcon(
                          'dan',
                          '弹幕开关',
                          IconButton(
                            onPressed: () => update(() => dan = !dan),
                            icon: Icon(
                              dan ? AstraIcons.danActive : AstraIcons.dan,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (l.maxWidth > 330)
                          bitIcon(
                            'chat',
                            '弹幕设置',
                            IconButton(
                              onPressed: () => chatOptions(ctx),
                              icon: const Icon(
                                AstraIcons.tune,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        if (l.maxWidth > 460)
                          bitIcon(
                            'translation',
                            '实时字幕',
                            IconButton(
                              onPressed: () => fire('translation.live'),
                              icon: const Icon(
                                AstraIcons.captions,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        const Spacer(),
                        Flexible(
                          flex: 3,
                          child: inlineBit(
                            'button:quality',
                            Material(
                              color: const Color(0x9E0E121B),
                              shape: SurfaceScale64.squircle(
                                10,
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.22),
                                  width: 0.65,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => launchTool(ctx, 'quality'),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  child: Text(
                                    values.containsKey('quality')
                                        ? _quality64[values['quality']]
                                        : '原画 60 帧',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: b.tv ? 17 : 12.5,
                                      fontFeatures: const [
                                        ui.FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        bitIcon(
                          'full',
                          '全屏',
                          IconButton(
                            onPressed: () => fire('stage:main'),
                            icon: const Icon(
                              AstraIcons.full,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  RoomPlan _layoutExample() {
    if (widget.roomPlan != null) return widget.roomPlan!;
    final p = RoomPlan.standard().preset(widget.hand ? 3 : 0);
    if (!widget.hand && (b.id == 'route.LivePlay' || b.id == 'translation.live')) {
      p.rows[2] = ['vpn', 'cap', 'listen', 'pip'];
    }
    if (channelGuide) {
      p.rows[1] = [];
      p.rows[2] = ['listen', 'cast', 'pip'];
      p.rows[3] = ['play', 'reload', 'line', 'quality', 'full'];
      p.rows[4] = [];
      p.rows[6] = [];
    }
    if (b.id == 'route.ArchivePlayer') {
      p.rows[1] = [];
      p.rows[2] = ['listen', 'cap'];
      p.rows[3] = ['play', 'dan', 'tune', 'quality', 'full'];
      p.rows[4] = [];
      p.rows[6] = [];
    }
    if (b.id == 'ui.room.top') p.rows[2] = ['flip', 'listen', 'cast', 'pip'];
    if (b.id == 'ui.room.bottom') {
      p.rows[2] = [];
      p.options['quality'] = 2;
    }
    if (b.id == 'ui.chat.conversation') {
      p.options.addAll({'stamp': 1, 'tint': 1});
      p.rows[4] = ['recent'];
    }
    if (b.id == 'detail.portraitInfo') p.options['audience'] = 1;
    if (b.id == 'detail.qualityTight') {
      p.rows[2] = ['listen', 'cast', 'pip'];
      p.options['quality'] = 2;
    }
    return p;
  }

  Widget live(BuildContext ctx) {
    final station = b.id.startsWith('site.');
    final translate = values['cc'] == true || prefs64['liveRoomEnabled'] == true ||
        b.id == 'translation.live';
    final room = currentRoom;
    final identity = _stories[room ?? 0];
    final hostLabel =
        identity.$3 + ' · ' + identity.$4.replaceAll('万', ' 万') + '人气';
    final audience = room == null
        ? const Text(
            '热度 18.6 万   已播 1:32:18',
            style: TextStyle(fontFeatures: [ui.FontFeature.tabularFigures()]),
          )
        : Text(
            _watchSite(room) + ' · 热度 ' + identity.$4,
            style: const TextStyle(
              fontFeatures: [ui.FontFeature.tabularFigures()],
            ),
          );
    final full =
        b.tv ||
        b.width > b.height && !b.wide ||
        ['full', 'lock', 'clean', 'vertical'].contains(b.stage) ||
        b.id == 'tv.route.LivePlay';
    Widget overlay({bool split = false}) {
      offerRoom(ctx);
      return PortraitRoom64(
        key: widget.roomKey ?? _roomKey,
        videoOnly: true,
        audio: values['audioOnly'] == true,
        fullscreen: !split && ['full', 'vertical'].contains(b.stage),
        providerVideo: station,
        title:
            (channelGuide
                ? '自然频道 · '
                : station
                ? b.title + ' · '
                : '') +
            identity.$2,
        host: split && !pendingLive
            ? (room == null ? hostLabel + ' · 已播 1 小时 32 分钟' : hostLabel)
            : identity.$3,
        avatar: split ? face(room ?? 7, radius: 18) : null,
        audience: split && !pendingLive ? audience : null,
        splitDiscussion: split,
        playbackReadout:
            b.id == 'route.LivePlay' && b.stage == 'full' && b.width > b.height
            ? playbackReadout(const ['82%', '09:41'])
            : null,
        onScreenLock:
            exampleRoom && !b.tv && ['full', 'vertical'].contains(b.stage)
            ? () => update(() => values['screenLocked'] = true)
            : null,
        ready: !split || !['loading', 'error'].contains(b.stage),
        historyAction: split && b.width >= 900
            ? TextButton.icon(
                onPressed: () => fire('route.ReplayArchives'),
                icon: const Icon(AstraIcons.episodes, size: 18),
                label: const Text('查看回放'),
              )
            : null,
        discussion: split ? Builder(builder: conversation) : const SizedBox(),
        onBack: () =>
            fire(b.stage == 'main' || pendingLive ? 'back' : 'stage:main'),
        onMore: () =>
            channelGuide ? fire('route.Iptv') : launchTool(ctx, 'more'),
        menuInVideo: true,
        panelLeft: !rightHandPanel,
        tv: b.tv,
        panelWidth: split || splitRoom ? chatSize : null,
        quality: b.id == 'detail.qualityTight'
            ? '原画 1080P60 HDR · 高帧率'
            : _quality64[values['quality'] ?? 0],
        line: _routes64[values['line'] ?? 0],
        initial: _layoutExample(),
        onSave: (plan) {
          widget.onRoomSave?.call(plan);
          update(() {});
        },
        visible: show,
        paused: paused,
        dan: dan,
        following: _roomFollowing,
        vpnLabel: liveVpnLabel,
        vpnActive: liveVpnActive,
        translate: translate,
        video: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => update(() => show = !show),
          child: film(),
        ),
        actions: {
          for (final id in RoomPlan.allowed.keys) id: () => action(ctx, id),
        },
      );
    }

    if (station && b.tv && waitingRoom) return pendingVideo();
    if (exampleRoom && !(station && b.tv)) {
      if (b.stage == 'clean') {
        return GestureDetector(
          key: const ValueKey('room64-reveal'),
          behavior: HitTestBehavior.opaque,
          onTap: () => fire('stage:full'),
          child: film(),
        );
      }
      if (b.stage == 'lock' || values['screenLocked'] == true) return film();
      if ((b.wide || b.width >= 680 && b.width > b.height) &&
          !['full', 'vertical'].contains(b.stage)) {
        if (b.id == 'route.LivePlay') return overlay(split: true);
        final rail = SizedBox(
          width: chatSize,
          child: Material(
            color: colors.surfaceContainerLow,
            child: conversation(ctx),
          ),
        );
        final failed = ['loading', 'error'].contains(b.stage);
        return Row(
          children: [
            if (!rightHandPanel) rail,
            Expanded(
              child: failed
                  ? station
                        ? pendingVideo()
                        : Stack(
                            fit: StackFit.expand,
                            children: [
                              film(),
                              Positioned(
                                top: 4,
                                left: 4,
                                child: IconButton(
                                  tooltip: '返回',
                                  icon: const Icon(
                                    Icons.arrow_back_rounded,
                                    color: Colors.white,
                                  ),
                                  onPressed: () => fire('stage:main'),
                                ),
                              ),
                            ],
                          )
                  : overlay(),
            ),
            if (rightHandPanel) rail,
          ],
        );
      }
    }
    if (full && b.stage == 'vertical')
      return Stack(
        fit: StackFit.expand,
        children: [
          overlay(),
          Positioned(
            right: 16,
            bottom: b.id == 'route.LivePlay' ? 152 : 90,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                face(room ?? 7, radius: 19),
                const SizedBox(height: 12),
                IconButton.filledTonal(
                  onPressed: () => launchTool(ctx, 'mode'),
                  icon: const Icon(AstraIcons.frameScan, size: 20),
                ),
              ],
            ),
          ),
        ],
      );
    if (full &&
        b.stage == 'main' &&
        b.width >= 680 &&
        b.group != 'translation') {
      if (b.tv) {
        final tokens = PureLiveTokens64.of(ctx);
        return Stack(
          fit: StackFit.expand,
          children: [
            overlay(),
            Positioned(
              left: 32,
              bottom: 96,
              child: Material(
                color: const Color(0xCC0D111A),
                shape: SurfaceScale64.squircle(
                  16,
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: 0.2),
                    width: 0.85,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (channelGuide)
                        siteMark('iptv')
                      else if (station)
                        hostBadge(22)
                      else
                        DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.28),
                              width: 0.9,
                            ),
                          ),
                          child: face(room ?? 7, radius: 22),
                        ),
                      const SizedBox(width: 12),
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tokens.liveDot,
                          boxShadow: [
                            BoxShadow(
                              color: tokens.liveDot.withValues(alpha: 0.55),
                              blurRadius: 4,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        channelGuide
                            ? '自然频道 · 09:00'
                            : identity.$3 +
                                  '  ·  ' +
                                  (station ? b.title : '户外直播'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: overlay()),
          SizedBox(
            width: math.min(340, b.width * .38),
            child: conversation(ctx),
          ),
        ],
      );
    }
    if (full)
      return ['clean', 'lock', 'loading', 'error'].contains(b.stage)
          ? film(controls: true)
          : overlay();
    final title = b.id == 'detail.portraitInfo' ? b.artwork : identity.$2;
    if (b.wide && b.id == 'translation.live') return overlay(split: true);
    if (b.wide) {
      final chatW = (b.width * .3).clamp(268.0, 410.0);
      final chat = SizedBox(width: chatW, child: conversation(ctx));
      return frame(
        ctx,
        title,
        Row(
          children: [
            if (widget.hand) chat,
            Expanded(
              child: ['loading', 'error'].contains(b.stage)
                  ? film(controls: true)
                  : overlay(),
            ),
            if (!widget.hand) chat,
          ],
        ),
      );
    }
    final rk = widget.roomKey ?? _roomKey;
    if (!waitingRoom) offerRoom(ctx);
    return PortraitRoom64(
      key: rk,
      audio: values['audioOnly'] == true,
      title: title,
      host: channelGuide
          ? '自然频道 · IPTV'
          : station
          ? b.title + ' · ' + identity.$3
          : pendingLive
          ? identity.$3
          : hostLabel,
      avatar: channelGuide
          ? siteMark('iptv')
          : station
          ? hostBadge(18)
          : face(room ?? 7, radius: 18),
      onBack: () => fire('back'),
      onMore: () => channelGuide ? fire('route.Iptv') : launchTool(ctx, 'more'),
      panelLeft: !rightHandPanel,
      video: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => update(() => show = !show),
        child: film(),
      ),
      discussion: Builder(builder: conversation),
      audience: pendingLive
          ? null
          : channelGuide
          ? const Text('自然频道 · 09:00–10:00')
          : audience,
      quality: b.id == 'detail.qualityTight'
          ? '原画 1080P60 HDR · 高帧率'
          : _quality64[values['quality'] ?? 0],
      line: _routes64[values['line'] ?? 0],
      following: _roomFollowing,
      paused: paused,
      dan: dan,
      vpnLabel: liveVpnLabel,
      vpnActive: liveVpnActive,
      translate: translate,
      ready: b.stage != 'error' && b.stage != 'loading',
      visible: show,
      initial: _layoutExample(),
      onSave: (plan) {
        widget.onRoomSave?.call(plan);
        update(() {});
      },
      actions: {
        for (final id in RoomPlan.allowed.keys) id: () => action(ctx, id),
      },
    );
  }
}
