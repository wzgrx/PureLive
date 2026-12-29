import 'media_icons.dart';
import 'words.dart';
import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'preferences_index.dart';

/// Shared by the live application and the settings preview. The caller
/// handles the result, so the preview never invokes a platform exit.
Future<bool> showExitRenewal(BuildContext context,{required bool homeOnly,
    required int minutes,Widget Function(BuildContext,Widget)? localize}) async {
  final navigator=Navigator.of(context,rootNavigator:true);
  final remaining=ValueNotifier<int>(3);
  final watch=Stopwatch()..start();
  late final DialogRoute<bool> prompt;
  void choose(bool restart) {
    if(prompt.isCurrent) navigator.pop(restart && watch.elapsedMilliseconds<3000);
  }
  prompt=DialogRoute<bool>(context:context,barrierDismissible:false,builder:(ctx) {
    final dialog=PopScope<bool>(canPop:false,child:AlertDialog(
      scrollable:true,
      icon:const Icon(Icons.timer_outlined),
      title:AstraText(homeOnly?'定时返回首页':'定时退出'),
      content:ValueListenableBuilder<int>(valueListenable:remaining,builder:(_,seconds,_)=>Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,
        children:[
          AstraText(homeOnly?'{seconds} 秒后暂停并返回首页。':'{seconds} 秒后退出应用。',
              args:{'seconds':seconds},textAlign:TextAlign.center),
          const SizedBox(height:12),
          LinearProgressIndicator(value:seconds/3),
        ])),
      actions:[
        TextButton(onPressed:()=>choose(false),child:AstraText(homeOnly?'返回首页':'立即退出')),
        FilledButton(autofocus:true,onPressed:()=>choose(true),
            child:AstraText('重新计时 {minutes} 分钟',args:{'minutes':minutes})),
      ],
    ));
    return localize?.call(ctx,dialog)??dialog;
  });
  final ticker=Timer.periodic(const Duration(seconds:1),(_) {
    remaining.value=(3-watch.elapsed.inSeconds).clamp(0,3).toInt();
  });
  try {
    final result=await navigator.push<bool>(prompt).timeout(const Duration(seconds:3),onTimeout:(){
      // A system or recording dialog may now be above this one. Never pop it.
      if(navigator.mounted && prompt.isActive) navigator.removeRoute(prompt,false);
      return false;
    });
    return result==true;
  } finally {
    ticker.cancel();
    watch.stop();
    // The closing route can still be painting its exit transition.
    if(prompt.navigator==null) {
      remaining.dispose();
    } else {
      unawaited(prompt.completed.then<void>((_)=>remaining.dispose()));
    }
  }
}

typedef _Map = Map<String, dynamic>;
final _model = jsonDecode(preferencesData) as _Map;
final _controls = _model['controls'] as _Map;
final _pages = _model['pages'] as _Map;
final _owners = <String, String>{
  for (final p in _pages.entries)
    for (final g in p.value['sections'])
      for (final id in g['items']) id: p.key,
};
bool supportsSettingPlatform(String device, String condition) {
  final ios = device.startsWith('ios') || device == 'ipad';
  final tv = const {'tv', 'tvwide', 'fire'}.contains(device);
  final win = device == 'windows' || device == 'miniwin';
  final desktop = win || device == 'mac' || device == 'linux';
  final android = !desktop && !ios && !tv;
  return switch (condition) {
    '通用' => true,
    'Android' => android,
    '除 iOS 外' => !ios,
    '桌面端' => desktop,
    'Android 或 iOS' => android || ios,
    'Windows 或 Linux' => win || device == 'linux',
    'Windows' => win,
    'macOS' => device == 'mac',
    '电视模式' => tv,
    'Android、Windows 或支持高刷新率的 iOS 设备' => android || ios || win,
    _ => false,
  };
}

/// Editor-local draft. The host chooses if, when and how it persists edits.
/// Choice labels here are display values; external actions go through onOpen.
class PreferenceDraft extends ChangeNotifier {
  PreferenceDraft([Map<String, Object> initial = const {}])
    : _values = Map.of(initial);
  final Map<String, Object> _values;
  Object read(String id) => _values[id] ?? _controls[id]['initial'];
  String? blockedBy(String id, String profile) {
    final req = _controls[id]['needs'] as _Map?;
    if (req != null) {
      for (final entry in req.entries) {
        if (supportsSettingPlatform(profile, _controls[entry.key]['availability']) &&
            read(entry.key) != entry.value)
          return entry.key;
      }
    }
    return null;
  }

  void update(String id, Object value) {
    final meta = _controls[id] as _Map;
    if (meta['kind'] == 'radio') {
      for (final e in _controls.entries.where(
        (e) => e.value['field'] == meta['field'],
      )) {
        _values[e.key] = e.key == id;
      }
    } else if (meta['kind'] == 'slider') {
      final low = meta['low'] as num,
          high = meta['high'] as num,
          step = meta['step'] as num;
      final stop = (((value as num).clamp(low, high) - low) / step).round();
      _values[id] = num.parse((low + step * stop).toStringAsFixed(3))
          .clamp(low, high);
    } else if (meta['kind'] == 'order') {
      final result = List<String>.from(value as List);
      if (result.length != (meta['initial'] as List).length ||
          !result.toSet().containsAll(meta['initial'] as List))
        throw ArgumentError.value(value);
      _values[id] = List<String>.unmodifiable(result);
    } else if (id=='setting.live_alert_tags' && value is List<String>) {
      _values[id]=List<String>.unmodifiable(value);
    } else if (meta['kind'] == 'toggle' && value is bool ||
        meta['options'] != null && (meta['options'] as List).contains(value)) {
      _values[id] = value;
    } else {
      throw ArgumentError.value(value, id);
    }
    notifyListeners();
  }

  void resetGroup(String id) {
    for (final k in _controls[id]['reset'] ?? const []) {
      _values.remove(k);
    }
    notifyListeners();
  }
}

class PreferencesView extends StatefulWidget {
  const PreferencesView({
    super.key,
    required this.target,
    required this.profile,
    required this.onBack,
    required this.onOpen,
    required this.onSearch,
    this.secondary = false,
    this.draft,
    this.siteMark,
  });
  final String target, profile;
  final bool secondary;
  final PreferenceDraft? draft;
  final VoidCallback onSearch, onBack;
  final ValueChanged<String> onOpen;
  final Widget Function(String)? siteMark;
  @override
  State<PreferencesView> createState() => _PreferencesViewState();
}

class _PreferencesViewState extends State<PreferencesView> {
  final _default = PreferenceDraft(),
      anchor = GlobalKey(),
      current = GlobalKey();
  final scroll = ScrollController();
  PreferenceDraft get draft => widget.draft ?? _default;
  String get target => widget.target;
  String get owner => _owners[target] ?? target;
  bool get deep => owner != target;
  bool get television =>
      const {'tv', 'tvwide', 'fire'}.contains(widget.profile);
  _Map get panel => _pages[owner];
  ColorScheme get colors => Theme.of(context).colorScheme;
  static const icons = <String, IconData>{
    'palette': Icons.palette_outlined,
    'menu': Icons.menu,
    'film': Icons.movie_outlined,
    'chat_3': AstraIcons.dan,
    'record_circle': Icons.adjust,
    'account_box': Icons.account_box_outlined,
    'apps_2': Icons.apps,
    'tv': Icons.live_tv,
    'database_2': Icons.storage,
    'cast': AstraIcons.cast,
    'settings_3': AstraIcons.prefs,
    'information': Icons.info_outline,
    'font_size': Icons.format_size,
    'layout_2': Icons.dashboard_outlined,
    'time': Icons.schedule,
    'volume_up': AstraIcons.soundActive,
    'picture_in_picture_2': AstraIcons.pip,
    'image': Icons.image_outlined,
    'cpu': Icons.memory,
    'global': Icons.language,
    'notification_3': Icons.notifications_none,
    'folder': Icons.folder_outlined,
    'translate_2': Icons.translate,
    'heart_3': AstraIcons.heart,
  };
  @override
  void dispose() {
    _default.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    reveal();
  }

  @override
  void didUpdateWidget(PreferencesView old) {
    super.didUpdateWidget(old);
    if (old.target != target ||
        old.profile != widget.profile ||
        old.secondary != widget.secondary)
      reveal();
  }

  void reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final nav = current.currentContext;
      if (nav != null) Scrollable.ensureVisible(nav, alignment: .5);
      if (!scroll.hasClients) return;
      scroll.jumpTo(0);
      final row = anchor.currentContext;
      if (row == null) return;
      if (widget.secondary || television) {
        Scrollable.ensureVisible(row, alignment: television ? 0.38 : 0);
      } else {
        Scrollable.ensureVisible(
          row,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  Widget glyph(String icon, [double? size]) => Icon(
    icons[icon] ?? AstraIcons.adjust,
    color: colors.primary,
    size: size ?? (television ? 25 : 20),
  );
  Widget side() {
    final category = 'category.' + panel['category'];
    return Container(
      width: MediaQuery.sizeOf(context).width.clamp(890.0, 1100.0) * .24,
      color: colors.surfaceContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.all(18),
            child: AstraText(
              '设置',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Column(
                children: [
                  for (final e in _pages.entries.where(
                    (e) => e.key.startsWith('category.'),
                  ))
                    Material(
                      key: e.key == category ? current : null,
                      color: e.key == category
                          ? colors.surface
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        onTap: () => widget.onOpen(e.key),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 14,
                            horizontal: 12,
                          ),
                          child: Row(
                            children: [
                              glyph(e.value['icon']),
                              const SizedBox(width: 12),
                              Expanded(
                                child: AstraText(
                                  e.value['name'],
                                  style: TextStyle(
                                    fontSize: television ? 18 : 15,
                                    color: e.key == category
                                        ? colors.primary
                                        : colors.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget? intro() {
    if (panel['category'] == 'danmaku') {
      final pip = target.startsWith('setting.pip_');
      final enabled =
          draft.read(pip ? 'setting.pip_danmaku' : 'setting.danmaku_show') ==
              true &&
          (pip || draft.read('setting.danmaku_on_video') == true);
      final size = draft.read(
        pip ? 'setting.pip_size' : 'setting.danmaku_font_size',
      ) as num;
      final opacity = draft.read(
        pip ? 'setting.pip_opacity' : 'setting.danmaku_opacity',
      ) as num;
      final weight = draft.read(
        pip ? 'setting.pip_weight' : 'setting.danmaku_font_weight',
      ) as num;
      return Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            colors: [Color(0xff19273a), Color(0xff162032), Color(0xff203452)],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (pip ? '小窗' : '画面') +
                  '预览 · ' +
                  _number(size) +
                  ' sp · ' +
                  _number(opacity) +
                  '%',
              style: const TextStyle(color: Color(0xffc7d6ed), fontSize: 13),
            ),
            const SizedBox(height: 7),
            Center(
              child: Text(
                enabled ? '今晚的直播开始啦' : '已隐藏弹幕',
                style: TextStyle(
                  color: Colors.white.withValues(
                    alpha: enabled ? opacity / 100 : 1,
                  ),
                  fontWeight: FontWeight.values[(weight / 100).round() - 1],
                  fontSize: size.toDouble().clamp(10.0, 24.0),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (deep) return null;
    final msg = const {
      'category.about': ['PureLive', 'Astra 6.3 · 设计预览'],
      'category.backupSync': ['云端尚未连接', '可先将备份保存在当前设备上'],
      'category.iptv': ['还没有频道来源', '先添加播放列表，再匹配节目单'],
      'category.remoteCast': ['等待连接', '请将两台设备接入同一局域网'],
      'category.accounts': ['平台登录', '各平台单独登录，账号可分别管理'],
      'subpage.audience': ['排行指标', '热度、累计观看与在线人数的含义不同'],
      'subpage.diagnostics': ['仅在本机查看', '分享日志前，请检查地址与账号信息'],
      'subpage.backgroundPlay': ['后台播放', '先检查系统限制，再选择切到后台后的行为'],
    }[owner];
    if (msg == null) return null;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(alpha: .5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          if (owner == 'category.about' && widget.siteMark != null)
            widget.siteMark!('app')
          else
            glyph(panel['icon'], 26),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  msg.first,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  msg.last,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _number(num v) => v.round() == v ? v.round().toString() : v.toString();
  String display(_Map c, Object v) {
    if (c['kind'] != 'slider') return v.toString();
    final unit = c['unit'] as String;
    return _number(v as num) + (unit == '%' || unit.isEmpty ? '' : ' ') + unit;
  }

  Widget _inDraftLanguage(BuildContext ctx,Widget child) {
    // Standalone preview hosts may expose only the default Material locale.
    // Keep those delegates intact when there is no client language scope.
    if (Localizations.of<ClientWords>(ctx, ClientWords) == null) return child;
    final value=draft.read('setting.language');
    final locale=ClientLanguage.resolve(value,View.of(ctx).platformDispatcher.locales).locale;
    return Localizations.override(context:ctx,locale:locale,
        delegates:const [ClientWords.delegate],child:child);
  }

  bool get _mobileApple=>widget.profile.startsWith('ios') || widget.profile=='ipad';

  Set<String> _covered(_Map c,Set<String> selected) {
    final result=<String>{};
    for(final row in c['sampleRooms'] as List) {
      final sample=List<String>.from(row as List);
      if(selected.isEmpty || selected.contains('room:'+sample.first) ||
          sample.skip(1).any((tag)=>selected.contains('tag:'+tag))) result.add(sample.first);
    }
    return result;
  }

  Future<void> _alertScope(_Map c) async {
    final id=c['id'] as String;
    final owner=draft,profile=widget.profile;
    final value=owner.read(id);
    final selected=value is List?value.whereType<String>().toSet():<String>{};
    final before=_covered(c,selected);
    final examples=[for(final row in c['sampleRooms'] as List) List<String>.from(row as List)];
    final tags={for(final sample in examples) ...sample.skip(1)};
    final ok=await showDialog<bool>(context:context,builder:(outer)=>
      _inDraftLanguage(outer,StatefulBuilder(builder:(ctx,change) {
        Widget choice(String key,String name)=>CheckboxListTile(
          value:selected.contains(key),title:Text(name),
          onChanged:(on)=>change(() {
            if(on==true) { selected.add(key); } else { selected.remove(key); }
          }));
        final covered=_covered(c,selected);
        return AlertDialog(scrollable:true,title:const AstraText('开播提醒'),
          content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            if(selected.isEmpty) const AstraText('全部关注')
            else AstraText('共 {count} 个房间',args:{'count':covered.length}),
            Text(covered.join('、')),
            const Divider(),
            const AstraText('按标签选择'),
            for(final tag in tags) choice('tag:'+tag,tag),
            const Divider(),
            const AstraText('单独选择房间'),
            for(final sample in examples)
              choice('room:'+sample.first,sample.first+' · '+sample.skip(1).join(' / ')),
          ]),actions:[
            TextButton(onPressed:()=>change(selected.clear),child:const AstraText('清空')),
            TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('保存')),
          ]);
      })));
    bool current()=>mounted && identical(owner,draft) && profile==widget.profile &&
        owner.read(id)==value && owner.blockedBy(id,profile)==null;
    if(!mounted || ok!=true || !current()) return;
    final after=_covered(c,selected);
    if(!after.containsAll(before) || selected.isEmpty && after.length!=before.length) {
      final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>_inDraftLanguage(ctx,
        AlertDialog(scrollable:true,title:const AstraText('开播提醒'),
          content:AstraText('当前 {before} 位，保存后 {after} 位。',args:{'before':before.length,'after':after.length}),
          actions:[
            TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('保存选择')),
          ])));
      if(confirmed!=true || !current()) return;
    }
    owner.update(id,selected.toList());
  }

  Future<void> invoke(_Map c) async {
    final id = c['id'] as String;
    if (draft.blockedBy(id, widget.profile) != null) return;
    switch (c['kind']) {
      case 'toggle':
        final next=draft.read(id)!=true;
        if (_mobileApple && id=='setting.auto_pip' && next) draft.update('setting.system_pip',true);
        if (_mobileApple && id=='setting.system_pip' && !next) draft.update('setting.auto_pip',false);
        draft.update(id,next);
        return;
      case 'radio':
        draft.update(id, true);
        return;
      case 'link':
        widget.onOpen(c['to']);
        return;
      case 'action':
        if(id=='setting.live_alert_tags') {
          await _alertScope(c);
          return;
        }
        widget.onOpen(id);
        return;
      case 'choice':
        final selected = await showDialog<String>(
          context: context,
          builder: (ctx) => _inDraftLanguage(ctx,SimpleDialog(
            title: AstraText(c['title'],role:id),
            children: [
              if(id=='setting.auto_exit_minutes')
                ListTile(leading:const Icon(Icons.timer_outlined),title:const AstraText('预览倒计时'),
                  onTap:()=>Navigator.of(ctx).pop('previewExit')),
              for (final item in c['options'])
                ListTile(
                  title: AstraText(item),
                  trailing: item == draft.read(id)
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(item),
                ),
            ],
          )),
        );
        if (mounted && id=='setting.auto_exit_minutes' && selected=='previewExit') {
          final minutes=int.tryParse(draft.read(id).toString().split(' ').first)??120;
          await showExitRenewal(context,homeOnly:_mobileApple,minutes:minutes,localize:_inDraftLanguage);
        } else if (mounted && selected != null) {
          draft.update(id,selected);
        }
        return;
      case 'confirm':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => _inDraftLanguage(ctx,AlertDialog(
            title: AstraText(c['title'],role:id),
            content: AstraText(c['help']),
            actions: [
              TextButton(
                autofocus: true,
                onPressed: () => Navigator.pop(ctx, false),
                child: const AstraText('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: AstraText('确认', style: TextStyle(color: colors.error)),
              ),
            ],
          )),
        );
        if (mounted && ok == true) {
          draft.resetGroup(id);
          widget.onOpen(id);
        }
    }
  }

  Widget order(String id, List<String> items) {
    void move(int a, int b) {
      final result = items.toList();
      result.insert(b, result.removeAt(a));
      draft.update(id, result);
    }

    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: items.length,
      onReorderItem: (a, b) => move(a, b),
      itemBuilder: (ctx, i) => Row(
        key: ValueKey(items[i]),
        children: [
          ReorderableDragStartListener(
            index: i,
            child: const SizedBox(
              width: 42,
              height: 48,
              child: Icon(Icons.drag_handle),
            ),
          ),
          Expanded(child: Text(items[i])),
          IconButton(
            tooltip: '上移' + items[i],
            onPressed: i == 0 ? null : () => move(i, i - 1),
            icon: const Icon(Icons.expand_less),
          ),
          IconButton(
            tooltip: '下移' + items[i],
            onPressed: i + 1 == items.length ? null : () => move(i, i + 1),
            icon: const Icon(Icons.expand_more),
          ),
        ],
      ),
    );
  }

  Widget line(_Map c, String icon, bool currentRow) {
    final id = c['id'] as String,
        kind = c['kind'] as String,
        v = draft.read(id);
    final lock = draft.blockedBy(id, widget.profile);
    final help = lock == null
        ? (_mobileApple ? c['appleHelp'] ?? c['help'] : c['help']) as String
        : '先' +
              (c['needs'][lock] ? '开启' : '关闭') +
              '「' +
              _controls[lock]['title'] +
              '」';
    final accent = kind == 'confirm'
        ? colors.error
        : currentRow
        ? colors.primary
        : colors.onSurface;
    final color = lock == null ? colors.onSurfaceVariant : colors.primary;
    final action =
        lock == null &&
        !const {'order', 'segments', 'slider', 'status'}.contains(kind);
    String? site = c['site'];
    if (id == 'setting.prefer_platform')
      site = const [
        'bilibili',
        'douyu',
        'huya',
        'douyin',
        'kuaishou',
        'xiaohongshu',
        'twitch',
      ][(c['options'] as List).indexOf(v)];
    Widget? tail;
    if (kind == 'toggle') {
      tail = IgnorePointer(
        child: ExcludeFocus(
          child: Switch(
            value: v as bool,
            onChanged: lock == null ? (_) => invoke(c) : null,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      );
    } else if (kind == 'radio') {
      tail = Icon(
        v == true ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: colors.primary,
        size: 23,
      );
    } else if (kind != 'segments' && kind != 'order') {
      tail = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (c['colors'] != null)
            Container(
              width: 17,
              height: 17,
              margin: const EdgeInsets.only(right: 5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: colors.outlineVariant),
                color: Color(
                  int.parse(
                    'ff' +
                        (c['colors'][(c['options'] as List).indexOf(v)]
                                as String)
                            .substring(1),
                    radix: 16,
                  ),
                ),
              ),
            ),
          if (v != '')
            Flexible(
              child: AstraText(
                id=='setting.live_alert_tags' && v is List
                    ? (v.isEmpty?'全部关注':'共 {count} 个房间'):display(c, v),
                args:id=='setting.live_alert_tags' && v is List
                    ? {'count':_covered(c,v.whereType<String>().toSet()).length}:const {},
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: television ? 17 : 13,
                  color: kind == 'slider'
                      ? colors.primary
                      : colors.onSurfaceVariant,
                  fontWeight: kind == 'slider'
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
              ),
            ),
          if (kind != 'slider' && kind != 'status')
            Icon(
              kind == 'choice' ? Icons.expand_more : Icons.chevron_right,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
        ],
      );
    }
    final body = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: television ? 20 : 13,
        vertical: television ? 16 : 11,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (site != null && widget.siteMark != null)
                widget.siteMark!(site)
              else if (id=='setting.system_pip' || id=='setting.auto_pip')
                Icon(v==true?AstraIcons.pipActive:AstraIcons.pip,
                    color:colors.primary,size:television?24:19)
              else
                glyph(icon),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AstraText(
                      _mobileApple ? c['appleTitle'] ?? c['title'] : c['title'],
                      role:id,
                      style: TextStyle(
                        fontWeight: currentRow
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: accent,
                        fontSize: television ? 20 : 15,
                        height: 1.4,
                      ),
                    ),
                    if (help.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      AstraText(
                        help,
                        style: TextStyle(
                          color: color,
                          fontSize: television ? 17 : 13,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (tail != null) ...[
                const SizedBox(width: 7),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: television
                        ? 270
                        : MediaQuery.sizeOf(context).width < 450
                        ? 102
                        : 178,
                  ),
                  child: Opacity(opacity: lock == null ? 1 : .58, child: tail),
                ),
              ],
            ],
          ),
          if (kind == 'segments')
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  for (final z in c['options'])
                    Expanded(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: z == v
                              ? colors.surface
                              : Colors.transparent,
                          foregroundColor: z == v
                              ? colors.primary
                              : colors.onSurfaceVariant,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        onPressed: () => draft.update(id, z),
                        child: Text(z),
                      ),
                    ),
                ],
              ),
            ),
          if (kind == 'slider')
            Padding(
              padding: const EdgeInsets.only(left: 23),
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 8,
                  ),
                ),
                child: Slider(
                  key: ValueKey('range-' + id),
                  value: (v as num).toDouble(),
                  min: (c['low'] as num).toDouble(),
                  max: (c['high'] as num).toDouble(),
                  divisions: ((c['high'] - c['low']) / c['step']).round(),
                  semanticFormatterCallback: (u) => display(c, u),
                  onChanged: lock != null ? null : (u) => draft.update(id, u),
                ),
              ),
            ),
          if (kind == 'order') order(id, List<String>.from(v as List)),
        ],
      ),
    );
    return Container(
      key: currentRow ? anchor : null,
      decoration: BoxDecoration(
        color: currentRow
            ? colors.primaryContainer.withValues(alpha: .62)
            : null,
        borderRadius: BorderRadius.circular(14),
        border: currentRow
            ? Border.all(color: colors.primary, width: television ? 3 : 1.3)
            : null,
      ),
      child: Semantics(
        toggled: kind == 'toggle' ? v as bool : null,
        checked: kind == 'radio' ? v as bool : null,
        enabled: lock == null,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('pref-' + id),
            autofocus: currentRow && television,
            borderRadius: BorderRadius.circular(14),
            onTap: action ? () => invoke(c) : null,
            child: body,
          ),
        ),
      ),
    );
  }

  Widget content() {
    final rows = <Widget>[];
    final groups = panel['sections'] as List;
    for (final (pos, g) in groups.indexed) {
      final visible = (g['items'] as List)
          .cast<String>()
          .where((k) => supportsSettingPlatform(widget.profile, _controls[k]['availability']))
          .toList();
      if (visible.isEmpty || deep && !visible.contains(target)) continue;
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(5, 15, 4, 8),
          child: AstraText(
            g['heading'],
            style: TextStyle(
              color: colors.primary,
              fontSize: television ? 18 : 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
      rows.add(
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: .55),
            ),
          ),
          child: Column(
            children: [
              for (final (i, k) in visible.indexed) ...[
                if (i != 0)
                  Divider(
                    height: 1,
                    indent: 45,
                    endIndent: 16,
                    color: colors.outlineVariant.withValues(alpha: .55),
                  ),
                line(
                  _controls[k],
                  g['icon'],
                  target == k ||
                      !deep &&
                          widget.secondary &&
                          panel['second'] == pos &&
                          i == 0,
                ),
              ],
            ],
          ),
        ),
      );
    }
    if (rows.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              glyph('information', 32),
              const SizedBox(height: 14),
              const Text(
                '仅适用于 Android',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
              const Text('此设备可在播放与解码中调整其他选项。'),
              TextButton(
                onPressed: () => widget.onOpen('category.playback'),
                child: const Text('返回播放与解码'),
              ),
            ],
          ),
        ),
      );
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 828),
        child: SingleChildScrollView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?intro(),
              ...rows,
              if (deep)
                TextButton(
                  onPressed: () => widget.onOpen(owner),
                  child: Builder(builder:(ctx)=>Text(ClientWords.of(ctx,'查看全部')+' · '+ClientWords.of(ctx,panel['name']))),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (ctx, _) => _inDraftLanguage(ctx,LayoutBuilder(
      builder: (ctx, b) => ColoredBox(
        color: colors.surfaceContainerLow,
        child: Row(
          children: [
            if (b.maxWidth >= 760 && b.maxHeight > 480) side(),
            Expanded(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 3,
                      horizontal: 6,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: '返回',
                          onPressed: widget.onBack,
                          icon: const Icon(Icons.arrow_back),
                        ),
                        Expanded(
                          child: AstraText(
                            panel['name'],
                            style: TextStyle(
                              fontSize: television ? 22 : 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '搜索设置',
                          onPressed: widget.onSearch,
                          icon: const Icon(AstraIcons.search),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(child: content()),
                ],
              ),
            ),
          ],
        ),
      ),
    )),
  );
}
