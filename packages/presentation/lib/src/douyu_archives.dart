part of '../astra_presentation.dart';

// A creator's VOD uid is not a live room number. This transient value is
// scoped to the archive sheet and must never replace the return-to-live room.
Room? _ownerOfRecording(Room item) {
  if (item.id.source!='replay') return null;
  final source=item.id.value.split(':').first;
  if (source=='bilibili' && !item.fromArchive) return null;
  if (!const {'huya','bilibili','douyu','chzzk','soop'}.contains(source)) return null;
  final id=item.userId;
  if (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(id)) return null;
  if (source=='huya' && !RegExp(r'^[1-9]\d{0,18}$').hasMatch(id) ||
      source=='douyu' && (id=='0' || !RegExp(r'^[a-zA-Z0-9]+$').hasMatch(id))) return null;
  final key=source=='soop' || source=='chzzk'?id:'video-'+id;
  return Room(RoomId(source,key),userId:id,name:item.name,title:'主播回放');
}

enum _DouyuView { creator, featured, query, uploads, history }

extension _DouyuArchiveActions on _ArchivesState {
  bool get _local=>site=='douyu' && _view==_DouyuView.history;
  bool get _needsCreator=>owner==null && (site!='douyu' || _view==_DouyuView.creator ||
      _view==_DouyuView.uploads);

  String _heading() {
    if (site!='douyu') return _catalog?.resolvedOwner?.name??owner?.name??'';
    return switch (_view) {
      _DouyuView.featured=>ClientWords.of(context,'回放推荐'),
      _DouyuView.history=>ClientWords.of(context,'回看记录'),
      _DouyuView.query=>_term,
      _=>_catalog?.resolvedOwner?.name??owner?.name??'',
    };
  }

  ArchiveCatalog? _buildCatalog() {
    if (_needsCreator) return null;
    if (site=='douyu') {
      switch(_view) {
        case _DouyuView.history:
          final db=widget.services.library;
          final visits=db is DouyuWatchLog?(db as DouyuWatchLog).douyuVisits():
              [for (final item in db.history) (room:item,seen:null)];
          return ArchiveCatalog.history(api,visits);
        case _DouyuView.query:
          return ArchiveCatalog.douyu(api,DouyuListing(query:_term,uploads:_uploads));
        case _DouyuView.featured:
          return ArchiveCatalog.douyu(api,const DouyuListing());
        case _DouyuView.uploads:
          return ArchiveCatalog.douyu(api,DouyuListing(author:owner,uploads:true));
        case _DouyuView.creator:break;
      }
    }
    return ArchiveCatalog(api,owner!);
  }

  void _openView(_DouyuView view,{Room? creator,String term='',bool uploads=false}) {
    if (!mounted || _opening || site!='douyu') return;
    if (creator==null && view==_view && term==_term && uploads==_uploads) return;
    _view=view;
    _term=term;
    if (view==_DouyuView.query) _lastDouyuSearch=term;
    _uploads=uploads;
    if (creator!=null) {
      owner=creator;
      if (widget.services.televisionLayout) _reveal(_chooseFocus);
    }
    keyword.clear();
    dates=null;
    newest=true;
    unawaited(load(reset:true));
  }

  Future<void> _searchDouyu() async {
    final request=_request;
    final entry=await showDialog<String>(context:context,
        builder:(_)=>_DouyuSearchPrompt(_lastDouyuSearch));
    if (!mounted || !_currentChoice(request) || site!='douyu' ||
        entry==null || entry.isEmpty) return;
    await _submitDouyu(entry);
  }

  Future<void> _submitDouyu(String entry) async {
    if (!panelVisible || _opening || site!='douyu') return;
    // A bare VOD hash is meaningful only in this dedicated search field.
    // General room search must not turn a long number into a recording.
    final target=RegExp(r'^[a-zA-Z0-9]{16}$').hasMatch(entry)
        ?Room(RoomId('replay','douyu:'+entry),name:'斗鱼',title:'直播回放',status:Broadcast.replay)
        :widget.services.catalog.identify(entry);
    if (target!=null && target.id.source=='replay' && target.id.value.startsWith('douyu:')) {
      await _playArchive(target);
      return;
    }
    // A scheme-less room link or a PureLive share is not a search term.
    if (entry.length>120 || entry.contains('://') || SharedText.envelope(entry) ||
        widget.services.extractLinks(entry).isNotEmpty || RoomShare.parse(entry).isNotEmpty) {
      notice(context,ClientWords.of(context,'请输入关键词或斗鱼视频链接'));
      return;
    }
    if (_view==_DouyuView.query && _term==entry) {
      await load(reset:true);
      return;
    }
    _openView(_DouyuView.query,term:entry,uploads:_view==_DouyuView.uploads || _uploads);
  }

  Room? _creatorFor(Room item) {
    // Reopening a selected recording must follow its actual video author.
    // A live room alias can move, and Douyu's owner_uid is not the up_id.
    if (site=='huya' || site=='douyu' && (_view==_DouyuView.creator || _view==_DouyuView.uploads)) {
      return _ownerOfRecording(item)??_catalog?.resolvedOwner??owner;
    }
    if (site!='douyu') return _catalog?.resolvedOwner??owner;
    return _ownerOfRecording(item);
  }

  Widget _douyuBar() {
    final searching=_view==_DouyuView.query;
    Widget choice(String label,bool active,VoidCallback onTap,{IconData? icon}) =>
        ChoiceChip(label:AstraText(label),selected:active,showCheckmark:false,
          avatar:icon==null?null:Icon(icon,size:18),onSelected:(_)=>onTap());
    return Padding(padding:const EdgeInsets.only(top:4,bottom:6),
      child:SingleChildScrollView(scrollDirection:Axis.horizontal,
        child:Row(spacing:7,children:[
          choice('回放推荐',_view==_DouyuView.featured,()=>_openView(_DouyuView.featured)),
          choice('回看记录',_local,()=>_openView(_DouyuView.history),icon:Icons.history),
          choice('搜索斗鱼',searching,_searchDouyu,icon:AstraIcons.search),
          if (searching) ...[
            choice('回放',!_uploads,()=>_openView(_DouyuView.query,term:_term)),
            choice('投稿视频',_uploads,()=>_openView(_DouyuView.query,term:_term,uploads:true)),
          ],
          if (owner!=null) ...[
            choice('主播回放',_view==_DouyuView.creator,()=>_openView(_DouyuView.creator)),
            choice('主播投稿',_view==_DouyuView.uploads,()=>_openView(_DouyuView.uploads)),
          ],
        ])));
  }

  Widget _byline(Room item) {
    final who=_creatorFor(item);
    final name=Text(item.name,maxLines:1,overflow:TextOverflow.ellipsis,
        style:Theme.of(context).textTheme.bodySmall);
    if (site!='douyu' || who==null ||
        _view==_DouyuView.creator || _view==_DouyuView.uploads) return name;
    final view=_view==_DouyuView.query && _uploads?_DouyuView.uploads:_DouyuView.creator;
    return TextButton(onPressed:(){
        if (panelVisible && _catalog?.contains(item)==true) _openView(view,creator:who);
      },
        style:TextButton.styleFrom(padding:EdgeInsets.zero,alignment:Alignment.centerLeft),
        child:Row(children:[Flexible(child:name),const Icon(Icons.chevron_right,size:18)]));
  }
}

/// Remote text is a draft in this specific public search field. Only the
/// explicit submit action runs the platform search.
class _DouyuSearchPrompt extends StatefulWidget {
  const _DouyuSearchPrompt(this.initial);
  final String initial;
  @override State<_DouyuSearchPrompt> createState()=>_DouyuSearchPromptState();
}

class _DouyuSearchPromptState extends State<_DouyuSearchPrompt> {
  final _focus=FocusNode(debugLabel:'Douyu public video search');
  late final _text=TextEditingController(text:widget.initial);
  void _apply() {
    if (!mounted || ModalRoute.isCurrentOf(context)!=true) return;
    Navigator.pop(context,_text.text.trim());
  }
  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final title=ClientWords.of(context,'搜索斗鱼');
    return _PlaybackChoices(title,AlertDialog(
      scrollable:true,title:Text(title),
      content:TextField(controller:_text,focusNode:_focus,autofocus:true,
        decoration:InputDecoration(hintMaxLines:2,hintText:ClientWords.of(context,'关键词、16 位视频编号或斗鱼视频链接')),
        textInputAction:TextInputAction.search,onSubmitted:(_)=>_apply()),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const AstraText('取消')),
        FilledButton(onPressed:_apply,child:const AstraText('搜索')),
      ],
    ),input:_focus,editor:_text,onSubmit:_apply);
  }
}
