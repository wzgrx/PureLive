part of 'framework.dart';

/// The kit renders each production primitive in the context where it is used.
extension _ComponentSamples64 on _Frame {
  Widget kit(BuildContext ctx) {
    final tokens = PureLiveTokens64.of(ctx);
    final wide = b.wide || b.tv;
    final valuesPane = <Widget>[], contextPane = <Widget>[];
    void group(List<Widget> list, String title, List<Widget> children) {
      list.addAll([note(title), RoomSettingGroup(children: children)]);
    }

    switch (b.id) {
      case 'kit.type':
        group(valuesPane, '字体层级', [
          for (final (size, title) in [
            (22.0, '房间标题'),
            (18.0, '主要操作'),
            (15.0, '正文'),
            (12.0, '辅助信息'),
          ])
            ListTile(
              title: txt(title, bold: size >= 18, size: size, color: tokens.ink),
              trailing: Text(
                '${size.round()} sp',
                style: TextStyle(
                  fontSize: 13,
                  color: tokens.inkMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ]);
        group(contextPane, '主题颜色', [
          for (final (tone, name) in [
            (tokens.accent, '强调色'),
            (tokens.ink, '正文'),
            (tokens.inkMuted, '次级文字'),
            (tokens.cardHairline, '分隔线'),
            (tokens.danger, '危险操作'),
          ])
            ListTile(
              leading: DecoratedBox(
                decoration: ShapeDecoration(
                  color: tone,
                  shape: SurfaceScale64.squircle(
                    8,
                    side: BorderSide(
                      color: tokens.cardHairline,
                      width: 0.75,
                    ),
                  ),
                ),
                child: const SizedBox.square(dimension: 28),
              ),
              title: txt(name, color: tokens.ink),
              trailing: Text(
                '#' +
                    tone
                        .toARGB32()
                        .toRadixString(16)
                        .substring(2)
                        .toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.inkMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ]);
        contextPane.addAll([
          note('文字示例'),
          txt('风起雪山，等日照金山', bold: true, size: 21, lines: 2, color: tokens.ink),
          Text(
            '阿岚在路上 · 18.6 万人气',
            style: TextStyle(
              fontSize: 14,
              color: tokens.inkMuted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ]);
      case 'kit.control':
        valuesPane.addAll([note('输入'), taskSearch('搜索房间或主播')]);
        group(valuesPane, '开关和选择', [
          setting('显示弹幕+', icon: AstraIcons.dan),
          setting('显示已播时长-', icon: Icons.timer_outlined),
          setting(
            '画质>原画',
            icon: AstraIcons.quality,
            to: 'setting.prefer_resolution',
          ),
        ]);
        contextPane.addAll([
          note('按钮状态'),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => update(
                  () => values['following'] = values['following'] != true,
                ),
                icon: Icon(
                  values['following'] == true
                      ? AstraIcons.heartActive
                      : AstraIcons.heart,
                  size: 17,
                ),
                label: Text(values['following'] == true ? '已关注' : '关注'),
              ),
              OutlinedButton(
                onPressed: () => update(historySearch.clear),
                child: const Text('重置输入'),
              ),
              const FilledButton(onPressed: null, child: Text('暂不可用')),
            ],
          ),
          note('状态标记'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              capsule('正在直播', icon: AstraIcons.play),
              capsule('未开播', active: false),
              capsule('已关注', icon: AstraIcons.heart),
            ],
          ),
        ]);
      case 'kit.media':
        final single = values['compactList'] == true;
        valuesPane.addAll([
          note('房间卡片'),
          looseSegments(
            ['网格', '列表'],
            single ? 1 : 0,
            (i) => update(() => values['compactList'] = i == 1),
          ),
          const SizedBox(height: 10),
          setting('卡片样式', icon: AstraIcons.grid, to: 'search.card_radius'),
        ]);
        contextPane.addAll([
          note('内容预览'),
          LayoutBuilder(
            builder: (context, box) {
              final columns = single || box.maxWidth < 288 ? 1 : 2;
              final width = (box.maxWidth - 10 * (columns - 1)) / columns;
              final scale = MediaQuery.textScalerOf(ctx).scale(14) / 14;
              final lines = 40 * scale + 21;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (int i = 0; i < 4; i++)
                    SizedBox(
                      width: width,
                      height: single ? 38 + 51 * scale : width * 9 / 16 + lines,
                      child: channelCard(
                        context,
                        i,
                        single,
                        false,
                        lines,
                        width,
                      ),
                    ),
                ],
              );
            },
          ),
        ]);
      case 'kit.nav':
        final selected = values['sampleTab'] ?? 0;
        valuesPane.addAll([
          note('关注栏目'),
          looseSegments(
            ['已开播', '录播', '未开播'],
            selected,
            (i) => update(() => values['sampleTab'] = i),
          ),
          const SizedBox(height: 12),
        ]);
        group(valuesPane, '导航选项', [
          setting(
            '调整顺序',
            icon: Icons.reorder_rounded,
            to: 'setting.home_menus',
          ),
          setting(
            '导航文字',
            icon: Icons.title_rounded,
            to: 'setting.navigation_mobile_labels',
          ),
        ]);
        contextPane.addAll([
          note('磨砂导航'),
          lookSample(
            ctx,
            'setting.liquid_glass_frost',
            values['frost'] ?? 50,
            true,
          ),
          Row(
            children: [
              Expanded(
                child: Slider(
                  min: 0,
                  max: 100,
                  value: (values['frost'] ?? 50).toDouble(),
                  onChanged: (v) => update(() => values['frost'] = v.round()),
                ),
              ),
              Text(
                '${values['frost'] ?? 50}%',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          note('当前栏目'),
          txt(['已开播', '录播', '未开播'][selected], size: 18, bold: true, color: tokens.ink),
        ]);
      case 'kit.chat':
        final items = List<String>.from(values['posted'] ?? []);
        valuesPane.addAll([
          note('消息类型'),
          RoomSettingGroup(
            children: [
              for (final (name, body) in [
                ('主播', '风起雪山，等日照金山'),
                ('山野来信', '今天的云好漂亮'),
                ('青柠汽水', '这里是哪里呀？'),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      txt(name + '  ', color: colors.primary, bold: true),
                      Expanded(child: txt(body, lines: 3)),
                    ],
                  ),
                ),
              ListTile(
                leading: Icon(
                  Icons.card_giftcard_rounded,
                  color: colors.primary,
                ),
                title: txt('小橘子 送出星光 × 5', lines: 2),
              ),
              for (final item in items)
                ListTile(title: txt('我  ·  ' + item, lines: 4)),
            ],
          ),
        ]);
        contextPane.addAll([
          note('本地互动'),
          LocalMessageBar(
            onTools: () => fire('ui.chat.local-style'),
            onSend: (s) {
              if (s.trim().isNotEmpty)
                update(() => values['posted'] = [...items, s.trim()]);
            },
          ),
          setting('弹幕样式', icon: AstraIcons.dan, to: 'category.danmaku'),
          setting(
            '醒目留言',
            icon: Icons.star_outline_rounded,
            to: 'ui.chat.super',
          ),
        ]);
      case 'kit.notice':
        final state = values['sampleState'] ?? 0;
        valuesPane.addAll([
          note('反馈状态'),
          looseSegments(
            ['空白', '加载', '失败'],
            state,
            (i) => update(() => values['sampleState'] = i),
          ),
          note('确认操作'),
          OutlinedButton(
            onPressed: () => previewAction(
              ctx,
              '清空搜索记录',
              '此操作会移除本机搜索记录。',
              '清空',
              () => values['cleared'] = true,
              destructive: true,
            ),
            child: Text(values['cleared'] == true ? '已清空示例' : '清空搜索记录'),
          ),
        ]);
        group(contextPane, '状态预览', [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                if (state == 1)
                  Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: .6,
                          minHeight: 4,
                          color: tokens.accent,
                          backgroundColor: tokens.accentSoft,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          InkSkeleton64(width: 96, height: 12, radius: 6),
                          SizedBox(width: 8),
                          InkSkeleton64(width: 54, height: 12, radius: 6),
                        ],
                      ),
                    ],
                  )
                else
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: state == 2
                          ? tokens.danger.withValues(alpha: 0.12)
                          : tokens.accentSoft,
                      shape: SurfaceScale64.squircle(
                        18,
                        side: BorderSide(
                          color: (state == 2 ? tokens.danger : tokens.accent)
                              .withValues(alpha: 0.24),
                          width: tokens.borderWidth,
                        ),
                      ),
                    ),
                    child: SizedBox.square(
                      dimension: 62,
                      child: Icon(
                        state == 2
                            ? Icons.cloud_off_rounded
                            : AstraIcons.emptySearch,
                        size: 30,
                        color: state == 2 ? tokens.danger : tokens.accent,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                txt(
                  ['没有匹配的结果', '正在加载', '暂时连接失败'][state],
                  size: 16,
                  bold: true,
                  color: tokens.ink,
                ),
                const SizedBox(height: 6),
                txt(
                  ['试试其他房间名或主播名', '保留原内容，稍后刷新', '检查网络后重试'][state],
                  lines: 2,
                  color: tokens.inkMuted,
                ),
                if (state == 2)
                  TextButton(
                    onPressed: () => update(() => values['sampleState'] = 1),
                    child: const Text('重试'),
                  ),
              ],
            ),
          ),
        ]);
    }
    return taskPage(
      ctx,
      b.title,
      valuesPane,
      contextPane,
      nav: b.id == 'kit.nav' && wide,
    );
  }
}
