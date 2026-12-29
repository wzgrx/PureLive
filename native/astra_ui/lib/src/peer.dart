import 'media_icons.dart';
import 'remote_pad.dart';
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
          control ? Icons.tv : AstraIcons.cast,
          control ? '允许其他设备遥控' : '允许本机接收连接',
          control ? '接收同一网络内的遥控请求' : '仅限可信局域网。每次请求都需确认，十分钟后自动关闭。',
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
            widget.local && widget.mirror?AstraIcons.shareScreenActive:AstraIcons.shareScreen,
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
            '不传输登录信息',
            '本地互动记录需要单独选择。',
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
                child: const AstraText('下一步'),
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
                    child: const AstraText('断开'),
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
                        widget.paused ? AstraIcons.play : AstraIcons.playActive,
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
              AstraIcons.shareScreen,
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
                AstraIcons.prefs,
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
                AstraRemotePad(commands:const {'up','down','left','right','ok','back','home','menu'},
                    busy:widget.busy,send:(id){
                  final kind=id=='ok'?PeerCommand.confirm:PeerCommand.values.byName(id);
                  send(kind,requireLink:true)?.call();
                }),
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
              icon: const Icon(AstraIcons.refresh),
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

/// The host supplies the approved video texture. Controls never capture the
/// surrounding widget tree. The confirmation lives in the route so a remote
/// disconnect also removes it, even during encoder shutdown.
class IncomingMirror extends StatefulWidget {
  const IncomingMirror({
    super.key,
    required this.source,
    required this.onStop,
    this.frame,
    this.ready = true,
    this.localTools = false,
    this.takingSnapshot = false,
    this.snapshotLabel = '镜像截图',
    this.onSnapshot,
    this.onMovie,
    this.movieLabel,
    this.elapsedLabel,
    this.saving = false,
    this.note = '',
  });
  final String source, note, snapshotLabel;
  final Future<void> Function() onStop;
  final Widget? frame;
  final bool ready, localTools, saving, takingSnapshot;
  final VoidCallback? onSnapshot, onMovie;
  final String? movieLabel, elapsedLabel;
  @override
  State<IncomingMirror> createState() => _IncomingMirrorState();
}

class _IncomingMirrorState extends State<IncomingMirror> {
  bool confirming = false, expanded = false, closing = false;
  void _confirm() {
    if (!closing) setState(() => confirming = !confirming);
  }

  Future<void> _finish() async {
    if (closing) return;
    setState(() => closing = true);
    try {
      await widget.onStop();
    } finally {
      if (mounted) setState(() => closing = confirming = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _confirm();
    },
    child: ColoredBox(
      color: const Color(0xff080a0e),
      child: LayoutBuilder(builder: (context, box) {
        final tight = box.maxWidth < 550 || MediaQuery.textScalerOf(context).scale(14) > 19;
        final small = box.maxHeight < 360;
        final record = widget.movieLabel;
        final ready = widget.ready && widget.frame != null;
        final description = widget.note.isNotEmpty ? widget.note : widget.localTools
            ? '无声录像保存至录制中心，单段最多 10 分钟或约 128 MiB'
            : '结束后返回之前的页面。';
        const ink = Colors.white, alert = Color(0xffffa3a4);
        Widget action(IconData icon, String caption, VoidCallback? run,
            {bool stop = false, bool hot = false}) {
          final label = ClientWords.of(context, caption);
          final color = stop || hot ? alert : ink;
          // Reserve the device name or timer before sizing localized actions.
          // Long labels fall back to a named icon instead of clipping the clock.
          bool fitsLabel() {
            if (tight || !stop && box.maxWidth < 850) return false;
            final budget = stop && box.maxWidth < 850
                ? box.maxWidth - 360
                : (box.maxWidth - 240) / 3;
            final metrics = TextPainter(
              text: TextSpan(text: label, style: Theme.of(context).textTheme.labelLarge),
              maxLines: 1, textScaler: MediaQuery.textScalerOf(context),
              textDirection: Directionality.of(context),
            )..layout();
            final fits = metrics.width + 78 <= budget;
            metrics.dispose();
            return fits;
          }
          if (!fitsLabel()) {
            return IconButton(
              tooltip: label, autofocus: stop, onPressed: run,
              icon: Icon(icon), color: color, disabledColor: Colors.white38,
            );
          }
          return TextButton.icon(
            autofocus: stop, onPressed: run, icon: Icon(icon), label: Text(label),
            style: TextButton.styleFrom(foregroundColor: color,
              disabledForegroundColor: Colors.white38, minimumSize: const Size(44, 48)),
          );
        }
        final expandButton = IconButton(
          tooltip: ClientWords.of(context, expanded ? '还原画面' : '放大画面'),
          onPressed: () => setState(() => expanded = !expanded),
          icon: Icon(expanded ? AstraIcons.fullActive : AstraIcons.full, color: ink),
        );
        final title = record ?? (tight ? widget.source : ClientWords.of(context,'接收屏幕镜像'));
        final display = tight && record != null ? widget.elapsedLabel ?? title : title;
        final stopMessage = record == null
            ? '停止后返回之前的页面。'
            : '本段无声录像将结束并尝试保存至录制中心。';
        return Stack(fit: StackFit.expand, children: [
          ExcludeFocus(excluding: confirming, child: ExcludeSemantics(excluding: confirming,
            child: Column(children: [
              Material(color: const Color(0xff131720), child: Row(children: [
                if (box.maxWidth >= 335)
                  IconButton(tooltip: ClientWords.of(context,'返回'), onPressed: _confirm,
                      color: ink, icon: const Icon(Icons.arrow_back))
                else const SizedBox(width: 8),
                Expanded(child: Text(display, semanticsLabel: title, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: record == null ? ink : alert,
                        fontSize: tight || record != null ? 14 : 17, fontWeight: FontWeight.w600))),
                if (widget.localTools) ...[
                  action(widget.takingSnapshot ? AstraIcons.snapshotActive : AstraIcons.snapshot,
                      widget.snapshotLabel, ready && !widget.takingSnapshot ? widget.onSnapshot : null),
                  action(record == null ? AstraIcons.rec : AstraIcons.recActive,
                      record == null ? '镜像录像' : widget.saving ? '正在保存' : '停止并保存',
                      widget.saving ? null : widget.onMovie, hot: record != null),
                ],
                // The adjacent recording toggle already uses a stop-in-circle.
                action(Icons.close_rounded, '停止接收', _confirm, stop: true),
              ])),
              Expanded(child: Stack(fit: StackFit.expand, children: [
                if (widget.frame != null) widget.frame!,
                if (expanded)
                  PositionedDirectional(bottom: 8, end: 12,
                    child: Material(color: Colors.black54, shape: const CircleBorder(), child: expandButton)),
                if (expanded && widget.note.isNotEmpty)
                  PositionedDirectional(bottom: 12, start: 12, end: 70,
                    child: Semantics(liveRegion: true, child: ColoredBox(color: Colors.black54,
                      child: Padding(padding: const EdgeInsets.all(8), child: AstraText(widget.note,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ink)))))),
                if (!ready) const Center(child: SingleChildScrollView(child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AstraActivity(),
                    SizedBox(height: 12),
                    AstraText('正在连接镜像画面…', style: TextStyle(color: ink)),
                  ],
                ))),
              ])),
              if (!expanded) Material(color: const Color(0xff131720), child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 14),
                child: Row(children: [
                  if (!tight) ...[
                    const Icon(AstraIcons.shareScreenActive, color: ink, size: 19),
                    const SizedBox(width: 12),
                  ],
                  Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (!small)
                        Text(widget.source + ' · ' + ClientWords.of(context,ready ? '正在接收' : '正在连接'),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: ink)),
                      Semantics(liveRegion: widget.note.isNotEmpty, child: Text(
                            ClientWords.of(context, description).replaceAll(' MiB', '\u00a0MiB'),
                            maxLines: small ? 1 : 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xffcad3de), fontSize: 13))),
                    ]))),
                  expandButton,
                ]),
              )),
            ]),
          )),
          if (confirming) ...[
            ModalBarrier(color: Colors.black54, onDismiss: _confirm,
              semanticsLabel: ClientWords.of(context, '取消')),
            Center(child: AlertDialog(
              scrollable: true,
              title: const AstraText('停止接收镜像？'),
              content: AstraText(stopMessage),
              actions: [
                TextButton(autofocus: true, onPressed: closing ? null : _confirm,
                    child: const AstraText('取消')),
                TextButton(onPressed: closing ? null : _finish, child: const AstraText('停止接收')),
              ],
            )),
          ],
        ]);
      }),
    ),
  );
}
