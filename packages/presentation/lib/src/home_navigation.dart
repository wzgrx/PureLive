part of '../astra_presentation.dart';

const _homePages = <(String,String,IconData)>[
  ('favorites','关注',Icons.favorite_border),
  ('popular','热门',Icons.local_fire_department_outlined),
  ('areas','分区',Icons.grid_view),
  ('record','录制中心',Icons.album_outlined),
];

List<int> _savedPages(Library store) {
  final raw=store.preference('savedMenuIds');
  final slots=<int>{};
  if (raw is List) {
    for (final name in raw) {
      final n=_homePages.indexWhere((entry)=>entry.$1==name);
      if (n>=0) slots.add(n);
    }
  }
  return slots.isEmpty ? [0,1,2,3] : slots.toList();
}

class _HomePagesEditor extends StatefulWidget {
  const _HomePagesEditor(this.library);
  final Library library;
  @override
  State<_HomePagesEditor> createState()=>_HomePagesEditorState();
}

class _HomePagesEditorState extends State<_HomePagesEditor> {
  late List<int> slots=_savedPages(widget.library);
  void apply(List<int> next) {
    if (next.isEmpty) {
      notice(context,'至少保留一个首页菜单');
      return;
    }
    try {
      widget.library.setPreference('savedMenuIds',[for(final n in next) _homePages[n].$1]);
      setState(()=>slots=next);
    } catch (_) {
      notice(context,'首页菜单保存失败');
    }
  }

  void move(int from,int to) {
    if (from==to || from<0 || to<0 || from>=slots.length || to>=slots.length) return;
    final next=List.of(slots);
    next.insert(to,next.removeAt(from));
    apply(next);
  }

  Widget row(int n,int? index) {
    final item=_homePages[n];
    final title=ClientWords.of(context,item.$2,role:'nav');
    final visible=index!=null;
    final controls=Row(mainAxisSize:MainAxisSize.min,children:[
      if (index!=null) ...[
        IconButton(tooltip:ClientWords.of(context,'上移')+' · '+title,onPressed:index>0?()=>move(index,index-1):null,
          icon:const Icon(Icons.keyboard_arrow_up)),
        IconButton(tooltip:ClientWords.of(context,'下移')+' · '+title,onPressed:index+1<slots.length?()=>move(index,index+1):null,
          icon:const Icon(Icons.keyboard_arrow_down)),
      ],
      IconButton(tooltip:ClientWords.of(context,visible?'隐藏':'显示')+' · '+title,
        onPressed:()=>apply(visible?(List.of(slots)..remove(n)):[...slots,n]),
        icon:Icon(visible?Icons.visibility_outlined:Icons.visibility_off_outlined)),
    ]);
    final heading=Row(children:[
      if (index!=null) ReorderableDragStartListener(index:index,child:const SizedBox.square(
          dimension:44,child:Icon(Icons.drag_handle))) else const SizedBox(width:12),
      Expanded(child:Text(title,style:Theme.of(context).textTheme.titleSmall)),
    ]);
    return Material(key:ValueKey(item.$1),color:Colors.transparent,
      child:LayoutBuilder(builder:(ctx,box) {
        if (box.maxWidth<270 || MediaQuery.textScalerOf(ctx).scale(14)>21) {
          return Column(children:[heading,Align(alignment:Alignment.centerRight,child:controls)]);
        }
        return Row(children:[Expanded(child:heading),controls]);
      }));
  }
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    ListTile(title:const AstraText('首页菜单'),subtitle:const Text('第一项为启动页，可拖动或用箭头调整'),
        trailing:IconButton(tooltip:'恢复默认菜单',onPressed:()=>apply([0,1,2,3]),icon:const Icon(Icons.restart_alt))),
    ReorderableListView.builder(shrinkWrap:true,primary:false,physics:const NeverScrollableScrollPhysics(),
      padding:EdgeInsets.zero,buildDefaultDragHandles:false,itemCount:slots.length,
      onReorderItem:move,itemBuilder:(_,i)=>row(slots[i],i)),
    for(final i in [0,1,2,3]) if (!slots.contains(i)) row(i,null),
  ]);
}
