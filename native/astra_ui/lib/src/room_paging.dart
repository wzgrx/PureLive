part of 'following.dart';

/// Local page boundaries never advance a platform's pagination cursor.
/// With a target page count, split remainders across the first pages so
/// 16 items in 3 pages give 6, 5, 5 instead of an empty final page.
class RoomDivision {
  const RoomDivision({this.size = 0, this.count = 0});
  final int size;
  final int count;

  int pages(int total) {
    if (total <= 0) return 1;
    if (count > 0) return count > total ? total : count;
    return size < 1 ? 1 : (total + size - 1) ~/ size;
  }

  int start(int total, int index) {
    final n = pages(total);
    if (index <= 0) return 0;
    if (index >= n) return total;
    if (count <= 0) return size * index;
    final extra = total % n;
    return index * (total ~/ n) + (index < extra ? index : extra);
  }

  int pageOf(int total, int anchor) {
    if (total <= 0 || anchor <= 0) return 0;
    final n = pages(total);
    if (anchor >= total) return n - 1;
    if (count <= 0) return size < 1 ? 0 : anchor ~/ size;
    final width = total ~/ n;
    final extra = total % n;
    final first = (width + 1) * extra;
    return anchor < first ? anchor ~/ (width + 1) : extra + (anchor - first) ~/ width;
  }

  List<T> slice<T>(List<T> all, int index) {
    final page = index.clamp(0, pages(all.length) - 1);
    return all.sublist(start(all.length, page), start(all.length, page + 1));
  }
}


/// Derive pagination and tile layout from the same measured constraints.
/// A partially visible last row is useful, a completely hidden row is not.
class RoomGridSpec {
  const RoomGridSpec._(this.columns,this.width,this.height,this.gap,this.vertical,this.padding,[this.centerGap=0]);
  final double centerGap;
  final int columns;
  final double width,height,gap,vertical;
  final EdgeInsets padding;

  factory RoomGridSpec({required double available,required double tileTarget,
      required double captionHeight,required double gap,required double vertical,
      required double readability,required EdgeInsets padding,int maxColumns=7,bool compact=false,Rect? divider}) {
    if (divider!=null && maxColumns>=2) {
      final left=divider.left-padding.left-gap;
      final right=available-padding.right-divider.right-gap;
      final pane=left<right?left:right;
      if (pane>=126) {
        final perSide=RoomGridSpec(available:pane,tileTarget:tileTarget,captionHeight:captionHeight,
          gap:gap,vertical:vertical,readability:readability,padding:EdgeInsets.zero,
          compact:compact,maxColumns:maxColumns~/2);
        final edge=EdgeInsets.fromLTRB(divider.left-gap-pane,padding.top,
          available-divider.right-gap-pane,padding.bottom);
        return RoomGridSpec._(perSide.columns*2,perSide.width,perSide.height,gap,vertical,
            edge,divider.width+gap);
      }
    }
    final usable=available-padding.horizontal;
    final minimum=tileTarget<=180 && usable>=300*readability+gap?2:1;
    final count=((usable+gap)/(tileTarget*readability+gap)).floor().clamp(minimum.clamp(1,maxColumns),maxColumns);
    final width=((usable-(count-1)*gap)/count).clamp(1.0,double.infinity).toDouble();
    return RoomGridSpec._(count,width,(compact?0:width*9/16)+captionHeight,gap,vertical,padding);
  }

  int capacity(double viewport) {
    if (!viewport.isFinite) return columns;
    final rows=((viewport-padding.top)/(height+vertical)-.000001).ceil().clamp(1,100);
    return rows*columns;
  }

  static Rect? fold(BuildContext context,double width) {
    final features=MediaQuery.displayFeaturesOf(context);
    if (features.isEmpty) return null;
    final offset=AstraHomeHeader.leftInset(context);
    for (final item in features) {
      if (item.type!=DisplayFeatureType.hinge && item.type!=DisplayFeatureType.fold) continue;
      final r=item.bounds.shift(Offset(-offset,0));
      if (r.height<MediaQuery.sizeOf(context).height*.5 || r.width>=r.height ||
          r.left<144 || width-r.right<144) continue;
      return r;
    }
    return null;
  }

  SliverGridDelegate get layout=>centerGap>0?_FoldGrid(this):SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount:columns,mainAxisExtent:height,mainAxisSpacing:vertical,crossAxisSpacing:gap);
}

/// Preserve one scroll position, traversal sequence, page capacity and
/// selection model. Only the gutter at the hinge gets additional space.
class _FoldGrid extends SliverGridDelegate {
  const _FoldGrid(this.spec);
  final RoomGridSpec spec;
  @override SliverGridLayout getLayout(SliverConstraints constraints)=>
      _FoldTiles(spec,axisDirectionIsReversed(constraints.crossAxisDirection));
  @override bool shouldRelayout(_FoldGrid oldDelegate)=>spec!=oldDelegate.spec;
}

class _FoldTiles extends SliverGridRegularTileLayout {
  _FoldTiles(this.spec,bool reverse):super(crossAxisCount:spec.columns,
    mainAxisStride:spec.height+spec.vertical,crossAxisStride:spec.width+spec.gap,
    childMainAxisExtent:spec.height,childCrossAxisExtent:spec.width,reverseCrossAxis:reverse);
  final RoomGridSpec spec;
  @override SliverGridGeometry getGeometryForChildIndex(int index) {
    final tile=super.getGeometryForChildIndex(index);
    final trailing=(index%spec.columns>=spec.columns~/2)!=reverseCrossAxis;
    return SliverGridGeometry(scrollOffset:tile.scrollOffset,mainAxisExtent:tile.mainAxisExtent,
      crossAxisExtent:tile.crossAxisExtent,crossAxisOffset:tile.crossAxisOffset+(trailing?spec.centerGap:0));
  }
}


typedef PageNumberPicker = Future<int?> Function(BuildContext context, int page, int pages);

class RoomPager extends StatelessWidget {
  const RoomPager({super.key,required this.page,required this.pages,required this.onMove,
    this.more=false,this.busy=false,this.onSize,this.size=0,this.choices=const [],
    this.label='',this.clear,this.jump=true,this.pickPage});
  final PageNumberPicker? pickPage;
  final int page,pages,size;
  final bool more,busy,jump;
  final List<int> choices;
  final String label;
  final VoidCallback? clear;
  final ValueChanged<int> onMove;
  final ValueChanged<int>? onSize;

  // The picker may outlive a resize or an asynchronous page append.
  // Route the index through the current division, never a captured closure.
  void _moveFromPicker(BuildContext context,int? index) {
    if (index==null || !context.mounted || ModalRoute.isCurrentOf(context)==false) return;
    final current=context.widget;
    if (current is RoomPager && current.jump && current.label==label &&
        current.page==page && index>=0 && index<current.pages) {
      current.onMove(index);
    }
  }

  Future<void> _jump(BuildContext context) async {
    final picker = pickPage;
    if (picker != null) {
      final index = await picker(context,page,pages);
      _moveFromPicker(context,index);
      return;
    }
    var number=page+1;
    final picked=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,draw) {
        void submit() {
          if (number>=1 && number<=pages && ModalRoute.isCurrentOf(ctx)==true) Navigator.pop(ctx,number-1);
        }
        return AlertDialog(scrollable:true,title:const AstraText('选择页码'),
        content:TextFormField(initialValue:(page+1).toString(),autofocus:true,
          keyboardType:TextInputType.number,textInputAction:TextInputAction.go,
          decoration:InputDecoration(labelText:'1 – $pages'),
          onChanged:(v)=>draw(()=>number=int.tryParse(v.trim())??0),
          onFieldSubmitted:(_)=>submit()),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:number>=1 && number<=pages?submit:null,
              child:const AstraText('确定'))]);
      }));
    _moveFromPicker(context,picked);
  }

  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(ctx,box) {
    final pageLabel=(page+1).toString()+' / '+pages.toString()+(more?' +':'');
    final compact=box.maxWidth<400 || MediaQuery.textScalerOf(ctx).scale(14)>19;
    String word(String key)=>ClientWords.of(ctx,key);
    String quantity(int n)=>n==0?word('自动'):word('每页')+' '+n.toString();
    final minimum=(onSize==null?164:224)+(clear==null?0:48);
    if (box.maxWidth<minimum) {
      return SingleChildScrollView(scrollDirection:Axis.horizontal,child:SizedBox(width:304,
          child:RoomPager(page:page,pages:pages,onMove:onMove,more:more,busy:busy,onSize:onSize,
              size:size,choices:choices,label:label,clear:clear,jump:jump,pickPage:pickPage)));
    }
    return SizedBox(height:48,child:Row(children:[
      if (clear!=null) IconButton(tooltip:'退出筛选',onPressed:clear,icon:const Icon(Icons.close)),
      Expanded(child:Padding(padding:const EdgeInsets.only(left:10),
          child:Text(label,maxLines:1,overflow:TextOverflow.ellipsis))),
      if(onSize!=null)
        PopupMenuButton<int>(tooltip:word('每页数量选项'),onSelected:(n) {
            if (!context.mounted || ModalRoute.isCurrentOf(context)==false) return;
            final current=context.widget;
            if (current is RoomPager && current.size!=n &&
                (n==0 || current.choices.contains(n))) current.onSize?.call(n);
          },
          itemBuilder:(_)=>[for (final n in <int>{0,...choices,if(size>0)size})
            CheckedPopupMenuItem(value:n,checked:n==size,child:Text(quantity(n)))],
          child:Padding(padding:const EdgeInsets.symmetric(horizontal:8,vertical:8),
              child:compact?const Icon(Icons.format_list_numbered,size:22):
                  ConstrainedBox(constraints:BoxConstraints(maxWidth:box.maxWidth*.34),
                      child:Row(mainAxisSize:MainAxisSize.min,children:[
                        Flexible(child:Text(quantity(size),maxLines:1,overflow:TextOverflow.ellipsis)),
                        const Icon(Icons.arrow_drop_down_rounded,size:18),
                      ])))),
      if(pages>1 || more)...[
        IconButton(tooltip:word('上一页'),onPressed:page>0?()=>onMove(page-1):null,
            icon:const Icon(Icons.chevron_left)),
        ConstrainedBox(constraints:BoxConstraints(maxWidth:compact?64:104),child:TextButton(
          style:TextButton.styleFrom(minimumSize:const Size(36,44),padding:const EdgeInsets.symmetric(horizontal:3)),
          onPressed:jump && pages>1?()=>_jump(context):null,
          child:FittedBox(fit:BoxFit.scaleDown,child:Text(pageLabel,maxLines:1)))),
        IconButton(tooltip:word(page+1>=pages && more?'加载下一页':'下一页'),
          onPressed:page+1<pages || more && !busy?()=>onMove(page+1):null,
          icon:busy && page+1>=pages?const SizedBox.square(dimension:16,child:AstraActivity(size:16)):
              const Icon(Icons.chevron_right)),
      ],
    ]));
  });
}
