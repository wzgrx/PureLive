import 'media_icons.dart';
import 'record_selection.dart';
import 'live_room.dart' show LocalMessageVisibility, canSubmitLocalMessage;
import 'words.dart';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'home.dart';
import 'utilities_index.dart';

typedef _Data = Map<String, dynamic>;
final _catalog = jsonDecode(utilitiesData) as _Data;
const _destinations = [
  'route.Favorite',
  'route.Popular',
  'route.Areas',
  'route.RecordPage',
  'route.Search',
  'route.History',
  'route.Settings',
];
const _symbols = {
  'flashlight': Icons.flashlight_on_outlined,
  'camera_switch': Icons.cameraswitch_outlined,
  'refresh': AstraIcons.refresh,
  'folder_video': Icons.video_library_outlined,
  'settings_3': AstraIcons.prefs,
  'restart': Icons.restart_alt,
  'add': Icons.add,
  'file_copy': Icons.copy_outlined,
  'share': Icons.share_outlined,
  'delete_bin': Icons.delete_outline,
  'database_2': Icons.storage,
  'time': Icons.schedule,
  'upload_2': Icons.cloud_upload_outlined,
  'folder': Icons.folder_outlined,
  'file_list_3': Icons.article_outlined,
  'global': Icons.language,
  'history': AstraIcons.recent,
  'download_2': Icons.download_outlined,
  'film': AstraIcons.quality,
  'chat_3': Icons.chat_bubble_outline,
  'gift': Icons.card_giftcard,
  'fire': AstraIcons.hot,
  'user': Icons.person_outline,
  'account_box': Icons.badge_outlined,
  'heart_3': AstraIcons.heart,
  'record_circle': AstraIcons.record,
  'palette': Icons.palette_outlined,
  'apps_2': AstraIcons.area,
  'information': Icons.info_outline,
};
IconData _glyph(String key) => _symbols[key] ?? Icons.chevron_right;
String _field(String key, int i) => _catalog[key][i];

Future<void> previewLogDetail(BuildContext context,int index,{bool tv=false}) async {
  final demo=_catalog['faults'][index] as _Data;
  final fields=(demo['detail'] as String).split(' ');
  await showDialog<void>(context:context,builder:(dialog)=>AlertDialog(
    scrollable:true,
    title:Text(demo['title'] as String,style:TextStyle(fontSize:tv?24:19)),
    content:Text('Studio · 日志示例\n\n'+fields.join('\n'),
        style:TextStyle(fontSize:tv?20:15,height:1.5)),
    actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(dialog),child:const AstraText('返回'))],
  ));
}

/// Utility and player component previews. The host owns I/O and navigation.
/// A preview never reads the camera, removes a file, or sends a public message.
class WorkspacePanel extends StatefulWidget {
  const WorkspacePanel({
    super.key,
    required this.target,
    required this.profile,
    this.stage = 'main',
    required this.onBack,
    required this.onOpen,
    this.onChanged,
    this.initial = const {},
    this.image,
    this.avatar,
    this.titles = const [],
    this.hosts = const [],
    this.viewfinder,
  });
  final String target, profile, stage;
  final VoidCallback onBack;
  final ValueChanged<String> onOpen;
  final void Function(String, Object?)? onChanged;
  final Map<String, Object?> initial;
  final ImageProvider Function(int)? image, avatar;
  final Widget? viewfinder;
  final List<String> titles, hosts;
  @override
  State<WorkspacePanel> createState() => _WorkspacePanelState();
}

class _WorkspacePanelState extends State<WorkspacePanel> {
  String get kind => widget.target.split('.').last;
  bool get tv => const {'tv', 'fire', 'tvwide'}.contains(widget.profile);
  bool get recording => kind == 'Recorder' || kind == 'RecordPage';
  bool get home => kind == 'RecordPage' || kind == 'nav';
  ColorScheme get palette => Theme.of(context).colorScheme;
  _Data get spec => _catalog['pages'][widget.target];
  List get groups => spec['groups'];
  Iterable<_Data> get items =>
      groups.expand((g) => (g['rows'] as List).cast<_Data>());
  final fields = <String, dynamic>{};
  final targetKey = GlobalKey();
  final scroll = ScrollController();
  final draft = TextEditingController();
  final messages = <String>[];
  final tasks = <int, int>{};
  final removed = <int>{};
  // The saved-file board models one recoverable TS take, without running
  // a converter or writing files in the Studio preview.
  int _exportEpoch=0;
  int _exportStep=0;
  Future<void> _retryExport() async {
    if (_exportStep!=0) return;
    final ticket=++_exportEpoch;
    for (final state in [1,2,3]) {
      if (!mounted || ticket!=_exportEpoch) return;
      setState(() => _exportStep=state);
      if (state!=3) await Future<void>.delayed(const Duration(milliseconds:750));
    }
  }
  final tags = <String>[];
  final tagCount = <String, int>{};
  String? pin;
  int filter = 0, tab = 0;
  bool more = false,
      cleared = false,
      torch = false,
      front = false,
      paused = false;
  bool get empty =>
      widget.stage == 'empty' || kind == 'RecordPage' && widget.stage == 'main';
  int get anchor => int.tryParse(widget.stage.replaceFirst('scroll', '')) ?? 0;
  int get part => kind == 'RecordSettings' ? anchor * 2 : anchor;
  @override
  void initState() {
    super.initState();
    initialize();
  }

  @override
  void didUpdateWidget(covariant WorkspacePanel old) {
    super.didUpdateWidget(old);
    if (old.target != widget.target ||
        old.stage != widget.stage ||
        old.profile != widget.profile)
      initialize();
  }

  void initialize() {
    fields
      ..clear()
      ..addAll({
        for (final item in items) item['id'] as String: item['initial'],
      })
      ..addAll(widget.initial);
    tab = widget.stage == 'files' ? 1 : 0;
    filter = 0;
    cleared = more = front = torch = paused = false;
    tasks.clear();
    removed.clear();
    _exportEpoch++;
    _exportStep=0;
    messages.clear();
    draft.clear();
    tags
      ..clear()
      ..addAll((_catalog['tags'] as List).cast<String>());
    tagCount
      ..clear()
      ..addAll({for (final e in tags.indexed) e.$2: 18 - e.$1});
    pin = tags.first;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = targetKey.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(target, alignment: .02);
      } else if (kind == 'SettingsTags' && anchor > 0 && scroll.hasClients) {
        scroll.jumpTo(
          (anchor * 204.0).clamp(0.0, scroll.position.maxScrollExtent),
        );
      } else if (scroll.hasClients) {
        scroll.jumpTo(0);
      }
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    draft.dispose();
    super.dispose();
  }

  void put(String id, Object? value) {
    setState(() => fields[id] = value);
    widget.onChanged?.call(id, value);
  }

  void inform(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  void open(String id) => widget.onOpen(id);
  Future<bool> confirm(String title, String detail) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const AstraText('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const AstraText('确认'),
            ),
          ],
        ),
      ) ??
      false;
  Future<String?> editValue(
    String title,
    String initial, {
    bool url = false,
  }) async {
    String value = initial;
    return showDialog<String>(
      context: context,
      builder: (c) {
        final form = GlobalKey<FormState>();
        void save() {
          if (form.currentState?.validate() == true)
            Navigator.pop(c, value.trim());
        }

        return AlertDialog(
          title: Text(title),
          content: Form(
            key: form,
            child: TextFormField(
              initialValue: value,
              autofocus: true,
              maxLength: url ? 2048 : 40,
              onFieldSubmitted: (_) => save(),
              onChanged: (t) => value = t,
              validator: (t) {
                final text = t?.trim() ?? '';
                if (text.isEmpty) return '请输入内容';
                if (url) {
                  final uri = Uri.tryParse(text);
                  if (uri == null ||
                      !{'https', 'http'}.contains(uri.scheme) ||
                      uri.host.isEmpty ||
                      uri.userInfo.isNotEmpty)
                    return '请核对网址';
                }
                return null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const AstraText('取消'),
            ),
            FilledButton(onPressed: save, child: const AstraText('确定')),
          ],
        );
      },
    );
  }

  _Data? blocked(_Data row) {
    if (kind=='RecordSettings' && row['id']=='backoff' &&
        fields['poll']!=true && fields['reconnect']!=true) {
      return items.firstWhere((r)=>r['id']=='reconnect');
    }
    final need = row['needs'];
    if (need == '') return null;
    final parent = items.firstWhere((r) => r['id'] == need);
    return blocked(parent) ?? (fields[need] == true ? null : parent);
  }

  String _recordValue(String key,String raw) {
    if (kind!='RecordSettings') return raw;
    final amount=int.tryParse(raw.split(' ').first);
    if (amount==null) return ClientWords.of(context,raw);
    return switch (key) {
      'tasks'=>ClientWords.of(context,'{count} 路',args:{'count':amount}),
      'segment'||'max'=>ClientWords.of(context,'{minutes} 分钟',args:{'minutes':amount}),
      'timeout'||'delay'||'interval'=>ClientWords.of(context,'{seconds} 秒',args:{'seconds':amount}),
      _=>raw,
    };
  }

  Future<void> invoke(String id) async {
    if(kind=='VersionPage') {
      const pages={'source':'ui.system.download-source','package':'ui.system.download-source',
        'history':'route.VersionHistory','release':'ui.system.release','updateFolder':'ui.system.download-dir'};
      final target=pages[id];
      if(target!=null){open(target);return;}
      if(id=='copy'||id=='external'){inform('本地演示不更改剪贴板，不打开浏览器。');return;}
    }
    switch (id) {
      case 'oldClips':
        await previewOlderRecordings(context);
        return;
      case 'torch':
        setState(() => torch = !torch);
        widget.onChanged?.call(id, torch);
        return;
      case 'camera':
        setState(() {
          front = !front;
          torch = false;
        });
        widget.onChanged?.call(id, front);
        return;
      case 'manual':
        final url = await editValue('手动输入地址', '', url: true);
        if (url != null && mounted && await confirm('确认打开网址', url) && mounted)
          widget.onChanged?.call('url', url);
        return;
      case 'reset':
        if (await confirm('恢复录制默认值', '现有任务与录制文件会保留。') && mounted) {
          setState(() {
            for (final x in items) {
              fields[x['id']] = x['initial'];
            }
          });
          widget.onChanged?.call('reset', Map.of(fields));
        }
        return;
      case 'clear':
        if (await confirm(
              kind == 'Logs' ? '清空日志' : '清空录制文件目录',
              kind == 'Logs' ? '确认清空当前日志？' : '清空后无法找回文件，是否继续？',
            ) &&
            mounted) {
          if (kind == 'Logs') setState(() => cleared = true);
          open(widget.target + '.clear');
        }
        return;
      case 'folder':
        if (recording) {
          setState(() => tab = 1);
          return;
        }
        break;
      case 'settings':
        open('route.RecordSettings');
        return;
      case 'check':
        setState(() => more = true);
        if(kind!='VersionPage')open('route.VersionPage.check');
        return;
      case 'add':
        await editTag();
        return;
      case 'playlist':
        open('ui.iptv.origin');
        return;
      case 'favorites':
      case 'areas':
      case 'hot':
      case 'records':
        open(
          _destinations[['favorites', 'hot', 'areas', 'records'].indexOf(id)],
        );
        return;
      case 'save':
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('已保存偏好'),
            action: SnackBarAction(
              label: '撤销',
              onPressed: () => put('save', false),
            ),
          ),
        );
        put('save', true);
        return;
    }
    final x = items.where((x) => x['id'] == id).firstOrNull;
    if (x == null) {
      open(widget.target + '.' + id);
      return;
    }
    final lock = blocked(x);
    if (lock != null) {
      inform('先开启「' + lock['title'] + '」');
      return;
    }
    final String title = x['title'];
    switch (x['kind']) {
      case 'toggle':
        put(id, fields[id] != true);
      case 'pick':
        final options=(x['options'] as List).cast<String>().toList();
        if (kind=='RecordSettings' && id!='recQuality') {
          int number(String value)=>int.tryParse(value.split(' ').first)??0;
          options.sort((a,b)=>number(a).compareTo(number(b)));
        }
        final next = await showDialog<String>(
          context: context,
          builder: (c) => SimpleDialog(
            title: Text(ClientWords.of(context,title)),
            children: [
              for (final value in options)
                ListTile(
                  title: Text(_recordValue(id,value)),
                  selected: fields[id] == value,
                  trailing: fields[id] == value
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(c, value),
                ),
            ],
          ),
        );
        if (next != null && mounted) put(id, next);
      case 'edit':
        final text = await editValue(title, fields[id] ?? x['detail']);
        if (text != null && mounted) put(id, text);
      default:
        open(widget.target + '.' + id);
    }
  }

  Widget mark(int index, Widget child) => index == part && anchor > 0
      ? Container(
          key: targetKey,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.primary, width: 2),
          ),
          child: child,
        )
      : child;
  Widget heading(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 16, 8, 7),
    child: Text(
      title,
      style: TextStyle(
        fontWeight: FontWeight.w600,
        color: palette.primary,
        fontSize: tv ? 18 : 14,
      ),
    ),
  );
  Widget block(List<Widget> children) => Material(
    color: palette.surfaceContainerLow,
    borderRadius: BorderRadius.circular(16),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
  Widget row(_Data x) {
    final String id = x['id'], title = ClientWords.of(context,x['title']), type = x['kind'];
    final lock = blocked(x);
    final bool active = lock == null;
    final String sub = active
        ? (type == 'edit' ? fields[id] ?? x['detail'] : ClientWords.of(context,x['detail']))
        : '先开启「' + lock['title'] + '」';
    final icon = Icon(
      _glyph(x['icon']),
      size: 21,
      color: type == 'danger' ? palette.error : palette.onSurfaceVariant,
    );
    if (type == 'primary')
      return Padding(
        padding: const EdgeInsets.all(8),
        child: FilledButton.icon(
          onPressed: () => invoke(id),
          icon: Icon(_glyph(x['icon'])),
          label: Text(title),
        ),
      );
    final value = fields[id];
    final shown = id == 'line' && fields['details'] == true
        ? '$value · HLS'
        : '$value';
    final close = type == 'toggle'
        ? Switch(
            value: value == true,
            onChanged: active ? (b) => put(id, b) : null,
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (type == 'pick')
                Flexible(
                  child: Text(
                    _recordValue(id,shown),
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: active ? palette.primary : palette.outline,
                    ),
                  ),
                ),
              Icon(
                type == 'pick'
                    ? Icons.keyboard_arrow_down
                    : Icons.chevron_right,
                size: 19,
                color: palette.onSurfaceVariant,
              ),
            ],
          );
    final control=InkWell(
      key: ValueKey('u-$id'),
      autofocus: tv && items.first == x,
      onTap: () => invoke(id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        child: Row(
          children: [
            icon,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: tv ? 18 : 16,
                      color: type == 'danger' ? palette.error : null,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      style: TextStyle(
                        fontSize: 13,
                        color: active
                            ? palette.onSurfaceVariant
                            : palette.primary,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width < 380 ? 92 : 148,
              ),
              child: close,
            ),
          ],
        ),
      ),
    );
    if (tv || kind!='RecordSettings' || id!='tasks') return control;
    final n=int.tryParse(shown.split(' ').first)??3;
    Widget adjust(int step) {
      final next=n+step;
      return IconButton(icon:Icon(step<0?Icons.remove:Icons.add),tooltip:title+(step<0?' −1':' +1'),
          onPressed:next<1 || next>10?null:()=>put(id,next.toString()+' 路'));
    }
    final stepper=Row(mainAxisSize:MainAxisSize.min,children:[adjust(-1),Text(n.toString()),adjust(1)]);
    return LayoutBuilder(builder:(ctx,box)=>box.maxWidth<300+MediaQuery.textScalerOf(ctx).scale(48)
        ?Column(children:[control,stepper]):Row(children:[Expanded(child:control),stepper]));
  }

  List<Widget> sections() => [
    for (final (i, g) in groups.indexed)
      mark(
        i,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading(g['title']),
            block([
              for (final (j, x) in (g['rows'] as List).indexed)
                if (kind == 'WebDavPage' && i == 1 && j == 5)
                  mark(2, row(x))
                else
                  row(x),
            ]),
          ],
        ),
      ),
  ];
  Widget card(IconData icon, String title, String note, {Widget? end}) =>
      Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          color: palette.secondaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(icon, color: palette.onSecondaryContainer, size: 26),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.onSecondaryContainer,
                      fontSize: tv ? 21 : 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    note,
                    style: TextStyle(color: palette.onSecondaryContainer),
                  ),
                ],
              ),
            ),
            ?end,
          ],
        ),
      );
  Widget strip(List<String> texts, int selected, ValueChanged<int> onTap) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (i, t) in texts.indexed)
              Padding(
                padding: const EdgeInsets.only(right: 7),
                child: ChoiceChip(
                  autofocus: tv && i == 0 && groups.isEmpty,
                  label: Text(t),
                  showCheckmark: false,
                  selected: selected == i,
                  onSelected: (_) => onTap(i),
                ),
              ),
          ],
        ),
      );
  Widget blank(
    IconData icon,
    String title,
    String note,
    String action,
    VoidCallback tap,
  ) => Padding(
    padding: recording && MediaQuery.sizeOf(context).height <= 480
        ? const EdgeInsets.symmetric(vertical: 8)
        : const EdgeInsets.fromLTRB(10, 46, 10, 28),
    child: Column(
      children: [
        if (!recording || MediaQuery.sizeOf(context).height > 480)
          Icon(icon, size: 52, color: palette.primary),
        const SizedBox(height: 14),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        Text(note, textAlign: TextAlign.center),
        const SizedBox(height: 22),
        FilledButton(onPressed: tap, child: Text(action)),
      ],
    ),
  );
  Widget scrollBody(List<Widget> children, {double width = 838}) => Expanded(
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: SingleChildScrollView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(14, 7, 14, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ),
  );

  Widget cover(int i, {double width = 62, double height = 50}) => ClipRRect(
    borderRadius: BorderRadius.circular(9),
    child: SizedBox(
      width: width,
      height: height,
      child: widget.image == null
          ? const ColoredBox(color: Color(0xff23304b))
          : Image(image: widget.image!(i), fit: BoxFit.cover),
    ),
  );
  Widget avatar(int i) => CircleAvatar(
    radius: 16,
    backgroundImage: widget.avatar?.call(i),
    child: widget.avatar == null
        ? const Icon(Icons.person_outline, size: 18)
        : null,
  );
  String host(int i) =>
      widget.hosts.isEmpty ? '直播间 $i' : widget.hosts[i % widget.hosts.length];
  String title(int i) =>
      widget.titles.isEmpty ? '周末随行' : widget.titles[i % widget.titles.length];
  Widget scanner() {
    final landscape = MediaQuery.sizeOf(context).height < 480;
    return Expanded(
      child: LayoutBuilder(
        builder: (context, c) {
          final size = landscape
              ? (c.maxHeight * .82).clamp(88.0, c.maxWidth * .39)
              : (c.maxWidth * .71).clamp(
                  88.0,
                  (c.maxHeight * .54).clamp(99.0, 365.0),
                );
          Widget lens = SizedBox.square(
            dimension: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child:
                      widget.viewfinder ??
                      const ColoredBox(
                        color: Color(0xff0e1420),
                        child: Icon(
                          Icons.qr_code_scanner,
                          color: Colors.white24,
                          size: 44,
                        ),
                      ),
                ),
                for (int i = 0; i < 4; i++)
                  Align(
                    alignment: [
                      Alignment.topLeft,
                      Alignment.topRight,
                      Alignment.bottomRight,
                      Alignment.bottomLeft,
                    ][i],
                    child: RotatedBox(
                      quarterTurns: i,
                      child: Container(
                        width: size * .13,
                        height: size * .13,
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(width: 4, color: Color(0xffbdd6ff)),
                            left: BorderSide(
                              width: 4,
                              color: Color(0xffbdd6ff),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                FractionallySizedBox(
                  widthFactor: .82,
                  child: Container(height: 2, color: const Color(0xff87bcfe)),
                ),
              ],
            ),
          );
          final help = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '将二维码放入框内',
                style: TextStyle(
                  fontSize: 18,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                front
                    ? '前置镜头'
                    : torch
                    ? '照明已开启'
                    : '识别后请核对目标地址',
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 24),
              FilledButton.tonalIcon(
                onPressed: () => invoke('manual'),
                icon: const Icon(Icons.edit_outlined),
                label: const AstraText('手动输入地址'),
              ),
            ],
          );
          return Center(
            child: landscape
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [lens, help],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [lens, const SizedBox(height: 38), help],
                  ),
          );
        },
      ),
    );
  }

  int status(int i) => tasks[i] ?? i % 6;
  Future<void> job(int i) async {
    final s = status(i);
    if (tab == 1 || s == 3 || s == 5 || s == 4) {
      open(
        tab == 1
            ? 'play:$i'
            : s == 4
            ? 'directory:$i'
            : 'folder:$i',
      );
      return;
    }
    if (s != 0 && s != 6 && !await confirm(_field('ops', s), host(i))) return;
    if (!mounted) return;
    setState(() {
      if (s == 2) {
        tasks[i]=6;
        filter=0;
      } else {
        tasks[i] = s == 1 ? 3 : 1;
      }
    });
    widget.onChanged?.call('task:$i', s == 2 ? 'disable-auto' : status(i));
  }

  Widget tile(int i) {
    final j = status(i), files = tab == 1, bad = j == 0 || j == 4;
    final example=files && i==3;
    final kept=j==6;
    final description=kept?ClientWords.of(context,'开播自动录制已关闭，任务保留'):_field('notes',j);
    final stateLabel=kept?ClientWords.of(context,'已停止'):_field('states',j);
    void details() => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(host(i)),
        content: Text(
          title(i) + '\n' + stateLabel + ' · ' + description,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const AstraText('关闭'),
          ),
        ],
      ),
    );
    return block([
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 6),
        child: Column(
          children: [
            Row(
              children: [
                cover(i),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        host(i) + (example ? '.ts' : files ? '.mp4' : ''),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        files ? description : title(i),
                        style: TextStyle(
                          color: palette.onSurfaceVariant,
                          fontSize: 13,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '任务菜单',
                  onSelected: (s) async {
                    if (s == 'details') {
                      details();
                      return;
                    }
                    if (await confirm('移出列表', '保留已保存的文件。') && mounted) {
                      setState(() => removed.add(i));
                      widget.onChanged?.call('remove', i);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'details', child: Text('任务详情')),
                    PopupMenuItem(value: 'remove', child: Text('移出列表')),
                  ],
                ),
              ],
            ),
            if (!files)
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 6),
                child: Row(
                  children: [
                    Text(
                      stateLabel,
                      style: TextStyle(
                        color: bad ? palette.error : palette.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        description,
                        style: TextStyle(color: palette.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            if (!files && j==1)
              const Padding(padding:EdgeInsets.only(bottom:6),child:Text('已保存弹幕及互动 63 条')),
            if (example)
              Semantics(liveRegion:true,child:Row(children:[
                Expanded(child:AstraText(const [
                  'MP4 转封装未完成，已保留原片','等待转封装','正在转封装','已另存 MP4，原片保留',
                ][_exportStep],style:TextStyle(
                  color:_exportStep==0 ? palette.error : palette.onSurfaceVariant))),
                if (_exportStep==0) IconButton(onPressed:_retryExport,
                  tooltip:ClientWords.of(context,'重试转封装'),icon:const Icon(AstraIcons.refresh)),
              ])),
            if (files && i==9)
              const Padding(padding:EdgeInsets.only(bottom:6),
                child:AstraText('来自中断录制，尾部可能不完整')),
            if (files && (i==3 || i==5))
              Row(children:[
                Icon(AstraIcons.dan,size:19,color:palette.primary),
                const SizedBox(width:9),
                Expanded(child:Text(i==3?'弹幕 128 · 礼物 4 组 · 醒目留言 1':'旧版弹幕 · JSONL',
                    maxLines:3,overflow:TextOverflow.ellipsis,style:TextStyle(color:palette.onSurfaceVariant))),
                IconButton(tooltip:i==3?'导出弹幕 XML':'导出弹幕 JSONL',icon:const Icon(Icons.download_outlined),
                  onPressed:()=>inform('本地示例，未访问录制目录。')),
              ]),
            const Divider(),
            Row(
              children: [
                TextButton(
                  onPressed: details,
                  child: Text(bad ? '查看原因' : '查看详情'),
                ),
                const Spacer(),
                FilledButton.tonal(
                  onPressed: () => job(i),
                  child: Text(files ? '播放' : kept?ClientWords.of(context,'开始录制'):_field('ops',j)),
                ),
              ],
            ),
          ],
        ),
      ),
    ]);
  }

  List<Widget> records() {
    final rows = [
      if (!empty)
        for (int i = 0; i < 12; i++)
          if (!removed.contains(i)) i,
    ];
    final lanes = [
      rows,
      for (final set in [
        {1},
        {2},
        {3, 5},
        {0, 4},
      ])
        rows.where((i) => set.contains(status(i))).toList(),
    ];
    final visible = lanes[tab == 1 ? 3 : filter];
    void change(bool page, int index) {
      setState(() {
        if (page) {
          tab = index;
        } else {
          filter = index;
        }
      });
      if (scroll.hasClients) scroll.jumpTo(0);
    }

    final columns = MediaQuery.sizeOf(context).width >= 1200
        ? 3
        : MediaQuery.sizeOf(context).width >= 760
        ? 2
        : 1;
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: strip(['任务', '已保存文件'], tab, (i) => change(true, i)),
      ),
      if (tab == 0)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: strip(
            [
              for (final (i, k) in ['全部', '录制中', '待开播', '已保存', '异常'].indexed)
                k + ' ' + lanes[i].length.toString(),
            ],
            filter,
            (i) => change(false, i),
          ),
        ),
      scrollBody([
        if (tab==1)
          Align(alignment:Alignment.centerLeft,child:TextButton.icon(
            onPressed:()=>previewOlderRecordings(context),icon:const Icon(Icons.drive_file_move_outlined),
            label:const AstraText('导入旧版录制'))),
        if (visible.isEmpty)
          blank(
            Icons.video_library_outlined,
            tab == 0 ? '暂无录制任务' : '还没有已保存的文件',
            '从直播间打开录制，任务会出现在这里。',
            '去看直播',
            () => open('route.Popular'),
          ),
        for (int start = 0; start < visible.length; start += columns)
          mark(
            start ~/ columns,
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int j = 0; j < columns; j++) ...[
                    if (j > 0) const SizedBox(width: 12),
                    Expanded(
                      child: start + j < visible.length
                          ? tile(visible[start + j])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ], width: 1480),
    ];
  }

  Future<void> editTag([String? old]) async {
    final result = await editValue(old == null ? '添加标签' : '编辑标签', old ?? '');
    if (!mounted || result == null || old == result) return;
    if (tags.contains(result)) {
      inform('标签已存在');
      return;
    }
    setState(() {
      if (old == null) {
        tags.add(result);
        tagCount[result] = 0;
      } else {
        tags[tags.indexOf(old)] = result;
        tagCount[result] = tagCount.remove(old) ?? 0;
        if (pin == old) pin = result;
      }
    });
    widget.onChanged?.call('tags', List.of(tags));
  }

  void move(int from, int to) {
    if (from == to) return;
    setState(() => tags.insert(to, tags.removeAt(from)));
    widget.onChanged?.call('tags', List.of(tags));
  }

  Widget tagList() => ReorderableListView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    buildDefaultDragHandles: false,
    onReorderItem: move,
    itemCount: tags.length,
    itemBuilder: (context, i) {
      final name = tags[i];
      return Material(
        key: ValueKey('tag-$name'),
        color: palette.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: i,
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.drag_handle),
                ),
              ),
              CircleAvatar(
                radius: 5,
                backgroundColor: HSLColor.fromAHSL(
                  1,
                  (217 + 43 * i) % 360.0,
                  .60,
                  .52,
                ).toColor(),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      (name == pin ? '已置顶 · ' : '') +
                          tagCount[name].toString() +
                          ' 个直播间',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '置顶',
                onPressed: () {
                  setState(() => pin = pin == name ? null : name);
                  widget.onChanged?.call('pin', pin);
                },
                icon: Icon(
                  pin == name ? Icons.push_pin : Icons.push_pin_outlined,
                  size: 20,
                ),
              ),
              IconButton(
                tooltip: '编辑',
                onPressed: () => editTag(name),
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                tooltip: '移除',
                onPressed: () async {
                  if (await confirm('移除「' + name + '」', '直播间仍保留在关注列表。') &&
                      mounted) {
                    setState(() {
                      tags.remove(name);
                      tagCount.remove(name);
                      if (pin == name) pin = null;
                    });
                    widget.onChanged?.call('tags', List.of(tags));
                  }
                },
                icon: Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: palette.error,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  List<Widget> logs() {
    const levels = [1, 1, 1, 3, 2, 1, 1, 1, 2, 1, 0, 1],
        labels = ['调试', '信息', '警告', '错误'];
    final android=!widget.profile.startsWith('ios') &&
        !const {'ipad','mac','windows','linux','miniwin'}.contains(widget.profile);
    int level(int i)=>i<24?levels[i%12]:i==24?2:3;
    final rows = [
      if (!cleared)
        for (int i = 0; i < (tab==1 && android?26:24); i++)
          if (filter == 0 || level(i) == filter - 1) i,
    ];
    return [
      heading((tab==1?'最近 7 天 · ':'本次运行日志 · ') + rows.length.toString() + ' 条'),
      strip(['本次运行','最近 7 天'],tab,(i)=>setState(()=>tab=i)),
      strip(['全部', ...labels], filter, (i) => setState(() => filter = i)),
      if (rows.isEmpty) const Text('没有匹配的日志'),
      for (final (j, i) in rows.indexed)
        mark(
          j % 5 == 0 ? j ~/ 5 : -1,
          InkWell(
            onTap:i % 12==3?()=>previewLogDetail(context,i ~/ 12):null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              child: Row(
                children: [
                  Text(
                    i>=24?(i==24?'昨天':'前天'):'12:28:' + (59 - i).toString(),
                    style: TextStyle(color: palette.onSurfaceVariant),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    labels[level(i)],
                    style: TextStyle(
                      color: level(i) == 3
                          ? palette.error
                          : palette.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(i==24?'Android · 系统因内存不足回收应用':
                        i==25?'Android · 原生进程崩溃':i % 12==3
                        ?_catalog['faults'][i ~/ 12]['title'] as String:_field('lines', i % 12))),
                ],
              ),
            ),
          ),
        ),
    ];
  }

  Widget controls() => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: Stack(
      alignment: Alignment.bottomCenter,
      children: [
        cover(
          2,
          width: double.infinity,
          height: (MediaQuery.sizeOf(context).height * .29).clamp(165.0, 300.0),
        ),
        Container(
          padding: const EdgeInsets.only(top: 24, bottom: 5),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.black87],
            ),
          ),
          child: IconButtonTheme(
            data: IconButtonThemeData(
              style: IconButton.styleFrom(
                foregroundColor: Colors.white,
                minimumSize: const Size(44, 44),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: paused ? '播放' : '暂停',
                  icon: Icon(paused ? AstraIcons.play : AstraIcons.playActive),
                  onPressed: () => setState(() => paused = !paused),
                ),
                IconButton(
                  tooltip: '弹幕',
                  icon: Icon(
                    fields['danmu'] == true
                        ? Icons.chat_bubble_outline
                        : Icons.speaker_notes_off_outlined,
                  ),
                  onPressed: () => invoke('danmu'),
                ),
                IconButton(
                  tooltip: '弹幕设置',
                  icon: const Icon(AstraIcons.prefs),
                  onPressed: () => open('ui.chat.look'),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => invoke('quality'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.black38,
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        minimumSize: const Size(44, 44),
                      ),
                      child: Text(
                        fields['quality'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '全屏',
                  icon: const Icon(AstraIcons.full),
                  onPressed: () => open('route.LivePlay'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
  Widget gallery() {
    final n = MediaQuery.sizeOf(context).width >= 760 ? 3 : 2;
    return Column(
      children: [
        for (int j = 0; j < 6; j += n)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                for (int i = j; i < j + n; i++) ...[
                  if (i > j) const SizedBox(width: 10),
                  Expanded(
                    child: block([
                      InkWell(
                        autofocus: tv && i == 0,
                        onTap: () => open(
                          i == 4 ? 'route.ReplayArchives' : 'route.LivePlay',
                        ),
                        child: Column(
                          children: [
                            AspectRatio(
                              aspectRatio: 16 / 9,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  cover(i),
                                  Positioned(
                                    top: 7,
                                    left: 7,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(6),
                                        color: Colors.black54,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(5),
                                        child: Text(
                                          i == 4 ? '回放' : '直播',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: Row(
                                children: [
                                  avatar(i),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          host(i),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          title(i),
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: palette.onSurfaceVariant,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ]),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  void send() {
    if (!canSubmitLocalMessage(draft.value)) return;
    final text = draft.text.trim();
    setState(() {
      messages.add('我　' + text);
      tab = 0;
      draft.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients)
        scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }

  Widget compose() => Padding(
    padding: const EdgeInsets.all(12),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: draft,
            maxLength: 120,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => send(),
            decoration: InputDecoration(
              label: const LocalMessageVisibility(),
              counterText: '',
              prefixIcon: const Icon(AstraIcons.localTools, size: 18),
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        ValueListenableBuilder<TextEditingValue>(valueListenable:draft,builder:(context,value,_) {
          final ready=canSubmitLocalMessage(value);
          return IconButton.filled(
            tooltip: ClientWords.of(context,'发送本地弹幕'),
            onPressed: ready ? send : null,
            icon: Icon(ready ? AstraIcons.sendActive : AstraIcons.send),
            style: IconButton.styleFrom(minimumSize: const Size.square(48)),
          );
        }),
      ],
    ),
  );
  List<Widget> content() {
    final error = widget.stage == 'error';
    const dest = ['关注', '热门', '分区', '录制中心'], lanes = ['全部', '直播中', '未开播'];
    final lines = [
      '北辰　画质清晰，声音也很稳',
      '小屿　这段海浪声真好听',
      '阿杰　送出鲜花 × 6',
      '无声剧场　晚安，明天见',
      ...messages,
    ];
    if (kind == 'WebDavPage' && empty)
      return [
        blank(
          Icons.cloud_outlined,
          '还没有 WebDAV 服务器',
          '连接后可备份设置与关注，也可从云端恢复。',
          '添加服务器',
          () => invoke('server'),
        ),
      ];
    return [
      if (kind == 'WebDavPage')
        card(Icons.cloud_outlined, '家庭云盘', '示例连接 · 未开启自动备份'),
      if (kind == 'VersionPage') ...[
        card(
          error ? Icons.error_outline : Icons.info_outline,
          error && !more ? '检查更新失败' : 'PureLive · Astra 6.3',
          error && !more ? '上次获取失败，检查网络后重试' : more?'本地归档演示':'本地设计预览 · 尚未检查更新',
        ),
        FilledButton.icon(
          onPressed: () => invoke('check'),
          icon: const Icon(AstraIcons.refresh),
          label: Text(error ? '重新检查' : '检查更新'),
        ),
        if (more) Text(ClientWords.of(context,'上次检查结果  {version}',args:{'version':'5.8.0 · 5152'})),
      ],
      if (kind == 'Iptv')
        block([
          ListTile(leading:const Icon(Icons.folder_outlined),
            title:const Text('家庭电视'),
            subtitle:Text(ClientWords.of(context,'网络订阅')+' · '+ClientWords.of(context,'频道')+' 12'),
            trailing:const Icon(Icons.more_horiz),
            onTap:()=>open('ui.iptv.source-action')),
        ]),
      if (kind == 'WebSearch') ...[
        card(Icons.language, '即将前往平台网页', '请核对浏览器将要打开的站点'),
        const ListTile(
          title: Text('live.bilibili.com'),
          subtitle: Text('哔哩哔哩 · 直播搜索'),
        ),
        const Text('从浏览器复制直播间链接，回到搜索栏粘贴即可打开。'),
      ],
      if (kind == 'RecordSettings')
        card(AstraIcons.record, '新任务的录制参数', '更改后从下一次录制开始生效'),
      if (kind == 'SettingsTags') ...[
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('拖动调整顺序。置顶标签优先展示，移除标签将保留关注。'),
        ),
        tagList(),
      ],
      if (kind == 'control') controls(),
      if (kind == 'nav') ...[
        strip(dest, filter, (i) => setState(() => filter = i)),
        strip(lanes, tab, (i) => setState(() => tab = i)),
        card(AstraIcons.heart, dest[filter], lanes[tab]),
      ],
      if (kind == 'notice') ...[
        strip(['空列表', '加载失败'], tab, (i) => setState(() => tab = i)),
        blank(
          tab == 1 ? Icons.error_outline : AstraIcons.recent,
          tab == 1 ? '暂时没有获取到记录' : '还没有观看记录',
          tab == 1 ? '请稍后再试' : '观看直播后，最近浏览的房间会出现在这里。',
          tab == 1 ? '重试' : '去看直播',
          () => tab == 1 ? setState(() => tab = 0) : open('route.Popular'),
        ),
      ],
      ...sections(),
      if (kind == 'Logs') ...logs(),
      if (kind == 'media') ...[heading('直播中'), gallery()],
      if (kind == 'type') ...[
        card(
          Icons.palette_outlined,
          'PureLive',
          fields['accent'],
          end: CircleAvatar(
            backgroundColor: Color(
              {
                    '紫藤': 0xff9064b7,
                    '薄荷': 0xff299980,
                    '珊瑚': 0xffc85650,
                  }[fields['accent']] ??
                  0xff3866b4,
            ),
          ),
        ),
        heading('界面文字'),
        block([
          for (final (i, text) in ['直播间标题', '房间正文', '主播与来源', '状态和时间'].indexed)
            ListTile(
              title: Text(
                text,
                style: TextStyle(
                  fontSize: ([20, 16, 14, 12][i] + (tv ? 5 : 0)).toDouble(),
                ),
              ),
              trailing: Text(
                ([20, 16, 14, 12][i] + (tv ? 5 : 0)).toString() + ' sp',
              ),
            ),
        ]),
      ],
      if (kind == 'chat') ...[
        strip(['弹幕列表', '醒目留言'], tab, (i) => setState(() => tab = i)),
        if (tab == 0)
          block([
            for (final (i, t) in lines.indexed)
              ListTile(leading: avatar(i), title: Text(t)),
          ])
        else
          card(Icons.chat_outlined, '暂无醒目留言', '本场直播的醒目留言会显示在这里。'),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final camera = kind == 'QrScan';
    final header = Row(
      children: [
        IconButton(
          tooltip: '返回',
          onPressed: widget.onBack,
          icon: const Icon(Icons.arrow_back),
        ),
        Expanded(
          child: Text(
            spec['title'],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: tv ? 24 : 19,
              fontWeight: FontWeight.w600,
              color: camera ? Colors.white : palette.onSurface,
            ),
          ),
        ),
        for (final x in spec['actions'])
          IconButton(
            tooltip: x['title'],
            onPressed: () => invoke(x['id']),
            icon: Icon(_glyph(x['icon'])),
          ),
      ],
    );
    final panel = ColoredBox(
      color: camera ? const Color(0xff080c13) : palette.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 54,
            child: IconButtonTheme(
              data: IconButtonThemeData(
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(48),
                  visualDensity: VisualDensity.standard,
                  foregroundColor: camera ? Colors.white : null,
                ),
              ),
              child: header,
            ),
          ),
          if (!camera) const Divider(height: 1),
          if (kind == 'Iptv')
            Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Row(children:[
              for (final (key, count) in [('播放列表',1), ('频道',12), ('节目',48)])
                Expanded(child:FittedBox(fit:BoxFit.scaleDown,child:Text(
                  ClientWords.of(context,key)+' · '+count.toString(),
                  style:Theme.of(context).textTheme.titleMedium))),
            ])),
          if (camera)
            scanner()
          else if (recording)
            ...records()
          else
            scrollBody(content()),
          if (kind == 'chat') compose(),
        ],
      ),
    );
    if (home)
      return AstraHomeShell(
        index: kind == 'nav' ? filter : 3,
        onSelect: (i) {
          if (kind == 'nav' && i < 4) {
            setState(() => filter = i);
          } else {
            open(_destinations[i]);
          }
        },
        body: (_, _) => panel,
      );
    return panel;
  }
}
