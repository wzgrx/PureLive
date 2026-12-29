import 'visual_elements.dart';
import 'media_icons.dart';
import 'words.dart';
import 'package:material_ui/material_ui.dart';

import 'search.dart' show RoomAddress;

enum LoginProvider {
  bili('bilibili', '哔哩哔哩', 'passport.bilibili.com', '扫码或填写 Cookie'),
  douyu('douyu', '斗鱼', 'www.douyu.com', '可管理续期'),
  huya('huya', '虎牙', 'www.huya.com', '可验证登录状态'),
  douyin('douyin', '抖音', 'live.douyin.com', '联网验证'),
  kuaishou('kuaishou', '快手', 'live.kuaishou.com', '仅检查格式'),
  red('xiaohongshu', '小红书', 'www.xiaohongshu.com', '联网验证'),
  yy('yy', 'YY', 'www.yy.com', '仅检查格式'),
  twitch('twitch', 'Twitch', 'www.twitch.tv', '可检查账号信息', true),
  soop('soop', 'SOOP', 'www.sooplive.com', '可检查登录状态', true);

  const LoginProvider(
    this.id,
    this.label,
    this.domain,
    this.hint, [
    this.overseas = false,
  ]);
  final String id, label, domain, hint;
  final bool overseas;

  // Inherited 3.x bookmark. DouyuAccountCookie is the actual Douyu page.
  static LoginProvider fromPage(String view) => switch (view) {
    'platformDouyuAccountCookie' => douyu,
    'platformHuyaCookie' => huya,
    'platformDouyinCookie' || 'platformDouyuCookie' => douyin,
    'platformKuaishouCookie' => kuaishou,
    'platformYyCookie' => yy,
    'platformTwitchCookie' => twitch,
    'platformSoop' => soop,
    'biliWebsite' || 'biliScan' => bili,
    _ => throw ArgumentError.value(view, 'view'),
  };
}

const _gap = SizedBox(height: 12);
const _bold = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
Text _hint(BuildContext c, String text, {bool error = false}) => Text(
  text,
  style: TextStyle(
    fontSize: 13,
    height: 1.45,
    color: error
        ? Theme.of(c).colorScheme.error
        : Theme.of(c).colorScheme.onSurfaceVariant,
  ),
);
Widget _sub(BuildContext c, String name) => Padding(
  padding: const EdgeInsets.fromLTRB(2, 9, 2, 8),
  child: Text(
    name,
    style: TextStyle(
      color: Theme.of(c).colorScheme.primary,
      fontWeight: FontWeight.w600,
      fontSize: 13,
    ),
  ),
);
Widget _surface(
  BuildContext c,
  Widget child, {
  bool tone = false,
  double inset = 14,
}) {
  final cs = Theme.of(c).colorScheme;
  return Material(
    color: tone
        ? cs.primaryContainer.withValues(alpha: .55)
        : cs.surfaceContainerLow,
    borderRadius: BorderRadius.circular(15),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: EdgeInsets.all(inset), child: child),
  );
}

Widget _stack(List<Widget> children) =>
    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
Widget _split(bool wide, Widget a, Widget b, {int weight = 50}) => wide
    ? Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: weight, child: a),
          const SizedBox(width: 20),
          Expanded(flex: 100 - weight, child: b),
        ],
      )
    : _stack([a, _gap, b]);
Widget _logo(LoginProvider p, ImageProvider? image, [double size = 30]) =>
    image != null
        ? AstraSiteMark(image, size: size, fallback: (_) => Center(child: Text(p.label[0])))
        : ExcludeSemantics(child: SizedBox.square(
            dimension: size, child: Center(child: Text(p.label[0]))));
Widget _segments(
  BuildContext c,
  List<String> names,
  int active,
  ValueChanged<int> pick,
) {
  final cs = Theme.of(c).colorScheme;
  return _surface(
    c,
    Row(
      children: [
        for (final (i, name) in names.indexed)
          Expanded(
            child: Semantics(
              selected: active == i,
              child: TextButton(
                onPressed: () => pick(i),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  foregroundColor: active == i
                      ? cs.primary
                      : cs.onSurfaceVariant,
                  backgroundColor: active == i ? cs.surface : null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(name),
              ),
            ),
          ),
      ],
    ),
    inset: 3,
  );
}

class _ProviderPage extends StatefulWidget {
  const _ProviderPage(this.title, this.back, this.content, {this.reveal});
  final String title;
  final VoidCallback back;
  final GlobalKey? reveal;
  final Widget Function(bool wide, bool short) content;
  @override
  State<_ProviderPage> createState() => _ProviderPageState();
}

class _ProviderPageState extends State<_ProviderPage> {
  @override
  void initState() {
    super.initState();
    if (widget.reveal != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final c = widget.reveal?.currentContext;
        if (c != null) Scrollable.ensureVisible(c);
      });
  }

  @override
  Widget build(BuildContext c) => Column(
    children: [
      Row(
        children: [
          IconButton(
            onPressed: widget.back,
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back),
          ),
          Expanded(
            child: Text(
              widget.title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (c, b) {
            final wide =
                b.maxWidth >= 720 && MediaQuery.textScalerOf(c).scale(14) < 19;
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 884 : 580),
                  child: widget.content(wide, b.maxHeight < 400),
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}

class PlatformHub extends StatefulWidget {
  const PlatformHub({
    super.key,
    required this.onBack,
    required this.onOpen,
    this.logos = const {},
    this.connected = const {},
    this.section = 0,
  });
  final VoidCallback onBack;
  final ValueChanged<LoginProvider> onOpen;
  final Map<LoginProvider, ImageProvider> logos;
  final Set<LoginProvider> connected;
  final int section;
  @override
  State<PlatformHub> createState() => _PlatformHubState();
}

class _PlatformHubState extends State<PlatformHub> {
  final anchor = GlobalKey();
  int? selection;
  @override
  Widget build(BuildContext c) {
    final colors = Theme.of(c).colorScheme;
    final dest = switch (widget.section) {
      1 => LoginProvider.douyu,
      2 => LoginProvider.kuaishou,
      _ => null,
    };
    Widget group(bool overseas) => _stack([
      _sub(c, overseas ? '海外平台' : '国内平台'),
      _surface(
        c,
        _stack([
          for (final p in LoginProvider.values.where(
            (p) => p.overseas == overseas,
          )) ...[
            if (p != LoginProvider.bili && p != LoginProvider.twitch)
              const Divider(height: 1, indent: 12, endIndent: 12),
            InkWell(
              key: p == dest ? anchor : null,
              onTap: () => widget.onOpen(p),
              child: Container(
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    _logo(p, widget.logos[p]),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _stack([
                        Text(p.label, style: _bold),
                        _hint(c, p.hint),
                      ]),
                    ),
                    const SizedBox(width: 5),
                    _hint(c, widget.connected.contains(p) ? '已登录' : '未登录'),
                    const Icon(Icons.chevron_right, size: 18),
                  ],
                ),
              ),
            ),
          ],
        ]),
        inset: 0,
      ),
    ]);
    final filtered =
        widget.section == 3 ||
        (widget.section > 0 && MediaQuery.sizeOf(c).width >= 880);
    final tab = selection ?? (filtered ? 2 : 0);
    return _ProviderPage(
      '平台账号',
      widget.onBack,
      (wide, short) => _stack([
        _surface(
          c,
          Row(
            children: [
              Icon(Icons.lock_outline, color: colors.primary, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: _stack([
                  Text(
                    '已登录 ${widget.connected.length} / ${LoginProvider.values.length}',
                    style: _bold,
                  ),
                  _hint(c, '登录信息仅保存在本机，退出后将移除。'),
                ]),
              ),
            ],
          ),
        ),
        _gap,
        _segments(
          c,
          const ['全部', '国内', '海外'],
          tab,
          (i) => setState(() => selection = i),
        ),
        if (tab == 0)
          _split(wide, group(false), group(true))
        else
          group(tab == 2),
      ]),
      reveal: filtered ? null : anchor,
    );
  }
}

/// Host supplies a secure entry widget when connected. The default does not
/// read the system clipboard or accept secrets in an offline Studio session.
class PlatformAccountView extends StatelessWidget {
  const PlatformAccountView({
    super.key,
    required this.provider,
    required this.onBack,
    this.logo,
    this.invalid = false,
    this.showRenewal = false,
    this.entry,
    this.renewal,
  });
  final LoginProvider provider;
  final VoidCallback onBack;
  final ImageProvider? logo;
  final bool invalid, showRenewal;
  final Widget? entry, renewal;
  @override
  Widget build(BuildContext c) {
    final key = GlobalKey();
    return _ProviderPage(
      '${provider.label}账号',
      onBack,
      (wide, short) => _LoginForm(
        provider,
        logo,
        wide,
        short,
        invalid: invalid,
        renewalKey: key,
        showRenewal: showRenewal,
        entry: entry,
        renewal: renewal,
      ),
      reveal: showRenewal ? key : null,
    );
  }
}

class _LoginForm extends StatefulWidget {
  const _LoginForm(
    this.p,
    this.logo,
    this.wide,
    this.short, {
    this.invalid = false,
    this.renewalKey,
    this.showRenewal = false,
    this.entry,
    this.renewal,
  });
  final LoginProvider p;
  final ImageProvider? logo;
  final bool wide, short, invalid, showRenewal;
  final GlobalKey? renewalKey;
  final Widget? entry, renewal;
  @override
  State<_LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<_LoginForm> {
  late bool invalid = widget.invalid, expanded = widget.showRenewal;
  bool guide = false, sample = false, refreshLines = false;
  String note = '';
  @override
  Widget build(BuildContext c) {
    final p = widget.p, short = widget.short, cs = Theme.of(c).colorScheme;
    final intro = _stack([
      _surface(
        c,
        Row(
          children: [
            _logo(p, widget.logo, short ? 31 : 38),
            const SizedBox(width: 10),
            Expanded(
              child: _stack([Text(p.label, style: _bold), _hint(c, p.domain)]),
            ),
            _hint(c, '未登录'),
          ],
        ),
        inset: short ? 8 : 14,
      ),
      _gap,
      _surface(
        c,
        _stack([
          Row(
            children: [
              Icon(Icons.lock_outline, size: 17, color: cs.primary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(p.hint, style: _bold.copyWith(color: cs.primary)),
              ),
            ],
          ),
          _hint(c, '登录信息仅供本机使用，请勿分享。'),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => guide = !guide),
              icon: const Icon(Icons.info_outline, size: 17),
              label: Text(guide ? '收起说明' : '查看说明'),
            ),
          ),
          if (guide) _hint(c, '前往 ${p.domain} 登录自己的账号，再回到应用填写完整的登录信息。'),
        ]),
        tone: true,
        inset: short ? 7 : 13,
      ),
    ]);
    final demo = _stack([
      _surface(
        c,
        _stack([
          Container(
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: invalid ? cs.error : cs.outlineVariant),
            ),
            constraints: BoxConstraints(minHeight: short ? 56 : 106),
            padding: const EdgeInsets.all(12),
            child: _hint(
              c,
              sample || invalid ? '••••  ••••  ••••' : '粘贴${p.label}登录信息',
            ),
          ),
          if (invalid)
            Semantics(
              liveRegion: true,
              child: _hint(c, '格式有误，请复制完整的 Cookie 后重试。', error: true),
            ),
          if (!short) const SizedBox(height: 8),
          LayoutBuilder(
            builder: (c, b) {
              final buttons = [
                TextButton(
                  onPressed: () => setState(() {
                    invalid = false;
                    sample = true;
                    note = '已填入示例数据';
                  }),
                  child: const AstraText('粘贴'),
                ),
                TextButton(
                  onPressed: sample || invalid
                      ? () => setState(() {
                          sample = false;
                          invalid = false;
                          note = '';
                        })
                      : null,
                  child: const AstraText('清空'),
                ),
                FilledButton(
                  onPressed: sample && !invalid
                      ? () => setState(() {
                          sample = false;
                          note = '演示完成，未保存登录信息。';
                        })
                      : null,
                  child: const AstraText('保存'),
                ),
              ];
              return b.maxWidth < 230 ||
                      MediaQuery.textScalerOf(c).scale(14) > 16
                  ? Wrap(children: buttons)
                  : Row(
                      children: [
                        buttons.first,
                        buttons[1],
                        const Spacer(),
                        buttons.last,
                      ],
                    );
            },
          ),
        ]),
        inset: short ? 9 : 14,
      ),
      const SizedBox(height: 5),
      _hint(c, note.isEmpty ? '预览使用示例数据，不读取真实登录信息。' : note),
    ]);
    final fields = _stack([
      _sub(c, 'Cookie'),
      widget.entry ?? demo,
      if (p == LoginProvider.douyu) ...[
        _sub(c, '续期'),
        KeyedSubtree(
          key: widget.renewalKey,
          child:
              widget.renewal ??
              _surface(
                c,
                _stack([
                  InkWell(
                    onTap: () => setState(() => expanded = !expanded),
                    child: Row(
                      children: [
                        const Icon(AstraIcons.refresh, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _stack([
                            Text(ClientWords.of(c,'定时刷新播放地址'), style: _bold),
                            _hint(c, ClientWords.of(c,refreshLines?'开':'关')),
                          ]),
                        ),
                        Icon(expanded ? Icons.expand_less : Icons.expand_more),
                      ],
                    ),
                  ),
                  if (expanded) ...[
                    _gap,
                    SwitchListTile(
                      title:Text(ClientWords.of(c,'定时刷新播放地址')),
                      subtitle:Text(ClientWords.of(c,'斗鱼直播约每 5 分钟断流时可开启。仅影响播放地址，不刷新登录信息。')),
                      value:refreshLines,onChanged:(v)=>setState(()=>refreshLines=v)),
                  ],
                ]),
              ),
        ),
      ],
    ]);
    return _split(widget.wide, intro, fields, weight: 36);
  }
}

class BiliLoginChoice extends StatefulWidget {
  const BiliLoginChoice({
    super.key,
    required this.onBack,
    this.logo,
    this.expired = false,
    this.fromWeb = false,
    this.webView,
    this.scanView,
    this.entry,
  });
  final VoidCallback onBack;
  final bool expired, fromWeb;
  final ImageProvider? logo;
  final Widget? webView, scanView, entry;
  @override
  State<BiliLoginChoice> createState() => _BiliLoginChoiceState();
}

class _BiliLoginChoiceState extends State<BiliLoginChoice> {
  late bool manual = widget.fromWeb, expired = widget.expired;
  bool scanned = false;
  @override
  Widget build(BuildContext c) {
    final cs = Theme.of(c).colorScheme;
    if (widget.fromWeb && widget.webView != null) return widget.webView!;
    return _ProviderPage('哔哩哔哩账号', widget.onBack, (wide, short) {
      final side = short ? 150.0 : 190.0;
      final scan = Center(
        child: Container(
          height: side,
          width: side,
          decoration: BoxDecoration(
            border: Border.all(color: cs.outlineVariant),
            color: cs.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                expired ? Icons.schedule : Icons.qr_code_scanner,
                color: expired ? cs.error : cs.primary,
                size: expired ? 40 : 66,
              ),
              const SizedBox(height: 10),
              Text(
                expired ? '二维码已失效' : '扫码区域 · 预览',
                style: TextStyle(
                  color: expired ? cs.error : cs.primary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      );
      final prompt = Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _logo(LoginProvider.bili, widget.logo, 24),
              const SizedBox(width: 6),
              const AstraText('哔哩哔哩', style: _bold),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            expired ? '请刷新后再次扫码' : '打开哔哩哔哩扫一扫',
            style: _bold.copyWith(fontSize: 18),
          ),
          _hint(c, expired ? '刷新后旧码将作废。' : '扫码后请在手机上确认登录。'),
          FilledButton.tonal(
            onPressed: () => setState(() {
              if (expired) {
                expired = false;
                scanned = false;
              } else {
                scanned = !scanned;
              }
            }),
            child: Text(
              expired
                  ? '刷新二维码'
                  : scanned
                  ? '取消扫码'
                  : '模拟扫码',
            ),
          ),
          _hint(c, scanned ? '等待手机确认 · 演示' : '仅演示扫码流程'),
        ],
      );
      return _stack([
        if (widget.fromWeb)
          _surface(
            c,
            _hint(c, '当前预览未接入内置浏览器，可使用扫码或手动填写。'),
            tone: true,
            inset: short ? 6 : 12,
          ),
        if (!short) _gap,
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: _segments(
              c,
              const ['二维码登录', '填写 Cookie'],
              manual ? 1 : 0,
              (i) => setState(() {
                manual = i == 1;
                scanned = false;
              }),
            ),
          ),
        ),
        if (!short) _gap,
        if (manual)
          _LoginForm(
            LoginProvider.bili,
            widget.logo,
            wide,
            short,
            entry: widget.entry,
          )
        else
          widget.scanView ??
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: _surface(
                    c,
                    wide
                        ? Row(
                            children: [
                              Expanded(child: scan),
                              Expanded(child: prompt),
                            ],
                          )
                        : Column(children: [scan, _gap, prompt]),
                    inset: short ? 8 : 20,
                  ),
                ),
              ),
      ]);
    });
  }
}

/// The host resolves the link only after the user has confirmed the room,
/// quality and line. It also owns any interaction with the clipboard.
class RoomLinkTools extends StatefulWidget {
  const RoomLinkTools({
    super.key,
    required this.onBack,
    required this.onOpen,
    required this.onTool,
    this.onDirect,
    this.onPaste,
    this.qualities = const ['原画', '高清'],
    this.lines = const ['线路 1', '线路 2'],
  });
  final VoidCallback onBack;
  final ValueChanged<RoomAddress> onOpen;
  final ValueChanged<int> onTool;
  final Future<String?> Function()? onPaste;
  final Future<bool> Function(RoomAddress room, String quality, String line)?
  onDirect;
  final List<String> qualities, lines;
  @override
  State<RoomLinkTools> createState() => _RoomLinkToolsState();
}

enum _Resolve { input, error, room, quality, line, ready, copying, done }

class _RoomLinkToolsState extends State<RoomLinkTools> {
  final controller = TextEditingController();
  final focus = FocusNode();
  bool guide = false;
  RoomAddress? room;
  String quality = '', line = '';
  int generation = 0;
  _Resolve step = _Resolve.input;
  void clear() {
    generation++;
    room = null;
    quality = '';
    line = '';
    step = _Resolve.input;
  }

  void resolve(bool direct) {
    setState(() {
      clear();
      room = RoomAddress.parse(controller.text);
      step = room == null
          ? _Resolve.error
          : direct
          ? _Resolve.quality
          : _Resolve.room;
    });
  }

  Future<void> copy() async {
    final stamp = ++generation;
    setState(() => step = _Resolve.copying);
    bool done;
    try {
      done = await widget.onDirect?.call(room!, quality, line) ?? true;
    } catch (_) {
      done = false;
    }
    if (mounted && generation == stamp)
      setState(() => step = done ? _Resolve.done : _Resolve.error);
  }

  Future<void> paste() async {
    final stamp = ++generation;
    try {
      final sample = widget.onPaste == null
          ? 'https://live.bilibili.com/123'
          : await widget.onPaste!();
      if (!mounted || stamp != generation || sample == null) return;
      setState(() {
        clear();
        controller.text = sample;
      });
    } catch (_) {
      if (mounted && stamp == generation) setState(() => step = _Resolve.error);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    focus.dispose();
    super.dispose();
  }

  Widget reply(BuildContext c) {
    final desc = room == null
        ? '请检查直播间链接后重试'
        : '${room!.platform} · ${room!.room}';
    final prompt = switch (step) {
      _Resolve.error => room == null ? desc : '获取失败，请重试',
      _Resolve.quality => '选择画质',
      _Resolve.line => '选择线路 · $quality',
      _Resolve.done => widget.onDirect == null ? '演示结束，未写入剪贴板' : '已复制直链',
      _Resolve.copying => '正在获取直链',
      _Resolve.ready => '$desc · $quality · $line',
      _ => desc,
    };
    return _surface(
      c,
      _stack([
        Semantics(liveRegion: true, child: Text(prompt, style: _bold)),
        Wrap(
          spacing: 6,
          children: [
            if (step == _Resolve.room)
              FilledButton(
                onPressed: () => widget.onOpen(room!),
                child: const Text('打开直播间'),
              ),
            if (step == _Resolve.quality)
              for (final v in widget.qualities)
                OutlinedButton(
                  onPressed: () => setState(() {
                    quality = v;
                    step = _Resolve.line;
                  }),
                  child: Text(v),
                ),
            if (step == _Resolve.line)
              for (final v in widget.lines)
                OutlinedButton(
                  onPressed: () => setState(() {
                    line = v;
                    step = _Resolve.ready;
                  }),
                  child: Text(v),
                ),
            if (step == _Resolve.ready)
              FilledButton(
                onPressed: copy,
                child: Text(widget.onDirect == null ? '复制示例直链' : '复制直链'),
              ),
            TextButton(
              onPressed: () {
                setState(clear);
                focus.requestFocus();
              },
              child: Text(step == _Resolve.error ? '重新输入' : '取消'),
            ),
          ],
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext c) =>
      _ProviderPage('链接解析', widget.onBack, (wide, short) {
        final input = _stack([
          _sub(c, '手动输入'),
          _surface(
            c,
            _stack([
              _hint(c, '输入直播间地址或含有链接的分享文字。'),
              if (!short) _gap,
              TextField(
                controller: controller,
                focusNode: focus,
                maxLines: short ? 1 : 2,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => resolve(false),
                onChanged: (_) => setState(clear),
                decoration: InputDecoration(
                  hintText: '粘贴链接或分享文字',
                  hintStyle: const TextStyle(fontSize: 14),
                  border: const OutlineInputBorder(),
                  suffixIcon: controller.text.isEmpty
                      ? IconButton(
                          onPressed: paste,
                          tooltip: widget.onPaste == null ? '填入示例' : '粘贴',
                          icon: const Icon(Icons.link),
                        )
                      : IconButton(
                          onPressed: () {
                            controller.clear();
                            setState(clear);
                          },
                          tooltip: '清空',
                          icon: const Icon(Icons.cancel_outlined),
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => resolve(false),
                      child: const Text('跳转房间'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed:
                          controller.text.trim().isEmpty ||
                              widget.qualities.isEmpty ||
                              widget.lines.isEmpty
                          ? null
                          : () => resolve(true),
                      child: const AstraText('获取直链'),
                    ),
                  ),
                ],
              ),
            ]),
            inset: short ? 10 : 14,
          ),
          if (step != _Resolve.input) ...[_gap, reply(c)],
          _gap,
          _surface(
            c,
            _stack([
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('支持的平台', style: _bold),
                subtitle: _hint(c, '查看可识别的地址'),
                trailing: Icon(guide ? Icons.expand_less : Icons.expand_more),
                onTap: () => setState(() => guide = !guide),
              ),
              if (guide)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: _hint(c, '哔哩哔哩、斗鱼、虎牙、抖音、快手。短链接需由客户端展开。'),
                ),
            ]),
            inset: 0,
          ),
        ]);
        const tools = [
          (Icons.movie_outlined, '热门视频', '查看平台视频'),
          (AstraIcons.recent, '直播回放', '按主播和日期查找'),
          (Icons.language, '斗鱼鱼吧与视频', '查看主播发布的内容'),
          (Icons.schedule, '常用预设', '管理直播间自动操作'),
        ];
        final list = _stack([
          _sub(c, '常用工具'),
          _surface(
            c,
            _stack([
              for (final (i, t) in tools.indexed) ...[
                if (i > 0) const Divider(height: 1, indent: 12, endIndent: 12),
                ListTile(
                  dense: short,
                  leading: Icon(
                    t.$1,
                    size: 20,
                    color: Theme.of(c).colorScheme.primary,
                  ),
                  minLeadingWidth: 18,
                  horizontalTitleGap: 10,
                  title: Text(t.$2, style: _bold),
                  subtitle: _hint(c, t.$3),
                  trailing: const Icon(Icons.chevron_right, size: 18),
                  onTap: () => widget.onTool(i),
                ),
              ],
            ]),
            inset: 0,
          ),
        ]);
        return _split(wide, input, list);
      });
}
