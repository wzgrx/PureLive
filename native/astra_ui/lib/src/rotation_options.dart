import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'words.dart';

typedef RotationPanel=Widget Function(BuildContext context,String hint,int seconds,
    bool shuffled,ValueChanged<int> changeSeconds,ValueChanged<bool> changeOrder);

/// A draft only. Persistence, room membership and dispatch belong to the
/// owner. The offline preview and the live room share limits and presets.
Future<({int seconds,bool shuffled})?> showRoomRotationOptions(BuildContext context,{
    required int count,int initialSeconds=60,bool initialShuffle=false,RotationPanel? television}) async {
  var seconds=initialSeconds,random=initialShuffle;
  var edit=0;
  String label(String key)=>ClientWords.of(context,key);
  final result=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(
    builder:(page,draw) {
      final valid=seconds>=5 && seconds<=86400;
      void select(int value)=>draw(() {
        seconds=value;
        edit++;
      });
      String time(int n)=>ClientWords.of(page,'{seconds} 秒',args:{'seconds':n});
      final hint=ClientWords.of(page,'共 {count} 间，从当前房间开始。仅本次生效，保留原轮播列表。',
          args:{'count':count});
      const range='每间播放 5 至 86400 秒';
      if(television!=null) return television(page,hint,seconds,random,select,
          (shuffle)=>draw(()=>random=shuffle));
      return AlertDialog(scrollable:true,title:const AstraText('关联房间轮播'),
        content:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
          Text(hint),
          const SizedBox(height:12),
          Wrap(spacing:6,children:[
            for(final value in [false,true]) ChoiceChip(
              label:AstraText(value?'随机顺序':'按列表顺序'),selected:random==value,
              onSelected:(_)=>draw(()=>random=value)),
          ]),
          const SizedBox(height:12),
          TextFormField(key:ValueKey(edit),initialValue:seconds.toString(),keyboardType:TextInputType.number,
            inputFormatters:[FilteringTextInputFormatter.digitsOnly],
            decoration:InputDecoration(labelText:label('每间播放时长'),
              errorText:valid?null:label(range),helperText:valid?label(range):null,
              helperMaxLines:2,errorMaxLines:2),
            onChanged:(text)=>draw(()=>seconds=int.tryParse(text)??0),
            onFieldSubmitted:(_){if(seconds>=5 && seconds<=86400) Navigator.pop(page,true);}),
          const SizedBox(height:6),
          Wrap(spacing:6,children:[
            for(final n in [15,30,60,120]) ChoiceChip(
                label:Text(time(n)),selected:seconds==n,onSelected:(_)=>select(n)),
          ]),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(page),child:const AstraText('取消')),
          FilledButton(onPressed:valid?()=>Navigator.pop(page,true):null,child:const AstraText('开始轮播')),
        ]);
    },
  ));
  if(result!=true || !context.mounted) return null;
  return (seconds:seconds,shuffled:random);
}
