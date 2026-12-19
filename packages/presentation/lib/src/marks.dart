part of '../astra_presentation.dart';

const _markLabels = {'accent':'主题色','warm':'暖色','cool':'冷色','rose':'紫色'};
Color _markColor(String style, ColorScheme scheme) {
  final dark = scheme.brightness == Brightness.dark;
  return switch (style) {
    'warm' => Color(dark ? 0xffffac7b : 0xffb44917),
    'cool' => Color(dark ? 0xff70dcca : 0xff00766a),
    'rose' => Color(dark ? 0xffd4acff : 0xff8241b5),
    _ => scheme.primary,
  };
}

Future<void> _changeMark(BuildContext context, SenderMarks store, SenderMark mark) async {
  final previous = store.find(mark.platform,mark.id);
  String note = previous?.note ?? '', style = previous?.style ?? 'accent';
  final result = await showModalBottomSheet<String>(context:context,
    showDragHandle:true,isScrollControlled:true,useSafeArea:true,builder:(ctx) =>
    StatefulBuilder(builder:(ctx,update) {
      final colors = Theme.of(ctx).colorScheme;
      return Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),
        child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(20,0,20,24),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            Text((mark.name.isEmpty ? '用户' : mark.name) + ' · 标记管理',
              maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height:16),
            TextFormField(initialValue:note,maxLength:120,onChanged:(v) => note = v,
              decoration:const InputDecoration(labelText:'备注',border:OutlineInputBorder())),
            Wrap(spacing:8,runSpacing:8,children:[
              for (final item in _markLabels.entries) ChoiceChip(
                selected:style == item.key,
                avatar:Icon(Icons.circle,size:16,color:_markColor(item.key,colors)),
                label:Text(item.value),showCheckmark:false,
                onSelected:(_) => update(() => style=item.key),
              ),
            ]),
            const SizedBox(height:16),
            OverflowBar(spacing:8,alignment:MainAxisAlignment.end,children:[
              if (previous != null)
                TextButton(onPressed:() => Navigator.pop(ctx,'remove'),child:const AstraText('取消标记')),
              TextButton(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
              FilledButton(onPressed:() => Navigator.pop(ctx,'save'),child:const AstraText('保存')),
            ]),
          ])));
    }));
  if (result == null || !context.mounted) return;
  try {
    store.save(SenderMark(mark.platform,mark.id,name:mark.name,style:style,note:note.trim()),
        remove:result == 'remove');
  } catch (e) { notice(context,e is Failure ? e.description : '标记保存失败'); }
}

Future<void> _markedList(BuildContext context, SenderMarks marks) async {
  String query = '';
  await showModalBottomSheet<void>(context:context,isScrollControlled:true,useSafeArea:true,
    showDragHandle:true,builder:(ctx) => StatefulBuilder(builder:(ctx,redraw) {
      final rows = marks.all.where((m) =>
          [m.name,m.note,m.platform].any((v) => v.toLowerCase().contains(query))).toList();
      return Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),
        child:FractionallySizedBox(heightFactor:.8,child:Column(children:[
          Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[
            Expanded(child:Text('标记用户 · ' + rows.length.toString(),style:Theme.of(ctx).textTheme.titleMedium)),
            IconButton(tooltip:'关闭',onPressed:() => Navigator.pop(ctx),icon:const Icon(Icons.close)),
          ])),
          Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:TextField(
            decoration:const InputDecoration(prefixIcon:Icon(AstraIcons.search),hintText:'搜索昵称、平台或备注'),
            onChanged:(v) => redraw(() => query=v.trim().toLowerCase()))),
          Expanded(child:rows.isEmpty
              ? const Center(child:Text('长按带有用户标识的弹幕可以添加标记'))
              : ListView.builder(itemCount:rows.length,itemBuilder:(_,index) {
                final row = rows[index];
                return ListTile(
                  leading:Icon(Icons.star,color:_markColor(row.style,Theme.of(ctx).colorScheme)),
                  title:Text(row.name.isNotEmpty ? row.name : row.id,maxLines:1,overflow:TextOverflow.ellipsis),
                  subtitle:Text([row.platform,if(row.note.isNotEmpty) row.note].join(' · '),
                      maxLines:2,overflow:TextOverflow.ellipsis),
                  trailing:const Icon(Icons.more_horiz),
                  onTap:() async {
                    await _changeMark(ctx,marks,row);
                    if (ctx.mounted) redraw(() {});
                  },
                );
              })),
        ])));
    }));
}
