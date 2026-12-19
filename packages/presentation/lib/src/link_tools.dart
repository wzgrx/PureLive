part of '../astra_presentation.dart';

class _LinkToolbox extends StatefulWidget {
  const _LinkToolbox(this.client);
  final _ClientState client;
  @override State<_LinkToolbox> createState()=>_LinkToolboxState();
}

class _LinkToolboxState extends State<_LinkToolbox> {
  final field=TextEditingController();
  int generation=0;
  String? pending,error;
  Services get services=>widget.client.s;
  @override void dispose(){ generation++;field.dispose();super.dispose(); }
  void _cancel() {
    generation++;
    setState((){pending=error=null;});
  }

  Future<void> _paste() async {
    final current=++generation;
    try {
      final data=await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted || current!=generation) return;
      final value=data?.text?.trim()??'';
      if (value.isEmpty || value.length>SharedText.maxLength) {
        setState(()=>error=value.isEmpty?'剪贴板中没有文字':'文字过长，请仅粘贴链接');
        return;
      }
      field.value=TextEditingValue(text:value,selection:TextSelection.collapsed(offset:value.length));
      _cancel();
    } catch (_) {
      if (mounted && current==generation) setState(()=>error='读取失败，请长按输入框粘贴');
    }
  }

  Future<void> _submit({required bool link}) async {
    if (pending!=null) return;
    final text=field.text.trim();
    if (text.isEmpty) {setState(()=>error='请先粘贴直播间网址或分享文字');return;}
    final ticket=++generation;
    bool current()=>mounted && ticket==generation && field.text.trim()==text && widget.client.mounted &&
        ModalRoute.isCurrentOf(context)==true;
    setState(() { error=null;pending='正在识别直播间'; });
    FocusScope.of(context).unfocus();
    try {
      final entries=_roomInputs(services,text,resources:!link);
      final room=await _resolveRoomInput(context,services,entries,current,resources:!link);
      if (!current() || room==null) return;
      if (link) {
        await _mediaLinkSheet(context,services,room);
      } else {
        await widget.client.open(room);
      }
    } catch (e) {
      if (current()) setState(()=>error=e is Failure?e.description:'未能识别直播间，请核对网址后重试');
    } finally {
      if (mounted && ticket==generation) setState(()=>pending=null);
    }
  }

  @override Widget build(BuildContext context) {
    final colors=Theme.of(context).colorScheme;
    final client=widget.client;
    final body=ListView(padding:const EdgeInsets.all(18),children:[
      Text('直播间链接',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:10),
      TextField(controller:field,minLines:2,maxLines:5,maxLength:SharedText.maxLength,
        textInputAction:TextInputAction.go,enableSuggestions:false,autocorrect:false,
        onChanged:(_)=>_cancel(),onSubmitted:(_)=>_submit(link:false),
        decoration:InputDecoration(hintText:'粘贴分享文字、直播间网址或媒体链接',counterText:'',
          border:const OutlineInputBorder(),suffixIcon:IconButton(tooltip:'清空',icon:const Icon(Icons.clear),
            onPressed:(){ field.clear();_cancel(); }))),
      Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Wrap(
        alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
        TextButton.icon(icon:const Icon(Icons.content_paste),onPressed:pending==null?_paste:null,
          label:const AstraText('粘贴')),
        if (pending!=null) TextButton(onPressed:_cancel,child:const Text('取消识别')),
      ])),
      if (error!=null) Semantics(liveRegion:true,child:Text(error!,style:TextStyle(color:colors.error))),
      if (pending!=null) Semantics(liveRegion:true,child:Text(pending!)),
      const SizedBox(height:8),
      LayoutBuilder(builder:(_,box){
        final wide=box.maxWidth>=MediaQuery.textScalerOf(context).scale(16)*20;
        final width=wide?(box.maxWidth-12)/2:box.maxWidth;
        return Wrap(spacing:12,runSpacing:8,children:[
          SizedBox(width:width,child:FilledButton.icon(onPressed:pending!=null?null:()=>_submit(link:false),
              icon:const Icon(AstraIcons.play),label:const Text('打开直播间'))),
          SizedBox(width:width,child:OutlinedButton.icon(onPressed:pending!=null?null:()=>_submit(link:true),
              icon:const Icon(AstraIcons.line),label:const AstraText('获取播放直链'))),
        ]);
      }),
      const SizedBox(height:14),
      Text('支持整段分享文字。识别到多个房间时再选择目标。播放地址有时效，外部播放器的支持情况由平台决定。',
          style:Theme.of(context).textTheme.bodySmall),
      const Divider(height:32),
      ListTile(leading:const Icon(AstraIcons.search),title:const Text('搜索直播间'),onTap:client.search),
      ListTile(leading:const Icon(Icons.folder_open),title:const AstraText('打开本地视频'),onTap:()=>client.pick(context)),
      ListTile(leading:const Icon(AstraIcons.recent),title:const AstraText('直播回放'),onTap:client.archives),
      ListTile(leading:const Icon(Icons.movie_outlined),title:const AstraText('热门视频'),onTap:client._popularVideos),
    ]);
    if (services.televisionLayout) return _TvLayout('工具箱',body,translate:true);
    return Scaffold(appBar:AppBar(title:const AstraText('工具箱')),body:SafeArea(child:Center(
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:660),child:body))));
  }
}

Future<void> _mediaLinkSheet(BuildContext context,Services s,Room room,{bool Function()? current}) async {
  if (!MediaLink.supported(room) || s.publicSource==null) {
    notice(context,'此来源仅支持在应用内播放');
    return;
  }
  await _roomSheet<void>(context,_MediaLinkPicker(s,room,current),width:460,videoEnd:current==null?0:null,label:'关闭播放直链');
}

class _MediaLinkPicker extends StatefulWidget {
  const _MediaLinkPicker(this.services,this.room,this.current);
  final bool Function()? current;
  final Services services;
  final Room room;
  @override State<_MediaLinkPicker> createState()=>_MediaLinkPickerState();
}

class _MediaLinkPickerState extends State<_MediaLinkPicker> {
  MediaLink? value;
  String? error;
  bool busy=false;
  int revision=0;
  bool get tv=>widget.services.televisionLayout;
  @override void initState(){super.initState();unawaited(_load());}
  @override void dispose(){revision++;super.dispose();}

  bool _stillPlaying() {
    if (widget.current?.call()!=false) return true;
    setState(() {value=null;error='当前房间已切换，请关闭并重新打开播放直链';});
    return false;
  }

  Future<void> _load({String? key,bool quality=true}) async {
    if (busy || !_stillPlaying()) return;
    final request=++revision;
    setState(() {busy=true;error=null;});
    try {
      final s=widget.services;
      final result=key==null?await MediaLink.resolve(s.publicSource!(widget.room.id.source),
          widget.room,s.library.playbackCodec):await value!.choose(key,quality:quality);
      if (mounted && revision==request && _stillPlaying()) value=result;
    } catch (e) {
      if (!mounted || request!=revision) return;
      error=e is Failure?e.description:'平台未返回可复制的播放线路，请重试';
    } finally {
      if (mounted && request==revision) setState(()=>busy=false);
    }
  }

  Future<void> _pick(bool quality) async {
    final active=value;
    if (active==null || busy) return;
    final items=quality?active.levels:active.routes;
    final keys=items.keys.toList();
    final selected=keys.indexOf(quality?active.level:active.route);
    final detailed=widget.services.library.preference('detailedLines')==true;
    final index=await showDialog<int>(context:context,builder:(ctx)=>Dialog(
      backgroundColor:tv?_tvPanel:null,
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:560),
        child:SingleChildScrollView(padding:const EdgeInsets.all(14),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Padding(padding:const EdgeInsets.all(12),child:Text(quality?'选择画质':'选择线路',
                style:TextStyle(fontWeight:FontWeight.bold,fontSize:20,color:tv?_tvInk:null))),
            for(final (i,k) in keys.indexed) Builder(builder:(_) {
              final title=quality?items[k]!:'线路 '+(i+1).toString();
              final detail=quality?active.stream.levelNotes[k]:detailed?items[k]:null;
              final current=i==selected;
              void choose()=>Navigator.pop(ctx,i);
              if (tv) return _TvRow(title,choose,value:detail,selected:current,
                  autofocus:current || selected<0 && i==0,icon:current?Icons.check:null);
              return ListTile(title:Text(title),selected:current,onTap:choose,
                autofocus:current || selected<0 && i==0,subtitle:detail==null?null:Text(detail),
                trailing:current?const Icon(Icons.check):null);
            }),
          ])))));
    if (!mounted || index==null || value!=active || index==selected) return;
    await _load(key:keys[index],quality:quality);
  }

  Future<void> _copy() async {
    final active = value;
    if (busy || active == null || ModalRoute.isCurrentOf(context) != true || !_stillPlaying()) return;
    final request = ++revision;
    setState(() {busy=true;error=null;});
    try {
      final refreshed = await active.forCopy();
      if (!mounted || revision != request || value != active ||
          ModalRoute.isCurrentOf(context) != true || !_stillPlaying()) return;
      value = refreshed;
      final text = refreshed.url.toString();
      try {
        await Clipboard.setData(ClipboardData(text:text));
        if (mounted) {
          _ShareInbox.copiedMedia(widget.services,text);
          notice(context,'已复制所选线路的播放地址');
        }
      } catch (_) {
        if (mounted) notice(context,'复制失败，请检查剪贴板权限');
      }
    } catch (e) {
      if (mounted && revision == request) {
        error = e is Failure ? e.description : '平台未返回可复制的播放线路，请重试';
      }
    } finally {
      if (mounted && revision == request) setState(()=>busy=false);
    }
  }

  @override Widget build(BuildContext context) {
    final data=value,colors=Theme.of(context).colorScheme;
    final current=data==null?-1:data.routes.keys.toList().indexOf(data.route);
    Widget option(bool quality,String info) {
      final label=quality?'画质':'线路';
      final icon=quality?AstraIcons.quality:AstraIcons.line;
      if (tv) return _TvRow(label,()=>_pick(quality),value:info,enabled:!busy,icon:icon,autofocus:quality);
      return ListTile(leading:Icon(icon),title:Text(label),subtitle:Text(info),enabled:!busy,
          onTap:()=>_pick(quality),trailing:const Icon(Icons.chevron_right));
    }
    return SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
      Flexible(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(18,12,18,4),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
            Expanded(child:Text('播放直链',style:Theme.of(context).textTheme.titleLarge)),
            IconButton(tooltip:'关闭',onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close)),
          ]),
          Text(_siteTitle(widget.services,widget.room.id.source)+' · '+_primaryRoomLabel(widget.room),
            maxLines:2,overflow:TextOverflow.ellipsis),
          if (busy) const Padding(padding:EdgeInsets.symmetric(vertical:14),child:LinearProgressIndicator()),
          if (data!=null) ...[
            option(true,data.qualityLabel),
            option(false,current<0?'当前线路':'线路 '+(current+1).toString()),
            Text(data.url.host,maxLines:2,overflow:TextOverflow.ellipsis),
            const SizedBox(height:8),
            Text(data.requiresHeaders?'部分播放器可能需要额外请求信息。只复制公开播放地址，链接可能过期。':
                '仅获取公开线路，链接可能过期。'),
          ],
          if (error!=null) Semantics(liveRegion:true,child:Text(error!,style:TextStyle(color:colors.error))),
        ]))),
      const Divider(),
      Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:10),child:OverflowBar(spacing:10,children:[
        TextButton(onPressed:busy?null:()=>_load(),child:const Text('重新获取')),
        FilledButton.icon(onPressed:busy || data==null?null:_copy,icon:const Icon(Icons.copy,size:19),
          label:const Text('复制播放地址')),
      ])),
    ]));
  }
}
