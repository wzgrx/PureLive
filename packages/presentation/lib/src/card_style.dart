part of '../astra_presentation.dart';

bool _phoneCards(BuildContext context,Services s) => !s.televisionLayout &&
    const {TargetPlatform.android,TargetPlatform.iOS}.contains(Theme.of(context).platform) &&
    MediaQuery.sizeOf(context).shortestSide<600;

Duration? _elapsedFor(Room item) {
  final start=item.started;
  if (start==null || item.status!=Broadcast.live) return null;
  final age=DateTime.now().difference(start);
  return age.isNegative?null:age;
}

const _cardPresets={'normal':'标准','compact':'紧凑列表','rich':'详细','custom':'自定义'};
const _cardScroll={'none':'不滚动','anchorName':'仅主播名','duration':'仅已播时长'};
const _cardBadges={'auto':'有空间时显示','always':'始终显示','never':'隐藏'};

final class _CardDraft {
  _CardDraft(this.store,this.mobile) {
    final saved=preferenceRules[configKey]!.read(store.preference(configKey));
    if (saved is Json) config.addAll(saved);
    preset=_valid(_cardPresets,store.preference(presetKey));
    size=_valid(sizes,store.preference(sizeKey));
    dense=store.preference('enableDenseFavorites')!=false;
    if (config['showLiveDuration'] is! bool) config['showLiveDuration']=store.preference('showElapsed')==true;
    if (!_cardScroll.containsKey(config['textScrollTarget'])) {
      config['textScrollTarget']=store.preference('scrollHost')==true?'anchorName':'none';
    }
  }
  final Library store;
  final bool mobile;
  final config=<String,Object?>{};
  late String size,preset;
  late bool dense;
  String get configKey=>mobile?'room_card_mobile_config':'room_card_desktop_config';
  String get presetKey=>mobile?'room_card_mobile_preset':'room_card_desktop_preset';
  String get sizeKey=>mobile?'room_card_mobile_size':'room_card_size';
  Map<String,String> get sizes=>mobile?const {'standard':'标准','large':'大卡片'}:
    const {'standard':'标准','smaller':'最小','small':'小','large':'大','xlarge':'更大','xxlarge':'最大'};
  String _valid(Map<String,String> options,Object? current)=>current is String && options.containsKey(current)?
      current:options.keys.first;
  static const keys={'layout','showAsListTile','showAvatar','showAnchorName','showSubtitle',
    'showPlatformBadge','showPlatform','automaticPlatformBadge','showReplayBadge','showRecordBadge',
    'showAudience','cornerRadius','cardBorderRadius'};

  bool _flag(String key,bool fallback,[String? legacy]) {
    final value=config[key]??config[legacy];
    return value is bool?value:fallback;
  }
  AstraCardStyle get style {
    final type=config['layout']?.toString().trim().toLowerCase();
    final compact=type==null?_flag('showAsListTile',preset=='compact'):
        const {'compact','list','listtile'}.contains(type);
    final radius=config['cornerRadius']??config['cardBorderRadius'];
    final avatar=_flag('showAvatar',true),anchor=_flag('showAnchorName',true,'showSubtitle');
    final show=_flag('showPlatformBadge',preset=='rich','showPlatform');
    final automatic=_flag('automaticPlatformBadge',!config.containsKey('showPlatform') &&
        !config.containsKey('showPlatformBadge') && (preset=='normal' || preset=='custom'));
    final broken=preset=='compact' && type==null && !config.containsKey('showAsListTile') &&
        !avatar && !anchor && !show && !automatic && _flag('showAudience',true) &&
        _flag('showReplayBadge',true,'showRecordBadge') && (radius==null || radius==12);
    return AstraCardStyle(
      compact:compact,avatar:broken || avatar,anchor:broken || anchor,
      platform:show?'always':automatic?'auto':'never',
      audience:_flag('showAudience',true),replay:_flag('showReplayBadge',true,'showRecordBadge'),
      radius:radius is num && radius.isFinite?radius.clamp(0,32).toDouble():12,
      duration:_flag('showLiveDuration',false),scroll:_valid(_cardScroll,config['textScrollTarget']));
  }

  void select(String value) {
    if (value=='custom') { customize();return; }
    preset=value;
    config.removeWhere((key,_)=>keys.contains(key));
  }
  void customize() {
    final view=style;
    config.addAll({
      'layout':view.compact?'compact':'cover','showAvatar':view.avatar,'showAnchorName':view.anchor,
      'showPlatformBadge':view.platform=='always','automaticPlatformBadge':view.platform=='auto',
      'showAudience':view.audience,'showReplayBadge':view.replay,'cornerRadius':view.radius,
    });
    preset='custom';
  }
  void reset() {
    select('normal');
    config['textScrollTarget']='none';
    config['showLiveDuration']=false;
    size='standard';
  }
  void save() {
    final change=<String,Object?>{
      configKey:Map<String,Object?>.of(config),presetKey:preset,sizeKey:size,'enableDenseFavorites':dense,
    };
    final writer=store;
    if (writer is PreferenceBatch) {
      (writer as PreferenceBatch).setPreferences(change);
    } else {
      change.forEach(store.setPreference);
    }
  }
}

AstraCardStyle _styleFor(BuildContext ctx,Services s)=>_CardDraft(s.library,_phoneCards(ctx,s)).style;

Future<bool> _editCards(BuildContext ctx,Services s) async {
  final tv=s.televisionLayout;
  final initial=_phoneCards(ctx,s);
  final draft=_CardDraft(s.library,initial);
  final examples=s.library.favorites.take(2).toList();
  final names={for(final site in s.catalog.all) site.id:site.title};
  Widget preview(BuildContext context,AstraCardStyle style)=>LayoutBuilder(builder:(context,box){
    final double width=initial?(draft.size=='large'?255:160):_desktopCardWidths[draft.size]!;
    final count=box.maxWidth>=width*1.8+10?2:1;
    final tile=math.min(width,(box.maxWidth-10*(count-1))/count);
    final height=style.caption(MediaQuery.textScalerOf(context))+(style.compact?0:tile*9/16);
    Widget sample(int i){
      final item=examples.elementAtOrNull(i);
      final room=FollowRoom(id:'preview'+i.toString(),lane:FollowLane.live,
          title:item?.title??(i==0?'雪山上空的滑翔伞':'今晚的家常菜'),
          host:item?.name??(i==0?'山野阿澈的旅行日记':'小悦的厨房'),
          platform:names[item?.id.source]??'预览',
          elapsed:Duration(hours:i+1,minutes:12,seconds:18),audience:i==0?'12.6 万':'3.8 万',
          visibleAvatar:_portraitImage(s.covers,item?.avatar,28),
          visibleCover:_VisibleCover(s.covers,item?.cover,360));
      return SizedBox(width:tile,height:height,
        child:FollowRoomCard(style:style,room:room,onTap:(){}));
    }
    return ExcludeFocus(child:IgnorePointer(child:Row(mainAxisAlignment:MainAxisAlignment.center,
      children:[sample(0),if (count==2) ...[const SizedBox(width:10),sample(1)]])));
  });

  Widget panel(BuildContext context,StateSetter paint) {
    final style=draft.style;
    final corners={0,4,8,12,16,20,24,28,32,style.radius.round()}.toList()..sort();
    Widget choice(String title,Map<String,String> options,String value,void Function(String) apply,
        {bool first=false}) {
      Future<void> change() async {
        final selected=await _systemChoice(context,tv,title,[
          for(final entry in options.entries) entry.value+(value==entry.key?'  ✓':''),
        ]);
        if (selected!=null && context.mounted) paint(()=>apply(options.keys.elementAt(selected)));
      }
      if (tv) return _TvRow(title,change,value:options[value],autofocus:first);
      return ListTile(title:Text(title),trailing:const Icon(Icons.chevron_right),
        subtitle:Text(options[value]??''),onTap:change);
    }
    Widget toggle(String label,bool enabled,void Function(bool) apply) {
      void change(bool next)=>paint(()=>apply(next));
      if (tv) return _TvRow(label,()=>change(!enabled),toggled:enabled);
      return SwitchListTile(title:Text(label),value:enabled,onChanged:change);
    }
    void configure(String key,Object value) {
      draft.customize();
      draft.config[key]=value;
    }
    Future<void> reset() async {
      final confirm=await _systemChoice(context,tv,ClientWords.of(context,'重置当前布局？'),['取消','重置当前布局'],
          info:'只重置这套卡片的尺寸与样式，保存后生效。');
      if (confirm==1 && context.mounted) paint(draft.reset);
    }
    void done() {
      try {
        draft.save();
        Navigator.pop(context,true);
      } catch (_) {notice(context,'卡片设置保存失败');}
    }
    return SafeArea(top:false,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Padding(padding:const EdgeInsets.fromLTRB(20,10,8,6),child:Row(children:[
        Expanded(child:Text(initial?'手机房间卡片':'大屏房间卡片',maxLines:1,overflow:TextOverflow.ellipsis,
          style:TextStyle(fontSize:20,fontWeight:FontWeight.w700,color:tv?_tvInk:null))),
        IconButton(tooltip:'关闭',onPressed:()=>Navigator.pop(context),icon:Icon(Icons.close,color:tv?_tvInk:null)),
      ])),
      Flexible(child:ListView(shrinkWrap:true,padding:const EdgeInsets.symmetric(horizontal:14),children:[
        Padding(padding:const EdgeInsets.only(bottom:12),child:preview(context,style)),
        choice('卡片大小',draft.sizes,draft.size,(v)=>draft.size=v,first:true),
        toggle('显示已播时长',style.duration,(v)=>draft.config['showLiveDuration']=v),
        choice('文字滚动',_cardScroll,style.scroll,(v)=>draft.config['textScrollTarget']=v),
        choice('卡片样式',_cardPresets,draft.preset,draft.select),
        toggle('紧凑排列关注列表',draft.dense,(v)=>draft.dense=v),
        if (draft.preset=='custom') ...[
          toggle('显示封面',!style.compact,(v)=>configure('layout',v?'cover':'compact')),
          toggle('主播头像',style.avatar,(v)=>configure('showAvatar',v)),
          toggle('主播名字',style.anchor,(v)=>configure('showAnchorName',v)),
          choice('平台标记',_cardBadges,style.platform,(v){
            configure('showPlatformBadge',v=='always');
            draft.config['automaticPlatformBadge']=v=='auto';
          }),
          toggle('观众或人气',style.audience,(v)=>configure('showAudience',v)),
          toggle('录播标记',style.replay,(v)=>configure('showReplayBadge',v)),
          choice('圆角',{for(final n in corners)
            n.toString():n.toString()+' px'},style.radius.round().toString(),(v)=>configure('cornerRadius',int.parse(v))),
        ],
        if (tv) _TvRow('重置当前布局',reset,translate:true,icon:Icons.restart_alt)
        else ListTile(title:const AstraText('重置当前布局'),leading:const Icon(Icons.restart_alt),onTap:reset),
      ])),
      const Divider(height:1),
      Padding(padding:const EdgeInsets.symmetric(horizontal:18,vertical:10),child:OverflowBar(
        alignment:MainAxisAlignment.end,spacing:10,children:[
          TextButton(onPressed:()=>Navigator.pop(context),child:const AstraText('取消')),
          FilledButton(onPressed:done,child:const AstraText('保存')),
        ])),
    ]));
  }
  if (initial) {
    return await showModalBottomSheet<bool>(context:ctx,isScrollControlled:true,useSafeArea:true,
      builder:(c)=>ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(c).height*.88),
          child:StatefulBuilder(builder:panel)))??false;
  }
  return await showDialog<bool>(context:ctx,builder:(c)=>Dialog(backgroundColor:tv?_tvPanel:null,
    insetPadding:const EdgeInsets.symmetric(horizontal:20,vertical:16),
    child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:660,maxHeight:760),
        child:StatefulBuilder(builder:panel))))??false;
}
