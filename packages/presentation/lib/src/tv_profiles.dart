part of '../astra_presentation.dart';

extension _TvMediaProfiles on _TvMediaState {
  String _profileLine(MediaProfile profile) {
    final followers=profile.followers,score=profile.score;
    return [
      if (followers!=null) ClientWords.of(context,'粉丝 {count}',args:{'count':followers.toString()}),
      if (score!=null) ClientWords.of(context,'评分 {score}',args:{'score':score.toStringAsFixed(1)}),
      ...profile.tags,
    ].join('  ·  ');
  }

  Future<void> _overviewFor(MediaFolder at) async {
    final profile=at.profile;
    if (profile==null || folder!=at || at.generation!=feed.api.viewerGeneration) return;
    final line=_profileLine(profile),services=widget.s;
    await showDialog<void>(context:context,builder:(_)=>_TvProfileDialog(
        services,profile,line,at.view==MediaSection.author));
    if (mounted && folder==at) widget.focus.requestFocus();
  }

  Future<void> _otherSeason(MediaFolder at) async {
    final options=at.profile?.related.entries.toList();
    if (options==null || options.isEmpty) return;
    final i=await _systemChoice(context,true,ClientWords.of(context,'其他季度'),
        [for (final option in options) option.value]);
    if (!mounted || folder!=at || i==null || at.generation!=feed.api.viewerGeneration) return;
    widget.focus.requestFocus();
    feed.otherSeason(options[i].key);
  }

  bool? _followed(MediaFolder at) {
    if (music && at.view==MediaSection.author) return book.artists.containsKey(at.query);
    return feed.followed;
  }

  String _profileTitle(MediaFolder at) {
    final name=at.profile?.name;
    return name!=null && name.isNotEmpty?name:at.title;
  }

  String _followLabel(MediaFolder at,bool? value) {
    if (at.view==MediaSection.season) return value==null?'追番设置':value?'取消追番':'追番';
    if (music) return value==true?'取消关注歌手':'关注歌手';
    return value==null?'关注设置':value?'取消关注创作者':'关注创作者';
  }

  Future<void> _followPage(MediaFolder at,bool? displayed) async {
    final browser=feed;
    bool current()=>mounted && feed==browser && folder==at &&
        at.generation==browser.api.viewerGeneration && ModalRoute.of(context)?.isCurrent==true;
    if (_managing || !current() || _followed(at)!=displayed) return;
    final title=_profileTitle(at);
    final season=at.view==MediaSection.season;
    _managing=true;
    try {
      if (music && !season) {
        if (!book.followArtist(at.query,title)) notice(context,ClientWords.of(context,'关注列表未更新'));
        browser.artistsChanged();
        if (current()) _musicChanged();
        return;
      }
      bool want;
      if (displayed==null) {
        final selected=await _systemChoice(context,true,title,[
          ClientWords.of(context,'取消'),ClientWords.of(context,_followLabel(at,false)),
          ClientWords.of(context,_followLabel(at,true)),
        ],info:ClientWords.of(context,'未获取到关注状态，请选择要执行的操作。'));
        if (!current() || selected==null || selected==0) return;
        want=selected==1;
      } else {
        want=!displayed;
      }
      final action=season?(want?FilmAction.subscribe:FilmAction.unsubscribe):
          (want?FilmAction.follow:FilmAction.unfollow);
      final ok=await _confirmFilm(context,browser.api.films,at.generation,action,at.query,title,
          label:ClientWords.of(context,_followLabel(at,!want)));
      if (ok && mounted && feed==browser) browser.confirmFollow(at,want);
    } catch (error) {
      if (current()) notice(context,error is Failure?error.description:ClientWords.of(context,'关注列表未更新'));
    } finally {
      _managing=false;
      if (current()) widget.focus.requestFocus();
    }
  }

  List<_ShelfAction> _profileActions(MediaFolder at) {
    if (at.generation!=feed.api.viewerGeneration ||
        at.view!=MediaSection.author && at.view!=MediaSection.season) return const [];
    final selected=_followed(at);
    final profile=at.profile;
    return [
      _action(ClientWords.of(context,_followLabel(at,selected)),()=>_followPage(at,selected),active:selected==true,id:'profile.follow'),
      if (profile!=null && (profile.summary.isNotEmpty || profile.picture!=null || _profileLine(profile).isNotEmpty))
        _action(ClientWords.of(context,at.view==MediaSection.author?'作者资料':'剧集简介'),()=>_overviewFor(at)),
      if (at.view==MediaSection.season && profile!=null && profile.related.isNotEmpty)
        _action(ClientWords.of(context,'其他季度'),()=>_otherSeason(at)),
    ];
  }
}

class _TvProfileDialog extends StatefulWidget {
  const _TvProfileDialog(this.s,this.profile,this.line,this.creator);
  final Services s;
  final MediaProfile profile;
  final String line;
  final bool creator;
  @override
  State<_TvProfileDialog> createState()=>_TvProfileDialogState();
}

class _TvProfileDialogState extends State<_TvProfileDialog> {
  final scroll=ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  KeyEventResult _read(FocusNode node,KeyEvent event) {
    final key=event.logicalKey;
    if (key!=LogicalKeyboardKey.arrowDown && key!=LogicalKeyboardKey.arrowUp) return KeyEventResult.ignored;
    if (event is! KeyUpEvent && !event.synthesized && ModalRoute.isCurrentOf(context)!=false &&
        scroll.hasClients && scroll.position.hasContentDimensions) {
      final area=scroll.position;
      final step=area.viewportDimension*.66*(key==LogicalKeyboardKey.arrowDown?1:-1);
      scroll.jumpTo((area.pixels+step).clamp(0.0,area.maxScrollExtent).toDouble());
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final profile=widget.profile;
    final menu=_tvMenuText(context);
    final unit=_tvMenuUnit(context);
    final close=_TvRow('返回',()=>Navigator.pop(context),autofocus:true,translate:true);
    final body=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if (profile.picture!=null)
        ClipRRect(borderRadius:BorderRadius.circular(widget.creator?38:12),
          child:SizedBox(width:widget.creator?76:168,height:widget.creator?76:96,
            child:_VisibleCover(widget.s.covers,profile.picture,400))),
      const SizedBox(height:10),
      Text(profile.name,style:_tvMenuHeading(context)),
      if (widget.line.isNotEmpty) Padding(padding:const EdgeInsets.only(top:8),
        child:Text(widget.line,style:_tvMenuDetail(context))),
      if (profile.summary.isNotEmpty) Padding(padding:const EdgeInsets.only(top:14),
        child:Text(profile.summary,style:menu.copyWith(height:1.55,fontWeight:FontWeight.w400))),
    ]);
    Widget reading(Widget content)=>Scrollbar(controller:scroll,thumbVisibility:true,
      child:SingleChildScrollView(controller:scroll,padding:const EdgeInsetsDirectional.only(end:16,bottom:14),
        child:content));
    return Dialog(backgroundColor:_tvPanel,child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:680,maxHeight:540),
      child:Focus(canRequestFocus:false,onKeyEvent:_read,child:Padding(padding:const EdgeInsets.all(18),
        child:LayoutBuilder(builder:(_,bounds) {
          // Reserve a two-line action and at least two lines of readable
          // content. Otherwise move the action into the scroll surface.
          if (bounds.maxHeight<32+4*unit*(menu.height??1.4)) {
            return reading(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[close,body]));
          }
          return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,
            children:[Flexible(child:reading(body)),close]);
        })))));
  }
}
