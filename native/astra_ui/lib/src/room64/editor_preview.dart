part of 'surface.dart';

extension _EditorPreviews on _EditorState {
  Widget _zone4Preview(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final showSc = plan.flag('highlights');
    final rev = showSc && plan.flag('reverse');
    final center = plan.flag('centerTabs');
    final showTicker = showSc && plan.flag('scTicker');
    final showFilter = plan.flag('filterBar');
    Widget tab(String label, bool active) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? tokens.accent : tokens.inkMuted,
            ),
          ),
        ),
        Container(
          height: 2.5,
          width: active ? 28 : 0,
          decoration: BoxDecoration(
            color: tokens.accent,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      child: DecoratedBox(
        key: const ValueKey('room64-zone4-preview'),
        decoration: ShapeDecoration(
          color: tokens.surface,
          shape: SurfaceScale64.squircle(
            14,
            side: BorderSide(
              color: tokens.cardHairline,
              width: tokens.borderWidth,
            ),
          ),
        ),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(14)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 6, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: center
                            ? Alignment.center
                            : AlignmentDirectional.centerStart,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!rev) tab('弹幕列表', true),
                              if (showSc) tab('醒目留言', false),
                              if (rev) tab('弹幕列表', true),
                            ],
                          ),
                        ),
                      ),
                    ),
                    for (final id in plan.rows[4])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(
                          _tools[id]!.$2,
                          size: 17,
                          color: tokens.inkMuted,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(
                        AstraIcons.prefs,
                        size: 17,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                thickness: tokens.borderWidth,
                color: tokens.hairline,
              ),
              if (showTicker)
                Container(
                  color: tokens.surfaceSecondary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: tokens.accentSoft,
                        shape: SurfaceScale64.squircle(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        child: Text(
                          '山野来信 · ¥30 · 01:48',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: tokens.onAccentSoft,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (showFilter)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    border: showTicker
                        ? Border(
                            top: BorderSide(
                              color: tokens.hairline,
                              width: tokens.borderWidth,
                            ),
                          )
                        : null,
                  ),
                  child: Wrap(
                    spacing: 6,
                    children: [
                      for (final (i, label) in const [
                        '全部',
                        '醒目留言',
                        '礼物',
                        '译文',
                      ].indexed)
                        DecoratedBox(
                          decoration: ShapeDecoration(
                            color: i == 0
                                ? tokens.accentSoft
                                : tokens.surfaceSecondary,
                            shape: SurfaceScale64.squircle(7),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: i == 0
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: i == 0
                                    ? tokens.onAccentSoft
                                    : tokens.inkMuted,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _zone5Preview(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final colors = Theme.of(context).colorScheme;
    final pad = [7.0, 4.5, 2.0][plan.getValue('density')];
    final stamp = plan.flag('stamp');
    final showBadge = plan.flag('badge');
    final br = plan.flag('breakLine');
    final showGifts = plan.flag('gifts');
    final merged = plan.flag('giftMerge');
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      child: DecoratedBox(
        key: const ValueKey('room64-zone5-preview'),
        decoration: ShapeDecoration(
          color: tokens.surface,
          shape: SurfaceScale64.squircle(
            14,
            side: BorderSide(
              color: tokens.cardHairline,
              width: tokens.borderWidth,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(vertical: pad),
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(fontSize: 13, color: tokens.ink),
                    children: [
                      if (stamp)
                        TextSpan(
                          text: '09:41  ',
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.inkSubtle,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ...room64Metadata(
                        plan,
                        badges: [
                          if (showBadge)
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Container(
                                margin: const EdgeInsets.only(right: 5),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: ShapeDecoration(
                                  color: tokens.accentSoft,
                                  shape: SurfaceScale64.squircle(5),
                                ),
                                child: Text(
                                  '雪山 12',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.onAccentSoft,
                                  ),
                                ),
                              ),
                            ),
                        ],
                        author: [
                          TextSpan(
                            text: '小橘子  ',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: room64NameColor(colors, plan, '小橘子'),
                            ),
                          ),
                        ],
                      ),
                      if (br) const TextSpan(text: '\n'),
                      const TextSpan(text: '终于赶上直播了！'),
                    ],
                  ),
                ),
              ),
              if (showGifts)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: pad),
                  child: Text(
                    merged
                        ? '新月  送出 星光 × 5'
                        : '新月  送出 星光 × 1 · 连续展开',
                    style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
