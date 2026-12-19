part of '../astra_presentation.dart';

final class _SiteOrder {
  _SiteOrder(Services s) : store=s.library {
    final ids=preferenceRules['hotAreasList']!.fallback as List;
    final pool={for(final site in s.catalog.all)
      if (site.capabilities.contains(Capability.directory)) site.id:site};
    sites={
      for (final key in ids.whereType<String>())
        if (pool.remove(key) case final site?) key:site,
      ...pool,
    };
    final raw=store.preference('hotAreasList');
    if (raw is List) shown.addAll(raw.whereType<String>().where(sites.containsKey).toSet());
    if (shown.isEmpty) shown.addAll(sites.keys);
    final saved=store.preference('defaultSource');
    preferred=saved is String && shown.contains(saved) ? saved : shown.firstOrNull??'';
  }
  final Library store;
  late final Map<String,Source> sites;
  late String preferred;
  final shown=<String>[];
  List<Source> get visible=>[for(final id in shown) sites[id]!];

  void save(List<String> ids,String first) {
    final next=ids.where(sites.containsKey).toSet().toList();
    if (next.isEmpty) return;
    final selected=next.contains(first)?first:next.first;
    final values={'hotAreasList':next,'defaultSource':selected};
    final db=store;
    if (db is PreferenceBatch) {
      (db as PreferenceBatch).setPreferences(values);
    } else {
      values.forEach(store.setPreference);
    }
    shown..clear()..addAll(next);
    preferred=selected;
  }
}

Future<void> _platformList(BuildContext context,Services s) async {
  await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>_platformOrderPage(s)));
}

Widget _platformOrderPage(Services s) {
  if (s.televisionLayout) return _TvPlatformOrder(s);
  final order=_SiteOrder(s);
  if (order.sites.isEmpty) return Scaffold(appBar:AppBar(title:const AstraText('平台显示与排序')),
      body:const Center(child:AstraText('当前没有可配置的平台')));
  return Builder(builder:(ctx) => Scaffold(body:SafeArea(child:PlatformOrderPanel(
    sites:[for(final site in order.sites.values)
      (id:site.id,name:site.title,icon:_SiteBadge.image(site.id))],
    visible:order.shown,preferred:order.preferred,
    onUpdate:(items,preferred) {
      try {
        order.save(items,preferred);
      } catch (_) {
        notice(ctx,ClientWords.of(ctx,'平台列表保存失败，已保留原设置'));
        Navigator.pop(ctx);
      }
    },
    onBack:()=>Navigator.pop(ctx)))));
}

class _TvPlatformOrder extends StatefulWidget {
  const _TvPlatformOrder(this.services);
  final Services services;
  @override
  State<_TvPlatformOrder> createState() => _TvPlatformOrderState();
}

/// The visible and hidden groups share one list. Keep focus by platform ID
/// through a reorder, including a move from the last visible row to the top.
class _TvPlatformOrderState extends State<_TvPlatformOrder> {
  late final _order = _SiteOrder(widget.services);
  final _nodes = <String, FocusNode>{};
  final _reset = FocusNode(debugLabel: '电视平台恢复默认');
  bool _choosing = false;
  int _revision = 0;

  FocusNode _node(String id) => _nodes.putIfAbsent(id, () => FocusNode(debugLabel: id));

  void _reveal(FocusNode origin) {
    final revision = ++_revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _revision || ModalRoute.isCurrentOf(context) != true) return;
      final target = origin.context;
      if (target == null || !target.mounted || !origin.canRequestFocus) return;
      origin.requestFocus();
      unawaited(Scrollable.ensureVisible(target, alignment: .45));
    });
  }

  Future<void> _change(String? id) async {
    if (_choosing || ModalRoute.isCurrentOf(context) != true) return;
    _choosing = true;
    ++_revision;
    final origin = id == null ? _reset : _node(id);
    try {
      final rows = _order.shown.toList();
      var first = _order.preferred;
      if (id == null) {
        final choice = await _systemChoice(context,true,
            ClientWords.of(context,'重新显示全部平台并恢复默认顺序？'),
            [ClientWords.of(context,'取消'),ClientWords.of(context,'恢复默认')]);
        if (!mounted || choice != 1) return;
        rows..clear()..addAll(_order.sites.keys);
      } else {
        final index = rows.indexOf(id);
        final choices = <String>[
          if (index < 0) '显示平台' else ...[
            if (first != id) '设为首选',
            if (index > 0) '移至顶部',
            if (index > 0) '上移',
            if (index + 1 < rows.length) '下移',
            if (rows.length > 1) '隐藏平台',
          ],
        ];
        if (choices.isEmpty) {
          notice(context,ClientWords.of(context,'至少保留一个平台'));
          return;
        }
        final picked = await _systemChoice(context, true, _order.sites[id]!.title,
            [for (final label in choices) ClientWords.of(context,label)]);
        if (!mounted || picked == null) return;
        switch (choices[picked]) {
          case '设为首选': first = id;
          case '显示平台': rows.add(id);
          case '隐藏平台': rows.remove(id);
          case '移至顶部': rows.insert(0, rows.removeAt(index));
          case '上移': rows.insert(index - 1, rows.removeAt(index));
          case '下移': rows.insert(index + 1, rows.removeAt(index));
        }
      }
      if (ModalRoute.isCurrentOf(context) != true) return;
      try {
        _order.save(rows,first);
        setState(() {});
      } catch (_) {
        notice(context,ClientWords.of(context,'平台列表保存失败，已保留原设置'));
      }
    } finally {
      _choosing = false;
      if (mounted) _reveal(origin);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = ClientWords.of(context,'平台显示与排序');
    if (_order.sites.isEmpty) {
      return _systemPanel(context,true,title,[
        const AstraText('当前没有可配置的平台'),
        _TvRow('返回', () => Navigator.maybePop(context), translate:true, autofocus:true, firstInPane:true),
      ]);
    }
    final shown = _order.shown.toSet();
    return _systemPanel(context,true,title,[
      for (final id in [..._order.shown,..._order.sites.keys.where((key) => !shown.contains(key))])
        _TvRow(_order.sites[id]!.title, () => _change(id), key: ValueKey(id),
          focus: _node(id), leading: _SiteBadge(_order.sites[id]!),wrapTitle:true,
          selected:_order.preferred==id,
          autofocus: id == _order.shown.first, firstInPane: id == _order.shown.first,
          value: ClientWords.of(context, _order.preferred == id ? '首选' : shown.contains(id) ? '可见' : '隐藏')),
      _TvRow('恢复默认顺序和显示', () => _change(null),
          translate:true, focus:_reset, icon:Icons.restore),
    ]);
  }

  @override
  void dispose() {
    _reset.dispose();
    for (final node in _nodes.values) { node.dispose(); }
    super.dispose();
  }
}
