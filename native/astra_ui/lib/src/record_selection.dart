import 'words.dart' show AstraText;
import 'package:material_ui/material_ui.dart';

/// Studio scene only. The real library reads a user-selected directory.
Future<void> previewOlderRecordings(BuildContext context) async {
  const rows=[('夏日海岸.mp4',680,true),('晚间电台.m4a',52,false)];
  final selected=<int>{};
  final count=await showDialog<int>(context:context,builder:(dialog)=>
    StatefulBuilder(builder:(ctx,draw) {
      final bytes=selected.fold<int>(0,(sum,i)=>sum+rows[i].$2);
      return AlertDialog(
        title:const AstraText('导入旧版录制'),
        scrollable:true,
        content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Text('仅演示文件选择和容量计算。来源文件会保留，同名 XML 一起复制。'),
          for (final (i,row) in rows.indexed)
            CheckboxListTile(autofocus:i==0,value:selected.contains(i),
              title:Text(row.$1),subtitle:Text(row.$2.toString()+' MB'+(row.$3?' · XML':'')),
              onChanged:(value)=>draw((){
                if (value==true) {selected.add(i);} else {selected.remove(i);}
              })),
          Text('共 '+selected.length.toString()+' 份 · '+bytes.toString()+' MB'),
        ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialog),child:const AstraText('取消')),
          FilledButton(onPressed:selected.isEmpty?null:()=>Navigator.pop(dialog,selected.length),
            child:const Text('确认选择')),
        ],
      );
    }));
  if (context.mounted && count!=null) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:
      Text('已选择 '+count.toString()+' 份示例，未操作本机文件。')));
  }
}
