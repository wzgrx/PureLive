import 'words.dart';
import 'package:material_ui/material_ui.dart';
import 'activity.dart';
import 'package:flutter/services.dart';

enum PeerRole { sync, remote }

enum PeerLink { available, connected, disconnected }

enum PeerCommand {
  refresh,
  enable,
  disable,
  showCode,
  scan,
  pair,
  disconnect,
  change,
  retry,
  hint,
  requestAccounts,
  omitAccounts,
  enableMirror,
  disableMirror,
  receivePreview,
  selectForSending,
  push,
  share,
  pause,
  play,
  up,
  down,
  left,
  right,
  confirm,
  back,
  home,
  menu,
  volumeUp,
  volumeDown,
}

/// The host owns the selected device, lifecycle, credentials and command transport.
/// Link state changes only after a reply from the host.
class PeerPanel extends StatefulWidget {
  const PeerPanel({
    super.key,
    required this.role,
    required this.link,
    required this.device,
    required this.onBack,
    required this.onCommand,
    required this.onManual,
    this.available = true,
    this.canScan = false,
    this.local = false,
    this.accounts = false,
    this.mirror = false,
    this.code,
    this.other,
    this.busy = false,
    this.manual = false,
    this.program,
    this.art,
    this.paused = false,
    this.volume = 55,
  });
  final PeerRole role;
  final PeerLink link;
  final String device;
  final String? code, other, program;
  final bool available, canScan, local, accounts, mirror, busy, manual, paused;
  final int volume;
  final ImageProvider? art;
  final VoidCallback onBack;
  final ValueChanged<PeerCommand> onCommand;
  final void Function(String address, String pairingCode) onManual;
  @override
  State<PeerPanel> createState() => _PeerPanelState();
}

class _PeerPanelState extends State<PeerPanel> {
  final address = TextEditingController(), digits = TextEditingController();
  final codeFocus = FocusNode();
  late bool manual = widget.manual;
  bool reveal = false;
  String? message;
  bool get paired => widget.link == PeerLink.connected;
  bool get error => widget.link == PeerLink.disconnected;
  bool get control => widget.role == PeerRole.remote;
  ColorScheme get color => Theme.of(context).colorScheme;
  @override
  void dispose() {
    address.dispose();
    digits.dispose();
    codeFocus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PeerPanel old) {
    super.didUpdateWidget(old);
    if (widget.manual != old.manual) manual = widget.manual;
    if (old.link != widget.link ||
        old.device != widget.device ||
        old.role != widget.role) {
      digits.clear();
      address.clear();
      manual = false;
      reveal = false;
      message = null;
    }
    if (!widget.local || widget.code != old.code) reveal = false;
  }

  VoidCallback? send(PeerCommand action, {bool requireLink = false}) =>
      widget.busy || requireLink && !paired
      ? null
      : () {
          if (!widget.busy && (!requireLink || paired))
            widget.onCommand(action);
        };
  Widget heading(String name) => Padding(
    padding: const EdgeInsets.fromLTRB(3, 10, 0, 7),
    child: Text(
      name,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: color.primary,
      ),
    ),
  );
  Widget group(List<Widget> children) => Material(
    color: color.surfaceContainerLow,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: color.outlineVariant),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < children.length; i++) ...[
          if (i > 0) const Divider(height: 1, indent: 12, endIndent: 12),
          children[i],
        ],
      ],
    ),
  );
  Widget line(
    IconData glyph,
    String title,
    String hint, {
    Widget? end,
    VoidCallback? action,
    bool disabled = false,
  }) {
    return InkWell(
      onTap: disabled ? null : action,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 11),
        child: Row(
          children: [
            Icon(
              glyph,
              size: 19,
              color: disabled ? color.outline : color.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: disabled ? color.outline : null,
                    ),
                  ),
                  if (hint.isNotEmpty)
                    Text(hint, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            if (end != null)
              end
            else if (!disabled)
              const Icon(Icons.chevron_right, size: 19),
          ],
        ),
      ),
    );
  }

  Widget switchFor(
    bool state,
    PeerCommand on,
    PeerCommand off, {
    bool enabled = true,
  }) => Switch(
    value: state,
    onChanged: !enabled || widget.busy
        ? null
        : (v) => widget.onCommand(v ? on : off),
  );
  Widget local() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading('本机'),
      group([
        line(
          control ? Icons.tv : Icons.cast,
          control ? '允许其他设备遥控' : '开启局域网同步',
          control ? '接收同一网络内的遥控请求' : '让同一网络内的设备发现本机',
          end: switchFor(widget.local, PeerCommand.enable, PeerCommand.disable),
        ),
        if (widget.local)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(child: Text('本机配对码')),
                    TextButton(
                      onPressed: widget.code == null
                          ? null
                          : () => setState(() => reveal = !reveal),
                      child: Text(reveal ? '收起' : '显示'),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        reveal ? widget.code ?? '等待生成' : '••• •••',
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 3,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '显示配对二维码',
                      onPressed: send(PeerCommand.showCode),
                      icon: const Icon(Icons.qr_code),
                    ),
                  ],
                ),
                Text(
                  '配对前，请先核对对方的设备名称。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        if (control)
          line(
            Icons.picture_in_picture_alt,
            '允许接收屏幕镜像',
            widget.local ? '收到请求后单独确认' : '先允许其他设备遥控',
            end: switchFor(
              widget.local && widget.mirror,
              PeerCommand.enableMirror,
              PeerCommand.disableMirror,
              enabled: widget.local,
            ),
            disabled: !widget.local,
          )
        else
          line(
            Icons.lock_outline,
            '同步平台登录状态',
            '仅在信任的设备间使用',
            end: switchFor(
              widget.accounts,
              PeerCommand.requestAccounts,
              PeerCommand.omitAccounts,
            ),
          ),
      ]),
    ],
  );
  void submit() {
    final target = address.text.trim(), pin = digits.text;
    if (widget.busy) return;
    if (target.isEmpty || pin.length != 6) {
      setState(() => message = '输入设备地址和六位配对码。');
      return;
    }
    digits.clear();
    setState(() => message = null);
    widget.onManual(target, pin);
  }

  Widget form() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading('手动连接'),
      group([
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(child: AstraText('设备地址')),
                  TextButton(
                    onPressed: () {
                      digits.clear();
                      setState(() {
                        manual = false;
                        message = null;
                      });
                    },
                    child: const AstraText('收起'),
                  ),
                ],
              ),
              TextField(
                controller: address,
                keyboardType: TextInputType.url,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => codeFocus.requestFocus(),
                decoration: const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                  hintText: '输入对方的地址与端口',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: digits,
                focusNode: codeFocus,
                keyboardType: TextInputType.number,
                obscureText: true,
                enableSuggestions: false,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                onSubmitted: (_) => submit(),
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  hintText: '输入六位配对码',
                  errorText: message,
                ),
              ),
              const SizedBox(height: 6),
              FilledButton(
                onPressed: widget.busy ? null : submit,
                child: const Text('下一步'),
              ),
            ],
          ),
        ),
      ]),
    ],
  );
  Widget peers() {
    if (manual && !paired) return form();
    final String label = paired
        ? '已连接'
        : error
        ? '连接已断开'
        : '同一局域网';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading(
          error
              ? '上次连接'
              : paired
              ? '当前设备'
              : '附近设备',
        ),
        group([
          line(
            Icons.tv,
            widget.device,
            label,
            end: paired
                ? TextButton(
                    onPressed: send(PeerCommand.disconnect),
                    child: const Text('断开'),
                  )
                : error
                ? const SizedBox.shrink()
                : FilledButton.tonal(
                    onPressed: widget.available ? send(PeerCommand.pair) : null,
                    child: Text(control ? '配对' : '连接'),
                  ),
          ),
          if (error)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('请检查两台设备是否在同一局域网。'),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: send(PeerCommand.change),
                        child: const Text('更换设备'),
                      ),
                      FilledButton(
                        onPressed: send(PeerCommand.retry),
                        child: const AstraText('重新连接'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else if (!paired && widget.other != null)
            line(
              Icons.computer,
              widget.other!,
              '离线',
              end: const Text('暂不可用'),
              disabled: true,
            ),
          if (paired && !control)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonal(
                          onPressed: send(
                            PeerCommand.receivePreview,
                            requireLink: true,
                          ),
                          child: const AstraText('接收配置'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: FilledButton(
                          onPressed: send(
                            PeerCommand.selectForSending,
                            requireLink: true,
                          ),
                          child: const AstraText('发送配置'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '接收前可预览变化，发送前可选择内容。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          if (paired && control)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  if (widget.art != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: Image(
                        image: widget.art!,
                        width: 78,
                        height: 49,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.program ?? '未在播放',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (widget.program != null)
                          Text(
                            widget.paused ? '已暂停' : '正在播放',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  if (widget.program != null)
                    IconButton(
                      tooltip: widget.paused ? '播放' : '暂停',
                      onPressed: send(
                        widget.paused ? PeerCommand.play : PeerCommand.pause,
                        requireLink: true,
                      ),
                      icon: Icon(
                        widget.paused ? Icons.play_arrow : Icons.pause,
                      ),
                    ),
                ],
              ),
            ),
        ]),
        if (paired && !control)
          line(
            Icons.swap_horiz,
            '更换设备',
            '先断开当前连接',
            action: send(PeerCommand.change),
          ),
        if (paired && control) ...[
          heading('发送到电视'),
          group([
            line(
              Icons.link,
              '推送链接或文字',
              '',
              action: send(PeerCommand.push, requireLink: true),
            ),
            line(
              Icons.cast,
              '共享本机屏幕',
              '共享前需单独确认',
              action: send(PeerCommand.share, requireLink: true),
            ),
          ]),
        ],
        if (!paired) ...[
          heading('其他连接方式'),
          group([
            if (widget.canScan)
              line(
                Icons.qr_code_scanner,
                '扫码连接',
                '扫描对方的配对二维码',
                action: send(PeerCommand.scan),
              ),
            line(
              Icons.link,
              '手动填入地址',
              '输入对方设备提供的地址',
              action: () => setState(() => manual = true),
            ),
            if (control)
              line(
                Icons.settings_outlined,
                '屏幕共享提示',
                '管理接收时的提醒方式',
                action: send(PeerCommand.hint),
              ),
          ]),
        ],
      ],
    );
  }

  Widget controller() {
    Widget key(
      PeerCommand action,
      IconData icon,
      String label, {
      bool enabled = true,
    }) => IconButton(
      tooltip: label,
      onPressed: enabled ? send(action, requireLink: true) : null,
      icon: Icon(icon),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('遥控器'),
        group([
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                Container(
                  width: 194,
                  height: 194,
                  decoration: BoxDecoration(
                    color: color.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      key(PeerCommand.up, Icons.expand_less, '向上'),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          key(PeerCommand.left, Icons.chevron_left, '向左'),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              shape: const CircleBorder(),
                              padding: EdgeInsets.zero,
                              minimumSize: const Size.square(56),
                            ),
                            onPressed: send(
                              PeerCommand.confirm,
                              requireLink: true,
                            ),
                            child: const AstraText('确定'),
                          ),
                          key(PeerCommand.right, Icons.chevron_right, '向右'),
                        ],
                      ),
                      key(PeerCommand.down, Icons.expand_more, '向下'),
                    ],
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    key(PeerCommand.back, Icons.undo, '返回上一级'),
                    key(PeerCommand.home, Icons.home_outlined, '回到首页'),
                    key(PeerCommand.menu, Icons.menu, '菜单'),
                  ],
                ),
                Row(
                  children: [
                    key(
                      PeerCommand.volumeDown,
                      Icons.remove,
                      '减小音量',
                      enabled: widget.volume > 0,
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const Expanded(child: Text('电视音量')),
                              Text(widget.volume.toString() + '%'),
                            ],
                          ),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: widget.volume.clamp(0, 100) / 100,
                          ),
                        ],
                      ),
                    ),
                    key(
                      PeerCommand.volumeUp,
                      Icons.add,
                      '增大音量',
                      enabled: widget.volume < 100,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          IconButton(
            tooltip: '返回',
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_back),
          ),
          Expanded(
            child: Text(
              control ? '播放遥控' : '局域网设备同步',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          if (paired)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: AstraText('已连接', style: TextStyle(color: color.primary)),
            )
          else if (!error)
            IconButton(
              tooltip: '刷新附近设备',
              onPressed: send(PeerCommand.refresh),
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      if (widget.busy) const LinearProgressIndicator(),
      Expanded(
        child: LayoutBuilder(
          builder: (_, c) {
            final wide = c.maxWidth >= 660;
            final first = paired && control ? peers() : local(),
                second = paired && control ? controller() : peers();
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(13, 0, 13, 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1010),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: first),
                            const SizedBox(width: 18),
                            Expanded(child: second),
                          ],
                        )
                      : Column(
                          children: error || paired && !control
                              ? [second, first]
                              : [first, second],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}

/// The host supplies an incoming texture or null while waiting for the first frame.
class IncomingMirror extends StatefulWidget {
  const IncomingMirror({
    super.key,
    required this.source,
    required this.onStop,
    this.frame,
  });
  final String source;
  final Future<void> Function() onStop;
  final Widget? frame;
  @override
  State<IncomingMirror> createState() => _IncomingMirrorState();
}

class _IncomingMirrorState extends State<IncomingMirror> {
  bool busy = false, expanded = false;
  Future<void> stop() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('停止接收镜像？'),
          content: const Text('停止后返回之前的页面。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(c).pop(false),
              child: const AstraText('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('停止接收'),
            ),
          ],
        ),
      );
      if (mounted && yes == true) await widget.onStop();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (p, _) {
      if (!p) stop();
    },
    child: ColoredBox(
      color: const Color(0xff080a0e),
      child: Column(
        children: [
          ColoredBox(
            color: const Color(0xff131720),
            child: Row(
              children: [
                IconButton(
                  tooltip: '返回',
                  onPressed: stop,
                  color: Colors.white,
                  icon: const Icon(Icons.arrow_back),
                ),
                const Expanded(
                  child: Text(
                    '接收屏幕镜像',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: busy ? null : stop,
                  child: const Text(
                    '停止接收',
                    style: TextStyle(color: Color(0xffffd1cf)),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SizedBox.expand(
              child:
                  widget.frame ??
                  const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AstraActivity(),
                        SizedBox(height: 14),
                        AstraText(
                          '正在连接镜像画面…',
                          style: TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
            ),
          ),
          ColoredBox(
            color: const Color(0xff131720),
            child: Row(
              children: [
                const SizedBox(width: 14),
                const Icon(Icons.cast, color: Colors.white, size: 19),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.source +
                            (widget.frame == null ? ' · 连接中' : ' · 正在接收'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white),
                      ),
                      if (!expanded)
                        const Text(
                          '结束后返回之前的页面。',
                          style: TextStyle(
                            color: Color(0xffcad3de),
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: expanded ? '还原画面' : '放大画面',
                  onPressed: () => setState(() => expanded = !expanded),
                  icon: Icon(
                    expanded ? Icons.fullscreen_exit : Icons.fullscreen,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
