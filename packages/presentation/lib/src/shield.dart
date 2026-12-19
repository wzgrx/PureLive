part of '../astra_presentation.dart';

class _Shield extends StatefulWidget {
  const _Shield(this.s, {this.session, this.onChange,this.embedded=false});
  final bool embedded;
  final Services s;
  Library get library=>s.library;
  final ChatSession? session;
  final VoidCallback? onChange;
  @override
  State<_Shield> createState() => _ShieldState();
}

class _ShieldState extends State<_Shield> {
  late final ChatFilter filter = widget.session?.filter ?? ChatFilter(widget.library);
  final entry = TextEditingController();
  late final marks = SenderMarks(widget.library);
  bool regex = false;
  @override
  void dispose() {
    entry.dispose();
    super.dispose();
  }

  void save(String key,Object value) {
    widget.library.setPreference(key,value);
    filter.reload();
    widget.session?.reapply();
    widget.onChange?.call();
    setState(() {});
  }

  Future<void> _list(String field) async {
    if(widget.s.televisionLayout) {
      await _roomSheet<void>(context,ColoredBox(color:_tvPanel,
          child:_BlockedList(widget.s,field,save)),width:600,label:'关闭屏蔽列表');
    } else {
      await showModalBottomSheet<void>(context:context,isScrollControlled:true,useSafeArea:true,
        showDragHandle:true,builder:(ctx) => _BlockedList(widget.s,field,save));
    }
    if (mounted) setState(() {});
  }

  Future<void> _tvAddRule() async {
    final s=widget.s;
    final value=await _TvEditor.of(s).askFor(context,s,'屏蔽弹幕关键词',
        regex?'输入匹配式':'输入要屏蔽的内容',initial:entry.text,limit:40);
    if(!mounted || value==null || value.isEmpty) return;
    entry.text=value;
    _append();
  }

  Widget _tvPanelControls(int words,int users) {
    Widget flag(String name,String key) => _TvRow(name,
        ()=>save(key,!filter.flag(key)),toggled:filter.flag(key));
    Widget amount(String title,String key,[String unit='']) {
      final rule=preferenceRules[key]!;
      final low=rule.low!.toInt(),high=rule.high!.toInt();
      final value=filter.limit(key);
      return _TvRow(title,() async {
        final text=await _TvEditor.of(widget.s).askFor(context,widget.s,title,
            '范围 '+low.toString()+' 到 '+high.toString(),initial:value.toString(),limit:9);
        if(!mounted || text==null) return;
        final number=int.tryParse(text);
        if(number==null || number<low || number>high) {
          notice(context,'请输入 '+low.toString()+' 到 '+high.toString()+' 之间的整数');
          return;
        }
        save(key,number);
      },value:value.toString()+unit);
    }
    final pane=ColoredBox(color:_tvPanel,child:ListView(
        padding:const EdgeInsets.fromLTRB(14,16,14,24),children:[
      const AstraText('弹幕屏蔽',style:TextStyle(color:_tvInk,fontSize:22,fontWeight:FontWeight.bold)),
      if(widget.session!=null) Text('本场已屏蔽 '+filter.blocked.toString()+' 条',
        style:const TextStyle(color:_tvSoft)),
      const SizedBox(height:12),
      _TvRow('添加关键词',_tvAddRule,autofocus:true,icon:Icons.add,translate:true),
      _TvRow('关键词列表',()=>_list('shieldList'),value:words.toString(),translate:true),
      _TvRow('屏蔽用户',()=>_list('blockedDanmakuUsers'),translate:true,value:users.toString()),
      _TvRow('标记用户',() async {
        await _markedList(context,marks);
        if(!mounted) return;
        setState((){});
        widget.onChange?.call();
      },translate:true,value:marks.all.length.toString()),
      _TvRow('新规则使用正则匹配',()=>setState(()=>regex=!regex),toggled:regex,translate:true),
      if(filter.ignoredPatterns.isNotEmpty) _TvRow('有规则未启用',()=>_list('shieldList'),
        value:filter.ignoredPatterns.length.toString(),translate:true),
      flag('屏蔽纯表情弹幕','blockEmoteOnlyDanmaku'),
      flag('屏蔽超长弹幕','blockLongDanmaku'),
      if(filter.flag('blockLongDanmaku')) amount('最大长度','blockLongDanmakuLength',' 字'),
      flag('只显示彩色弹幕','danmakuColoredOnly'),
      amount('最低用户等级','danmakuMinUserLevel'),
      amount('最低粉丝牌等级','danmakuMinFansLevel'),
      flag('过滤斗鱼疑似自动消息','filterDouyuSuspectedAutomatedMessages'),
      flag('合并重复文字','collapseRepeatedDanmaku'),
      if(filter.flag('collapseRepeatedDanmaku')) amount('合并时间','repeatedDanmakuWindowSeconds',' 秒'),
      flag('过滤相似文字','enableDanmakuSimilarityFilter'),
      if(filter.flag('enableDanmakuSimilarityFilter')) ...[
        amount('相似度','danmakuSimilarityThreshold','%'),
        amount('比较时间','danmakuSimilarityCacheDuration',' 秒'),
        amount('比较条数','danmakuSimilarityMaxCacheSize'),
      ],
      _TvRow('关闭',()=>Navigator.pop(context),translate:true,icon:Icons.close),
    ]));
    if(widget.session!=null) return pane;
    return Scaffold(backgroundColor:_tvPanel,body:SafeArea(child:Center(
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),child:pane))));
  }

  void _append() {
    final typed = entry.text.trim();
    if (typed.isEmpty) return;
    final rule = regex ? '/$typed/' : typed;
    if (rule.startsWith('/') && rule.endsWith('/') && ChatFilter.pattern(rule) == null) {
      notice(context,'请使用简单的匹配式，检查分组、重复次数和空匹配');
      return;
    }
    final values = ChatFilter.list(widget.library,'shieldList');
    if (values.any((s) => s.toLowerCase() == rule.toLowerCase())) {
      notice(context,'该规则已经存在');
      return;
    }
    if (values.length >= 10000) { notice(context,'已达到关键词上限'); return; }
    save('shieldList',[...values,rule]);
    entry.clear();
  }

  Widget _switch(String label,String key) => SwitchListTile(
    title:Text(label),value:filter.flag(key),onChanged:(v) => save(key,v),
  );

  Widget _value(String title,String key,{String unit = ''}) {
    final spec = preferenceRules[key]!;
    final left = spec.low!.toInt(), right = spec.high!.toInt();
    final current = filter.limit(key);
    return ListTile(
      title:Text(title),
      trailing:Row(mainAxisSize:MainAxisSize.min,children:[
        IconButton(tooltip:'减少',icon:const Icon(Icons.remove,size:18),
          onPressed:current <= left ? null : () => save(key,current-1)),
        TextButton(onPressed:() async {
          final typed = await ask(context,title,'$left – $right',initial:current.toString());
          if (typed == null || !mounted) return;
          final value = int.tryParse(typed);
          if (value == null || value < left || value > right) { notice(context,'请输入 $left 到 $right 的整数'); return; }
          save(key,value);
        },child:Text('$current$unit')),
        IconButton(tooltip:'增加',icon:const Icon(Icons.add,size:18),
          onPressed:current >= right ? null : () => save(key,current+1)),
      ]),
    );
  }

  Widget _heading(String title) => Padding(padding:const EdgeInsets.fromLTRB(16,18,16,6),child:Text(
    title,style:Theme.of(context).textTheme.labelLarge?.copyWith(color:Theme.of(context).colorScheme.primary),
  ));

  @override
  Widget build(BuildContext context) {
    final words = ChatFilter.list(widget.library,'shieldList');
    final users = ChatFilter.list(widget.library,'blockedDanmakuUsers');
    if(widget.s.televisionLayout) return _tvPanelControls(words.length,users.length);
    return Scaffold(
      resizeToAvoidBottomInset:!widget.embedded,
      appBar:widget.embedded?null:AppBar(title:const AstraText('弹幕屏蔽')),
      body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:740),
        child:ListView(padding:const EdgeInsets.fromLTRB(10,0,10,36),children:[
          if (widget.session != null)
            ListTile(leading:const Icon(Icons.shield_outlined),title:Text('本场已屏蔽 ' + filter.blocked.toString() + ' 条')),
          ListTile(leading:const Icon(Icons.star_outline),title:const AstraText('标记用户'),
            trailing:Row(mainAxisSize:MainAxisSize.min,children:[
              Text(marks.all.length.toString()),const Icon(Icons.chevron_right)]),
            onTap:() async {
              await _markedList(context,marks);
              if (!mounted) return;
              setState(() {});
              widget.onChange?.call();
            }),
          for (final (key,name,count,icon) in [
            ('shieldList','关键词',words.length,Icons.filter_alt_outlined),
            ('blockedDanmakuUsers','屏蔽用户',users.length,Icons.person_off_outlined),
          ])
            ListTile(leading:Icon(icon),title:Text(name),trailing:Row(mainAxisSize:MainAxisSize.min,
              children:[Text('$count'),const Icon(Icons.chevron_right)]),onTap:() => _list(key)),
          _heading('添加屏蔽词'),
          Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
            Expanded(child:TextField(controller:entry,maxLength:40,
              decoration:InputDecoration(hintText:regex ? '输入匹配式' : '输入关键词',border:const OutlineInputBorder()),
              onSubmitted:(_) => _append())),
            const SizedBox(width:10),
            FilledButton(onPressed:_append,child:const AstraText('添加')),
          ])),
          SwitchListTile(title:const Text('正则匹配'),subtitle:const Text('只支持简单匹配式，规则对所有直播间生效'),
            value:regex,onChanged:(v) => setState(() => regex = v)),
          if (filter.ignoredPatterns.isNotEmpty)
            ListTile(title:Text('有 ' + filter.ignoredPatterns.length.toString() + ' 条规则未启用'),
                subtitle:const Text('请检查关键词中的复杂表达式或数量上限'),onTap:() => _list('shieldList')),
          _heading('弹幕属性'),
          _switch('只显示彩色弹幕','danmakuColoredOnly'),
          _value('最低用户等级','danmakuMinUserLevel'),
          _value('最低粉丝牌等级','danmakuMinFansLevel'),
          const Padding(padding:EdgeInsets.symmetric(horizontal:16),child:Text('0 表示不限。平台未返回等级时保留消息。')),
          _heading('内容过滤'),
          _switch('屏蔽纯表情弹幕','blockEmoteOnlyDanmaku'),
          _switch('屏蔽超长弹幕','blockLongDanmaku'),
          if (filter.flag('blockLongDanmaku')) _value('最大长度','blockLongDanmakuLength',unit:' 字'),
          _switch('过滤斗鱼疑似自动消息','filterDouyuSuspectedAutomatedMessages'),
          _heading('重复与相似弹幕'),
          _switch('合并重复文字','collapseRepeatedDanmaku'),
          if (filter.flag('collapseRepeatedDanmaku')) _value('合并时间','repeatedDanmakuWindowSeconds',unit:' 秒'),
          _switch('过滤相似文字','enableDanmakuSimilarityFilter'),
          if (filter.flag('enableDanmakuSimilarityFilter')) ...[
            _value('相似度','danmakuSimilarityThreshold',unit:'%'),
            _value('比较时间','danmakuSimilarityCacheDuration',unit:' 秒'),
            _value('比较条数','danmakuSimilarityMaxCacheSize'),
          ],
        ]),
      )),
    );
  }
}

class _BlockedList extends StatefulWidget {
  const _BlockedList(this.s,this.initial,this.save);
  final Services s;
  Library get library=>s.library;
  final String initial;
  final void Function(String,Object) save;
  @override
  State<_BlockedList> createState() => _BlockedListState();
}

class _BlockedListState extends State<_BlockedList> {
  late String _key = widget.initial;
  ({String field,String word,int position})? removed;
  Timer? deadline;
  void _removeRule(String word) {
    final field=_key;
    final items=List<String>.of(ChatFilter.list(widget.library,field));
    final position=items.indexOf(word);
    if (position<0) {setState((){});return;}
    items.removeAt(position);
    try {widget.save(field,items);}
    catch (_) {notice(context,'未能移除，请重试');return;}
    deadline?.cancel();
    setState(()=>removed=(field:field,word:word,position:position));
    final slow=MediaQuery.accessibleNavigationOf(context);
    deadline=Timer(Duration(seconds:slow?18:6),(){
      if (mounted) setState(()=>removed=null);
    });
  }

  void _undoRule() {
    final undo=removed;
    if (undo==null) return;
    final items=List<String>.of(ChatFilter.list(widget.library,undo.field));
    if (!items.any((v)=>v.toLowerCase()==undo.word.toLowerCase())) {
      items.insert(undo.position.clamp(0,items.length),undo.word);
      try {widget.save(undo.field,items);}
      catch (_) {notice(context,'未能恢复，请重试');return;}
    }
    deadline?.cancel();
    setState(()=>removed=null);
  }

  Widget _tvRules(bool users,List<String> values,List<String> found) {
    final s=widget.s;
    final title=users?'屏蔽用户':'屏蔽关键词';
    Future<void> enter({bool add=false}) async {
      final key=_key;
      final value=await _TvEditor.of(s).askFor(context,s,add?'添加屏蔽用户':'查找'+title,
          add?'填写完整昵称':'留空显示全部',initial:query.text,limit:add?120:500);
      if(value==null || !mounted || key!=_key) return;
      if(!add) { setState(()=>query.text=value); return; }
      if(value.isEmpty || ChatFilter.masked(value)) { notice(context,'请输入完整昵称');return; }
      final latest=ChatFilter.list(widget.library,key);
      if(latest.length>=10000) { notice(context,'已达到屏蔽用户上限');return; }
      if(latest.any((v)=>v.toLowerCase()==value.toLowerCase())) {
        notice(context,'该用户已在屏蔽列表中');
        return;
      }
      widget.save(key,[...latest,value]);
      setState(query.clear);
    }
    Future<void> remove(String value) async {
      final key=_key;
      final n=await _systemChoice(context,true,'移除'+title+'？',['取消','移除'],
          info:'「'+value+'」移除后，后续匹配的消息将重新显示。');
      if(!mounted || n!=1 || key!=_key) return;
      final latest=ChatFilter.list(widget.library,key);
      if(latest.remove(value)) {
        widget.save(key,latest);
        setState((){});
      }
    }
    final header=<Widget>[
      _TvRow(title,() {
        setState(() { _key=users?'shieldList':'blockedDanmakuUsers'; query.clear(); });
      },value:users?'切换到关键词':'切换到用户',autofocus:true,icon:Icons.swap_horiz),
      _TvRow('查找',enter,translate:true,value:query.text.isEmpty?'全部 '+values.length.toString()+' 项':query.text,
          icon:AstraIcons.search),
      if(query.text.isNotEmpty) _TvRow('清除筛选',()=>setState(query.clear),translate:true,icon:Icons.clear),
      if(users) _TvRow('添加用户',()=>enter(add:true),icon:Icons.person_add_outlined,translate:true),
      Padding(padding:const EdgeInsets.all(12),child:Text(found.isEmpty?'暂无匹配内容':
          '共 '+found.length.toString()+' 项，按确认键选择移除',style:const TextStyle(color:_tvSoft))),
    ];
    return ListView.builder(padding:const EdgeInsets.all(16),itemCount:header.length+found.length,
        itemBuilder:(ctx,i) {
          if(i<header.length) return header[i];
          final label=found[i-header.length];
          return _TvRow(label,()=>remove(label),icon:Icons.delete_outline);
        });
  }
  final query = TextEditingController();

  @override
  void dispose() {
    deadline?.cancel();
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final users = _key == 'blockedDanmakuUsers';
    final values = ChatFilter.list(widget.library,_key);
    final search = query.text.trim().toLowerCase();
    final found = values.where((s) => s.toLowerCase().contains(search)).toList();
    if(widget.s.televisionLayout) return _tvRules(users,values,found);
    return Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(context).bottom),
      child:FractionallySizedBox(heightFactor:.82,child:Column(children:[
        Row(children:[
          const SizedBox(width:16),
          Expanded(child:Text('已屏蔽的内容',style:Theme.of(context).textTheme.titleMedium)),
          IconButton(tooltip:'关闭',onPressed:() => Navigator.pop(context),icon:const Icon(Icons.close)),
        ]),
        Expanded(child:CustomScrollView(slivers:[
          SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Wrap(spacing:8,children:[
                for (final (key,name) in [('shieldList','关键词'),('blockedDanmakuUsers','用户')])
                  ChoiceChip(selected:_key == key,label:Text(name),onSelected:(_) =>
                    setState(() { _key = key; query.clear(); })),
              ]),
              Row(children:[
                Expanded(child:TextField(controller:query,onChanged:(_) => setState(() {}),
                  decoration:InputDecoration(hintText:users ? '搜索或输入昵称' : '搜索关键词',prefixIcon:const Icon(AstraIcons.search)))),
                if (users) TextButton(onPressed:() {
                  final value = query.text.trim();
                  if (value.isEmpty || value.length > 120 || ChatFilter.masked(value)) {
                    notice(context,'请输入完整昵称'); return;
                  }
                  if (!values.any((v) => v.toLowerCase() == value.toLowerCase())) {
                    widget.save(_key,[...values,value]);
                  }
                  setState(query.clear);
                },child:const AstraText('添加')),
              ]),
              const SizedBox(height:12),
              Text('共 ' + found.length.toString() + ' 项'),
            ],
          ))),
          SliverList.builder(itemCount:found.length,itemBuilder:(_,index) => ListTile(
            title:Text(found[index],maxLines:3,overflow:TextOverflow.ellipsis),
            trailing:IconButton(tooltip:'移除',icon:const Icon(Icons.delete_outline),
                onPressed:()=>_removeRule(found[index])),
          )),
        ])),
        if(removed case final last?) SafeArea(top:false,child:Material(
          color:Theme.of(context).colorScheme.surfaceContainerHigh,
          child:Padding(padding:const EdgeInsets.only(left:16,right:6),child:Row(children:[
            Expanded(child:Semantics(liveRegion:true,child:Text(
              (last.field=='shieldList'?'已移除关键词「':'已移除用户「')+last.word+'」',
              maxLines:1,overflow:TextOverflow.ellipsis))),
            TextButton(onPressed:_undoRule,child:const AstraText('撤销')),
            IconButton(tooltip:'关闭提示',onPressed:(){
              deadline?.cancel();setState(()=>removed=null);
            },icon:const Icon(Icons.close,size:18)),
          ])))),
      ])),
    );
  }
}
