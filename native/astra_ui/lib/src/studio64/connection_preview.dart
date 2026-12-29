part of 'framework.dart';

const _loginScenes = {
  'route.BiliBiliQRLogin': 'bilibili',
  'route.BiliBiliWebLogin': 'bilibili',
  'route.DouyuAccountCookie': 'douyu',
  'route.DouyinCookie': 'douyin',
  // Legacy route name retained by both 5.9 and Neon.
  'route.DouyuCookie': 'douyin',
  'route.HuyaCookie': 'huya',
  'route.KuaishouCookie': 'kuaishou',
  'route.TwitchCookie': 'twitch',
  'route.YyCookie': 'yy',
  'route.Soop': 'soop',
};

(int, String)? _directRoom(String s) {
  const hosts = {
    'live.bilibili.com': 0,
    'www.douyu.com': 1,
    'douyu.com': 1,
    'www.huya.com': 2,
    'huya.com': 2,
    'live.douyin.com': 3,
    'live.kuaishou.com': 4,
  };
  final parsed = Uri.tryParse(s.contains('://') ? s : 'https://' + s);
  if (parsed == null ||
      !['https', 'http'].contains(parsed.scheme) ||
      parsed.userInfo.isNotEmpty ||
      parsed.pathSegments.isEmpty)
    return null;
  final platform = hosts[parsed.host], room = parsed.pathSegments.first;
  if (platform == null || !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(room))
    return null;
  return (platform, room);
}

extension _Connections64 on _Frame {
  Widget connectionPreview(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final id = _loginScenes[b.id]!, name = _sources64[id]!;
    final qr = b.id == 'route.BiliBiliQRLogin',
        web = b.id == 'route.BiliBiliWebLogin';
    final legacy = b.id == 'route.DouyuCookie';
    final compact = b.height < 460;
    final roomy = b.width >= 684 && b.height >= 500;
    final wide = b.width >= 684 && !roomy;
    final failed = b.stage == 'error' && values['retry'] != true;
    final ready =
        values['seen'] == true ||
        widget.spec.id == 'detail.qrWait' && values['retry'] != true;
    void again() => update(() {
      values['seen'] = false;
      values['retry'] = true;
    });
    final title = qr
        ? '扫码登录'
        : web
        ? '网页登录'
        : '平台账号';
    final status = failed
        ? (qr
              ? widget.spec.id == 'detail.qrExpired'
                    ? '登录码已过期'
                    : '登录码加载失败'
              : '模拟连接中断')
        : ready
        ? (widget.spec.id == 'detail.qrWait' ? '已扫码，请在手机上确认' : '已预览确认步骤')
        : qr
        ? '等待扫码'
        : web
        ? '等待网页授权'
        : '尚未配置';
    final icon = failed
        ? Icons.error_outline_rounded
        : ready
        ? Icons.task_alt_rounded
        : qr
        ? Icons.qr_code_scanner_rounded
        : web
        ? Icons.open_in_browser_rounded
        : Icons.person_outline_rounded;
    final color = failed
        ? t64.danger
        : ready
        ? t64.success
        : t64.accent;
    final detail = qr
        ? '仅预览扫码流程，请勿扫码。'
        : web
        ? '在哔哩哔哩授权后返回，或切换扫码。'
        : switch (id) {
            'douyu' => '授权后可查看登录状态与续期选项。',
            'douyin' => legacy ? '已从旧版入口转至抖音。' : '在抖音授权后返回查看状态。',
            'twitch' => '在 Twitch 授权后返回查看状态。',
            'yy' => '登录状态仅对应当前 YY 账号。',
            'soop' => '请在 SOOP 确认账号后返回。',
            'huya' => '在虎牙授权后返回查看状态。',
            _ => '在快手授权后返回查看状态。',
          };
    final summary = <Widget>[
      _ru64Group(
        ctx,
        borderColor: failed || ready
            ? color.withValues(alpha: t64.isDark ? 0.42 : 0.30)
            : t64.cardHairline,
        children: [
          ListTile(
            leading: siteMark(id),
            title: txt(name, size: 17, bold: true, color: t64.ink),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _ru64StatusPill(
                  t64,
                  status,
                  color: color,
                  dot: failed || ready || qr,
                  compact: true,
                ),
              ),
            ),
            trailing: _ru64IconWell(
              t64,
              icon,
              color: color,
              size: 38,
              iconSize: 20,
              radius: 11,
            ),
          ),
          if (qr && !failed && !ready)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: t64.isDark ? const Color(0xFFF5F7FB) : t64.surfaceSecondary,
                    shape: SurfaceScale64.squircle(
                      SurfaceScale64.card,
                      side: BorderSide(
                        color: t64.cardHairline,
                        width: t64.borderWidth,
                      ),
                    ),
                  ),
                  child: SizedBox(
                    width: compact ? 88 : 148,
                    height: compact ? 88 : 148,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.qr_code_2_rounded,
                          size: compact ? 42 : 78,
                          color: const Color(0xFF1A202B),
                        ),
                        const SizedBox(height: 5),
                        txt(
                          '仅示意',
                          size: 12,
                          bold: true,
                          color: const Color(0xFF5A6577),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Text(
              failed
                  ? (qr
                        ? '刷新后再试，或切换到网页登录。'
                        : (legacy ? '旧入口已转至抖音。可重试或返回平台账号管理。' : '可重试或返回平台账号管理。'))
                  : detail,
              style: TextStyle(
                height: 1.55,
                color: t64.inkMuted,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      _ru64Card(
        t64,
        radius: SurfaceScale64.control,
        color: t64.surfaceSecondary,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(Icons.shield_outlined, size: 16, color: t64.inkMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '离线预览 · 不连接平台，不接收登录资料。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: t64.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ];
    final actions = <Widget>[
      if (!wide) const SizedBox(height: 16),
      FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 46),
          shape: SurfaceScale64.squircle(SurfaceScale64.control),
        ),
        onPressed: failed || ready
            ? again
            : () => previewAction(
                ctx,
                '$name · 登录预览',
                '授权请在客户端完成。',
                '继续',
                () => values['seen'] = true,
              ),
        icon: Icon(
          failed || ready ? Icons.refresh_rounded : Icons.play_arrow_rounded,
          size: 19,
        ),
        label: Text(
          failed
              ? (qr ? '刷新示例' : '重试')
              : ready
              ? '重新预览'
              : '预览确认步骤',
        ),
      ),
      _ru64SectionTitle(t64, '其他操作'),
      _ru64Group(
        ctx,
        children: [
          if (qr || web)
            ListTile(
              leading: Icon(
                qr ? Icons.public_rounded : Icons.qr_code_rounded,
                size: 20,
                color: t64.accent,
              ),
              title: Text(qr ? '切换到网页登录' : '切换到扫码登录'),
              trailing: Icon(
                Icons.chevron_right_rounded,
                color: t64.inkSubtle,
              ),
              onTap: () =>
                  fire(qr ? 'route.BiliBiliWebLogin' : 'route.BiliBiliQRLogin'),
            ),
          if (id == 'douyu')
            ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              initiallyExpanded: b.stage.startsWith('scroll'),
              title: const Text('续期说明'),
              leading: Icon(Icons.history_rounded, size: 20, color: t64.accent),
              children: [
                ListTile(
                  subtitle: Text(
                    '失效后请在客户端确认。本演示不执行续期。',
                    style: TextStyle(color: t64.inkMuted),
                  ),
                ),
              ],
            ),
          ListTile(
            leading: Icon(
              Icons.people_outline_rounded,
              size: 20,
              color: t64.accent,
            ),
            title: const Text('平台账号管理'),
            trailing: Icon(Icons.chevron_right_rounded, color: t64.inkSubtle),
            onTap: () => fire('route.SettingsAccount'),
          ),
        ],
      ),
    ];
    Widget pane(List<Widget> items) => SingleChildScrollView(
      primary: false,
      padding: EdgeInsets.fromLTRB(
        inset,
        compact ? 8 : 18,
        inset,
        compact ? 10 : 22,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: items,
      ),
    );
    return frame(
      ctx,
      title,
      Align(
        alignment: roomy && id != 'douyu'
            ? const Alignment(0, -.38)
            : Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 864 : 490),
          child: roomy && id == 'douyu'
              ? Padding(
                  padding: EdgeInsets.only(top: b.height * .12),
                  child: pane([...summary, ...actions]),
                )
              : wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: pane(summary)),
                    Expanded(child: pane(actions)),
                  ],
                )
              : pane([...summary, ...actions]),
        ),
      ),
      dock: false,
    );
  }

  Widget linkWorkbench(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final link = importField.text.trim();
    final match = RegExp(r'https?://[^\s，。！？]+').firstMatch(link);
    final parsed = _directRoom(match?.group(0) ?? link);
    final error = values['invalidLink'] == true;
    void open() {
      if (parsed == null) {
        update(() => values['invalidLink'] = true);
        return;
      }
      fire('route.LivePlay');
    }

    final input = <Widget>[
      _ru64SectionTitle(t64, '平台链接'),
      _ru64Card(
        t64,
        radius: SurfaceScale64.card,
        elevated: true,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: importField,
                minLines: 2,
                maxLines: 4,
                maxLength: 768,
                style: TextStyle(
                  fontSize: 14,
                  color: t64.ink,
                  fontFeatures: _Ru64Optical._ru64Tabular,
                ),
                onChanged: (_) => update(() => values['invalidLink'] = false),
                decoration: _ru64InputDecoration(
                  t64,
                  hintText: '粘贴直播间链接或分享文字',
                  hintMaxLines: 2,
                  errorText: error ? '未识别房间，请检查平台和房间号' : null,
                  errorMaxLines: 2,
                  fillColor: t64.surfaceSecondary,
                ),
              ),
              if (parsed != null) ...[
                const SizedBox(height: 6),
                _ru64Card(
                  t64,
                  radius: SurfaceScale64.control,
                  color: t64.accentSoft,
                  borderColor: t64.accent.withValues(
                    alpha: t64.isDark ? 0.36 : 0.24,
                  ),
                  child: ListTile(
                    leading: mark(parsed.$1, 24),
                    title: txt(
                      _platformTitles[parsed.$1],
                      bold: true,
                      color: t64.ink,
                    ),
                    subtitle: _ru64TabularTxt(
                      '房间号 · ' + parsed.$2,
                      lines: 2,
                      color: t64.onAccentSoft,
                    ),
                    trailing: Icon(
                      Icons.check_circle_outline_rounded,
                      size: 19,
                      color: t64.accent,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        shape: SurfaceScale64.squircle(SurfaceScale64.control),
                      ),
                      onPressed: link.isEmpty ? null : open,
                      child: const Text('预览直播间'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      shape: SurfaceScale64.squircle(SurfaceScale64.control),
                      side: BorderSide(
                        color: t64.cardHairline,
                        width: t64.borderWidth,
                      ),
                    ),
                    onPressed: () => update(() {
                      importField.text = link.isEmpty
                          ? 'https://live.bilibili.com/12345'
                          : '';
                      values['invalidLink'] = false;
                    }),
                    child: Text(link.isEmpty ? '填入示例' : '清空'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      _ru64Group(
        ctx,
        children: [
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: Icon(
              Icons.info_outline_rounded,
              size: 20,
              color: t64.accent,
            ),
            title: const Text('支持的直链 · 5 个平台'),
            children: [
              ListTile(
                subtitle: Text(
                  _platformTitles.join('、') + '。Studio 只打开示例直播间，未联网解析短链。',
                  style: TextStyle(color: t64.inkMuted),
                ),
              ),
            ],
          ),
        ],
      ),
    ];
    final tools = <Widget>[
      _ru64SectionTitle(t64, '常用工具'),
      _ru64Group(
        ctx,
        children: [
          setting(
            '批量关注',
            hint: '同时识别多个直播间',
            icon: Icons.playlist_add_rounded,
            to: 'route.FollowBatch',
          ),
          setting(
            '热门视频',
            hint: '按平台浏览公开视频',
            icon: Icons.video_library_outlined,
            to: 'route.VideoCatalog',
          ),
          setting(
            '直播回放',
            hint: '浏览主播往期内容',
            icon: AstraIcons.recent,
            to: 'route.ReplayArchives',
          ),
          setting(
            '斗鱼回看与视频',
            hint: '按斗鱼房间查找录像和投稿',
            icon: Icons.ondemand_video_rounded,
            to: 'route.DouyuVod',
          ),
        ],
      ),
    ];
    Widget list(List<Widget> items) => ListView(
      primary: false,
      padding: EdgeInsets.fromLTRB(inset, 0, inset, 24),
      children: items,
    );
    return frame(
      ctx,
      '链接解析',
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 968),
          child: b.width >= 700
              ? Row(
                  children: [
                    Expanded(child: list(input)),
                    Expanded(child: list(tools)),
                  ],
                )
              : list([...input, ...tools]),
        ),
      ),
    );
  }
}
