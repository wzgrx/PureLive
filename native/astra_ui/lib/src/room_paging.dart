part of 'following.dart';

/// Derive pagination and tile layout from the same measured constraints.
/// A partially visible last row is useful, a completely hidden row is not.
class RoomGridSpec {
  const RoomGridSpec._(this.columns,this.width,this.height,this.gap,this.vertical,this.padding);
  final int columns;
  final double width,height,gap,vertical;
  final EdgeInsets padding;

  factory RoomGridSpec({required double available,required double tileTarget,
      required double captionHeight,required double gap,required double vertical,
      required double readability,required EdgeInsets padding,int maxColumns=7,bool compact=false}) {
    final usable=available-padding.horizontal;
    final minimum=tileTarget<=180 && usable>=300*readability+gap?2:1;
    final count=((usable+gap)/(tileTarget*readability+gap)).floor().clamp(minimum,maxColumns);
    final width=((usable-(count-1)*gap)/count).clamp(1.0,double.infinity).toDouble();
    return RoomGridSpec._(count,width,(compact?0:width*9/16)+captionHeight,gap,vertical,padding);
  }

  int capacity(double viewport) {
    if (!viewport.isFinite) return columns;
    final rows=((viewport-padding.top)/(height+vertical)-.000001).ceil().clamp(1,100);
    return rows*columns;
  }

  SliverGridDelegateWithFixedCrossAxisCount get layout=>SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount:columns,mainAxisExtent:height,mainAxisSpacing:vertical,crossAxisSpacing:gap);
}


class RoomPager extends StatelessWidget {
  const RoomPager({super.key,required this.page,required this.pages,required this.onMove,
    this.more=false,this.busy=false,this.onSize,this.size=0,this.choices=const [],
    this.label='',this.clear,this.jump=true});
  final int page,pages,size;
  final bool more,busy,jump;
  final List<int> choices;
  final String label;
  final VoidCallback? clear;
  final ValueChanged<int> onMove;
  final ValueChanged<int>? onSize;

  Future<void> _jump(BuildContext context) async {
    var number=page+1;
    final picked=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,draw)=>AlertDialog(scrollable:true,title:const Text('跳转到指定页'),
        content:TextFormField(initialValue:(page+1).toString(),autofocus:true,
          keyboardType:TextInputType.number,textInputAction:TextInputAction.go,
          decoration:InputDecoration(labelText:'页码（1 至 $pages）'),
          onChanged:(v)=>draw(()=>number=int.tryParse(v.trim())??0),
          onFieldSubmitted:(_) {if(number>=1 && number<=pages) Navigator.pop(ctx,number-1);}),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:number>=1 && number<=pages?()=>Navigator.pop(ctx,number-1):null,
              child:const Text('跳转'))])));
    if(context.mounted && picked!=null) onMove(picked);
  }

  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(ctx,box) {
    final pageLabel=(page+1).toString()+' / '+pages.toString()+(more?' +':'');
    final compact=box.maxWidth<400 || MediaQuery.textScalerOf(ctx).scale(14)>19;
    if (box.maxWidth<(clear==null?164:212)) {
      return SingleChildScrollView(scrollDirection:Axis.horizontal,child:SizedBox(width:304,
          child:RoomPager(page:page,pages:pages,onMove:onMove,more:more,busy:busy,onSize:onSize,
              size:size,choices:choices,label:label,clear:clear,jump:jump)));
    }
    return SizedBox(height:48,child:Row(children:[
      if (clear!=null) IconButton(tooltip:'退出筛选',onPressed:clear,icon:const Icon(Icons.close)),
      Expanded(child:Padding(padding:const EdgeInsets.only(left:10),
          child:Text(label,maxLines:1,overflow:TextOverflow.ellipsis))),
      if(onSize!=null && box.maxWidth>=(clear==null?224:268))
        PopupMenuButton<int>(tooltip:'每页数量',onSelected:onSize,
          itemBuilder:(_)=>[for (final n in <int>{0,...choices,if(size>0)size})
            CheckedPopupMenuItem(value:n,checked:n==size,child:Text(n==0?'自动':'每页 $n 个'))],
          child:Padding(padding:const EdgeInsets.symmetric(horizontal:8,vertical:8),
              child:compact?const Icon(Icons.format_list_numbered,size:22):
                  Text(size==0?'自动 ▾':'每页 $size 个 ▾',maxLines:1))),
      if(pages>1 || more)...[
        IconButton(tooltip:'上一页',onPressed:page>0?()=>onMove(page-1):null,
            icon:const Icon(Icons.chevron_left)),
        ConstrainedBox(constraints:BoxConstraints(maxWidth:compact?64:104),child:TextButton(
          style:TextButton.styleFrom(minimumSize:const Size(36,44),padding:const EdgeInsets.symmetric(horizontal:3)),
          onPressed:jump && pages>1?()=>_jump(ctx):null,
          child:FittedBox(fit:BoxFit.scaleDown,child:Text(pageLabel,maxLines:1)))),
        IconButton(tooltip:page+1>=pages && more?'加载下一页':'下一页',
          onPressed:page+1<pages || more && !busy?()=>onMove(page+1):null,
          icon:busy && page+1>=pages?const SizedBox.square(dimension:16,child:AstraActivity(size:16)):
              const Icon(Icons.chevron_right)),
      ],
    ]));
  });
}
