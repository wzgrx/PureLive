part of '../astra_presentation.dart';

/// Defaults follow the regular player. Explicit overrides live in the wall
/// profile, not the room's global danmaku configuration.
final class _WallInk {
  _WallInk(this.size,this.speed,this.opacity);
  double size,speed,opacity;
  Json get data=>{'size':size,'speed':speed,'opacity':opacity};
  static _WallInk? read(Object? raw) {
    if(raw is! Json) return null;
    double metric(String name,double low,double high,double fallback) {
      final value=raw[name];
      return value is num && value.isFinite?value.clamp(low,high).toDouble():fallback;
    }
    return _WallInk(metric('size',10,60,16),metric('speed',20,400,95),metric('opacity',0,1,1));
  }
}

extension _WallChatSettings on _WallState {
  _WallInk _standardInk() => _WallInk(
      DanmakuLook.readMetric(store,'danmakuFontSize',tv:_tv),
      DanmakuLook.readMetric(store,'danmakuSpeed',tv:_tv),
      DanmakuLook.readMetric(store,'danmakuOpacity').clamp(0.0,1.0).toDouble());

  String get _inkKey=>_tv?'tvWallChatStyle':'wallChatStyle';

  Future<void> _editWallChat({BuildContext? from,bool chooseCells=false}) async {
    if (!mounted || _closingWall) return;
    final origin=from??context;
    if(!origin.mounted || ModalRoute.of(origin)?.isCurrent!=true) return;
    _rotationEpoch++;
    hide?.cancel();
    final before=selection;
    final slot=before.active;
    final muted={..._mutedChatSlots};
    final presenters=<Room?>[for (final id in before.slots.take(before.count))
      if (id==null) null else mixer[id]?.room??rooms[id]];
    final room=presenters[slot];
    final original=_standardInk();
    final look=_WallInk.read(_ink?.data)??_standardInk();
    var custom=_ink!=null;
    final enabled=_onPicture(store);
    var scope=chooseCells && enabled?_CommentScope.custom:_scope;
    const scopes=_CommentScope.values;
    final save=await _roomSheet<bool>(origin,StatefulBuilder(builder:(ctx,redraw) {
      final style=custom?look:original;
      final color=_tv?_tvInk:Theme.of(ctx).colorScheme.onSurface;
      String cellName(int index)=>ClientWords.of(ctx,'第 {index} 格',args:{'index':index+1})+
          ' · '+(presenters[index]?.name??ClientWords.of(ctx,'尚未选台'));
      Widget adjust(String name,double value,int min,int max,int step,ValueChanged<double> assign,
          {String unit=''}) {
        final label=value.round().toString()+unit;
        if(_tv) {
          final values={value.round(),for(int n=min;n<=max;n+=step)n}.toList()..sort();
          return _TvRow(name,() async {
            final n=await _systemChoice(ctx,true,ClientWords.of(ctx,name),[for(final v in values) v.toString()+unit],
                selected:values.indexOf(value.round()));
            if(n!=null && ctx.mounted) redraw(()=>assign(values[n].toDouble()));
          },value:label,translate:true);
        }
        return Column(children:[
          Row(children:[Expanded(child:AstraText(name)),Text(label)]),
          Slider(value:value.clamp(min,max).toDouble(),min:min.toDouble(),max:max.toDouble(),
              divisions:((max-min)/step).round(),semanticFormatterCallback:(v)=>v.round().toString()+unit,
              onChanged:(v)=>redraw(()=>assign(v))),
        ]);
      }
      return ColoredBox(color:_tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
        child:SingleChildScrollView(padding:const EdgeInsets.all(16),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
            Expanded(child:AstraText('多画面弹幕',style:TextStyle(fontSize:21,fontWeight:FontWeight.bold,color:color))),
            IconButton(tooltip:ClientWords.of(ctx,'取消'),color:color,onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close)),
          ]),
          ClipRRect(borderRadius:BorderRadius.circular(12),child:SizedBox(height:110,child:Stack(
            fit:StackFit.expand,children:[
              const ColoredBox(color:Color(0xff21344c)),
              if(room?.cover!=null) _VisibleCover(s.covers,room!.cover,480),
              const ColoredBox(color:Colors.black26),
              Center(child:AstraText('弹幕效果预览',maxLines:1,overflow:TextOverflow.ellipsis,
                  style:TextStyle(color:Colors.white.withValues(alpha:style.opacity),
                    fontFamily:s.activeFont(true),fontSize:style.size,
                    shadows:[Shadow(color:Colors.black.withValues(alpha:style.opacity),blurRadius:4)]))),
            ]))),
          Text(cellName(slot),
              maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:color)),
          if(!enabled) AstraText('请先在弹幕设置中开启画面弹幕',style:TextStyle(color:color)),
          if(enabled) _systemLine(_tv,'显示范围',() async {
            final index=await _systemChoice(ctx,_tv,ClientWords.of(ctx,'弹幕显示范围'),[
              for(final option in scopes) ClientWords.of(ctx,option.label),
            ],selected:scopes.indexOf(scope),info:ClientWords.of(ctx,'跟随出声画面时，混音会显示所有有声画面的弹幕，静音时收起。'));
            if(ctx.mounted && index!=null) redraw(()=>scope=scopes[index]);
          },value:ClientWords.of(ctx,scope.label),first:!chooseCells || scope!=_CommentScope.custom),
          if (enabled && scope==_CommentScope.custom) ...[
            for (var i=0;i<before.count;i++)
              _systemLine(_tv,cellName(i),()=>redraw(() {
                if (!muted.add(i)) muted.remove(i);
              }),translate:false,toggle:!muted.contains(i),first:chooseCells && i==slot),
            const Padding(padding:EdgeInsets.fromLTRB(16,0,16,8),
                child:AstraText('开关保留在此格，显示时机由弹幕范围决定。')),
          ],
          _systemLine(_tv,'多画面独立样式',()=>redraw(()=>custom=!custom),toggle:custom,first:!enabled,
              value:ClientWords.of(ctx,'关闭时跟随直播间默认样式')),
          if(custom)...[
            adjust('透明度',look.opacity*100,0,100,5,(v)=>look.opacity=v/100,unit:'%'),
            adjust('字号',look.size,10,60,1,(v)=>look.size=v),
            adjust('滚动速度',look.speed,20,400,10,(v)=>look.speed=v),
          ],
          OverflowBar(spacing:8,children:[
            TextButton(onPressed:()=>Navigator.pop(ctx),child:AstraText('取消',style:TextStyle(color:color))),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('应用')),
          ]),
        ])));
    }),width:460,label:ClientWords.of(origin,'关闭多画面弹幕'));
    if(!mounted || _closingWall) return;
    if(save==true && origin.mounted && ModalRoute.isCurrentOf(origin)==true) {
      try {
        final bySlot=enabled && scope==_CommentScope.custom;
        if (bySlot && (before.count!=selection.count ||
            !listEquals(before.slots.take(before.count).toList(),selection.slots.take(selection.count).toList()))) {
          notice(origin,ClientWords.of(origin,'房间已变动，请重新选择布局'));
          wake();
          _observe();
          return;
        }
        store.setPreference(_inkKey,custom?look.data:null);
        _updateView(() {
          _ink=custom?look:null;
          if (bySlot) {
            // Preserve hidden slots when editing a smaller layout.
            for (var i=0;i<before.count;i++) {
              if (muted.contains(i)) { _mutedChatSlots.add(i); } else { _mutedChatSlots.remove(i); }
            }
          }
          _scope=scope;
        });
        _updateComments(visible.toSet());
        _rememberWall();
      } catch (_) { notice(origin,ClientWords.of(origin,'多画面弹幕设置保存失败')); }
    }
    wake();
    _observe();
  }
}
