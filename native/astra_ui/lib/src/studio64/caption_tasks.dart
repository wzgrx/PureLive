part of 'framework.dart';

const _captionIssues64 = <String, (String, String, String, IconData)>{
  'network': (
    '网络连接已中断',
    '播放继续。网络恢复后再试，不重复发送上一段语音。',
    '重试连接',
    Icons.wifi_off_rounded,
  ),
  'auth': ('服务验证失败', '请在本机检查服务商配置与密钥状态。', '检查设置', Icons.key_outlined),
  'budget': (
    '已达到今日预算',
    '今日用量 10.00 / 10.00 元。云端翻译暂停。',
    '查看预算',
    Icons.account_balance_wallet_outlined,
  ),
  'permission': (
    '允许使用云端翻译？',
    '启用后会将所选音轨或字幕交给你配置的服务商处理，可能产生费用。仅当前场次生效。',
    '本次允许',
    Icons.cloud_outlined,
  ),
  'cast': ('播放已转到其他设备', '当前窗口没有同步音轨。可以返回本机观看。', '返回播放器', Icons.cast_rounded),
  'none': (
    '没有可用的同步音轨',
    '检查播放来源，或只显示视频自带字幕。',
    '选择输入来源',
    Icons.volume_off_outlined,
  ),
  'speed': ('当前倍速超出识别范围', '已暂时停止语音识别，原视频仍按当前速度播放。', '调整播放速度', Icons.speed),
  'busy': ('录制正在使用音轨', '等待录制完成后再开始转写，已有字幕仍在。', '查看录制', AstraIcons.rec),
  'heat': ('设备温度较高', '已暂停本机推理，降温后可重试。', '查看本机模型', Icons.thermostat),
  'memory': ('可用内存不足', '已释放离线模型，正在保护当前播放。', '管理模型', Icons.memory),
  'rtf': ('语音识别跟不上播放', '已停止堆积处理。可以使用已有字幕。', '选择输入来源', Icons.timer_outlined),
  'unsupported': (
    '此设备暂不支持本机推理',
    '可以选择同一局域网内的翻译主机。',
    '查看翻译主机',
    Icons.devices_rounded,
  ),
  'fail': ('模型载入失败', '自检未通过，请检查模型文件后重试。', '检查模型', Icons.error_outline),
  'quota': (
    '服务商额度不足',
    '服务商余额和本机预算分别计算。云端翻译已暂停。',
    '查看服务商',
    Icons.account_balance_wallet_outlined,
  ),
  'limited': ('请求暂时受限', '本场记录已保留。稍后可重新连接服务。', '稍后重试', Icons.timelapse),
  'pairAuth': ('配对已失效', '重新核对主机并取得新配对码。', '重新配对', Icons.link_off_rounded),
};

extension _CaptionTasks on _Frame {
  Widget ccAlert() {
    final key = phase64, tip = _captionIssues64[key]!;
    final permission = key == 'permission',
        guard = b.id == 'translation.protection';
    void act() {
      if (key == 'network' || key == 'limited' || permission) {
        final attempts = (values['retry.$key'] ?? 0) + 1;
        values['retry.$key'] = attempts;
        setU('ccNote', permission
            ? '本场已允许云端翻译 · 演示未发送数据'
            : '第 $attempts 次重试 · ${key == 'limited' ? '等待限流解除' : '等待网络恢复'}（预览）');
        return;
      }
      fire(switch (key) {
        'busy' => 'route.Recorder',
        'unsupported' || 'pairAuth' => 'translation.companion',
        'heat' || 'fail' || 'memory' => 'translation.models',
        'cast' => 'route.LivePlay',
        'none' || 'rtf' => 'translation.controls',
        'speed' => 'ui.replay.speed',
        _ => 'translation.settings',
      });
    }

    final tokens = tokens64;
    final accentIssue =
        permission || {'cast', 'busy', 'none', 'speed'}.contains(key);
    final badgeColor = accentIssue ? tokens.accent : tokens.danger;
    final message = Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            decoration: ShapeDecoration(
              color: accentIssue
                  ? tokens.accentSoft
                  : tokens.danger.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
              shape: SurfaceScale64.squircle(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Icon(
                tip.$4,
                size: b.tv ? 34 : 24,
                color: badgeColor,
              ),
            ),
          ),
          const SizedBox(height: 12),
          txt(tip.$1, bold: true, size: b.tv ? 24 : 18, lines: 3, color: tokens.ink),
          const SizedBox(height: 8),
          Text(
            tip.$2,
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: b.tv ? 19 : 14,
              height: 1.45,
              color: tokens.inkMuted,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
          if (key == 'budget')
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: LinearProgressIndicator(
                value: 1,
                minHeight: 6,
                color: tokens.danger,
                backgroundColor: tokens.surfaceSecondary,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          if (guard) helpU('本机保护始终开启 · 不自动转到云端'),
          if (values['ccNote'] != null) helpU(values['ccNote']),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 5,
            children: [
              FilledButton(onPressed: act, child: Text(tip.$3)),
              TextButton(
                onPressed: () => fire('back'),
                autofocus: b.tv,
                child: Text(permission ? '取消' : '继续观看'),
              ),
            ],
          ),
        ],
      ),
    );
    final pane = PanelGeometry64.bounds(
      canvasSize,
      permission ? PanelMode64.confirm : PanelMode64.choice,
      origin: Offset(widget.hand ? 48 : b.width - 56, 58),
      preferredWidth: b.tv ? 536 : 375,
      preferredHeight:
          (permission
              ? 254.0
              : guard
              ? 264.0
              : key == 'budget'
              ? 225.0
              : 207.0) +
          (b.width < 362 ? 18 : 0) +
          (b.scale > 1 ? 56 : 0) +
          (b.tv ? 40 : 0) +
          (values['ccNote'] != null ? 58 : 0),
    );
    final actions = permission
        ? <Widget>[]
        : [
            ccButton(
              '字幕设置',
              AstraIcons.prefs,
              () => fire('translation.settings'),
              onVideo: true,
            ),
            ccButton(
              '字幕记录',
              Icons.history,
              () => fire('translation.history'),
              onVideo: true,
            ),
          ];
    return Stack(
      fit: StackFit.expand,
      children: [
        photo(0),
        ColoredBox(color: permission ? Colors.black54 : Colors.black38),
        if (!permission)
          Positioned(
            left: 8,
            right: 8,
            top: 6,
            child: Row(
              children: [
                IconButton(
                  onPressed: () => fire('back'),
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                ),
                Expanded(
                  child: txt(
                    b.title.replaceAll('翻译服务 · ', ''),
                    color: Colors.white,
                    bold: true,
                  ),
                ),
                ...actions,
              ],
            ),
          ),
        Positioned.fromRect(
          rect: pane,
          child: SurfacePanel64(
            bounds: pane,
            available: canvasSize,
            child: SingleChildScrollView(child: message),
          ),
        ),
      ],
    );
  }

  Widget ccWall() {
    final int selected = values['selectedScene'] ?? 1;
    final int source =
        values['speaker'] ??
        switch (phase64) {
          'muted' => -1,
          'mixed' => -2,
          _ => 0,
        };
    final tall = b.width < b.height;
    final toggle = ccButton(
      source < 0 ? '独听选中画面' : '全部静音',
      source < 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
      () => setU('speaker', source < 0 ? selected : -1),
    );
    final tokens = tokens64;
    Widget cell(int i) {
      final focus = i == selected, cc = i == source;
      return Material(
        color: tokens.surface,
        shape: SurfaceScale64.squircle(
          14,
          side: BorderSide(
            color: focus ? tokens.accent : tokens.cardHairline,
            width: focus ? 2.2 : tokens.borderWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setU('selectedScene', i),
          child: Stack(
            fit: StackFit.expand,
            children: [
              photo(i),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x40060910), Color(0x18060910), Color(0x70060910)],
                  ),
                ),
              ),
              Positioned(
                top: 6,
                left: 6,
                child: Material(
                  color: focus ? tokens.accent : const Color(0xB80C1018),
                  shape: SurfaceScale64.squircle(
                    8,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 0.65,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    child: Text(
                      '${i + 1}' + (cc ? '  CC' : ''),
                      style: TextStyle(
                        color: focus ? tokens.onAccent : Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
              if (cc) captionLayer(compact: true, bare: true, bottom: 44),
              Positioned(
                right: 4,
                bottom: 4,
                child: IconButton(
                  tooltip: cc ? '静音' : '独听 ${i + 1}',
                  onPressed: () => setU('speaker', cc ? -1 : i),
                  style: IconButton.styleFrom(
                    backgroundColor: cc
                        ? tokens.accent
                        : const Color(0xAC0C1018),
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 0.65,
                    ),
                  ),
                  icon: Icon(
                    cc ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                    color: cc ? tokens.onAccent : Colors.white,
                    size: 18,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final wall = Padding(
      padding: const EdgeInsets.all(6),
      child: Column(
        children: [
          for (int i = 0; i < 4; i += 2)
            Expanded(
              child: Row(
                children: [
                  for (int j = i; j < i + 2; j++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: cell(j),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    final panel = scroll([
      note('选中画面 ${selected + 1}'),
      RoomSettingGroup(
        children: [
          ListTile(
            title: Text(
              source == -1
                  ? '全部静音'
                  : source == -2
                  ? '混音 · 未指定来源'
                  : '字幕来自画面 ${source + 1}',
            ),
            subtitle: const Text('只有独听画面生成语音字幕'),
          ),
          for (int i = 0; i < 4; i++)
            ListTile(
              leading: Icon(
                i == source
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_outlined,
              ),
              title: txt('画面 ${i + 1} · ' + _stories[i].$3),
              selected: i == source,
              trailing: i == source ? const Icon(Icons.check) : null,
              onTap: () => setU('speaker', i),
            ),
        ],
      ),
    ]);
    return ccPage(
      '多画面',
      [
        toggle,
        ccButton(
          '字幕控制',
          AstraIcons.captions,
          () => fire('translation.controls'),
        ),
      ],
      tall
          ? Column(
              children: [
                SizedBox(
                  height: math.min(b.height * .51, b.width * .93),
                  child: wall,
                ),
                Expanded(child: panel),
              ],
            )
          : Row(
              children: [
                Expanded(child: wall),
                SizedBox(width: math.min(b.width * .35, 342), child: panel),
              ],
            ),
    );
  }
}
