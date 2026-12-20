part of 'main.dart';

/// All primary/secondary actions use a captured source identity. A source
/// can be replaced by import, automatic sync or another settings window
/// while an action sheet is open.
typedef _SourceSelection=({String active,String popular,String? preferred,Object? linked,bool master});

extension SourceActions on Host {
  _SourceSelection get _selection {
    final active=guide.current;
    return (active:active,popular:guide.popular,preferred:store.defaultGuide,
      linked:store.preference('selectedGuide.'+active),master:guide.master);
  }
  String _sourceLabel(BuildContext ctx,TvSourceRow row)=>
      row.builtin?ClientWords.of(ctx,row.label):row.label;

  String _sourceDetail(BuildContext ctx,TvSourceRow row,{bool full=false,_SourceSelection? snapshot}) {
    final state=snapshot??_selection;
    String text(String key)=>ClientWords.of(ctx,key);
    final kind=row.builtin?'内置':row.remote?'网络订阅':'本地文件';
    final list=row.scope;
    final counts=row.guide?text('节目')+' '+row.programmes.toString():
        text('频道')+' '+row.channels.toString();
    String? updated;
    if(full && row.updated>0 && row.updated<=8640000000000000) {
      final date=DateTime.fromMillisecondsSinceEpoch(row.updated);
      final words=MaterialLocalizations.of(ctx);
      final when=words.formatCompactDate(date)+' '+words.formatTimeOfDay(TimeOfDay.fromDateTime(date),
          alwaysUse24HourFormat:MediaQuery.alwaysUse24HourFormatOf(ctx));
      updated=ClientWords.of(ctx,'同步于 {date}',args:{'date':when});
    }
    return [
      if(row.guide)text('节目单'),
      if(!row.guide && state.active==list)text('当前列表'),
      if(!row.guide && state.popular==list)text('热门'),
      if(row.guide && state.preferred==list)text('默认节目源'),
      if(row.guide && state.active.isNotEmpty && state.linked==list)
        text('当前列表'),
      counts,
      if(full && row.guide)text('频道')+' '+row.channels.toString(),
      text(kind),
      if(row.remote && row.automatic)text('自动同步'),
      if(full && row.remote && !state.master)text('自动同步总开关已关闭'),
      ?updated,
    ].join(' · ');
  }

  Future<void> _manageSource(BuildContext context,TvSourceRow row,
      {required bool tv,required StateSetter refresh,required bool Function() busy,
       required Future<void> Function(Future<void> Function()) run}) async {
    if(!context.mounted || busy())return;
    final address=guide.sourceAddress(row);
    final id=row.scope;
    final title=_sourceLabel(context,row);
    final selected=guide.current;
    final stillCurrent=store.sourceGuard(id,guide:row.guide);
    final selection=_selection;
    String word(String name)=>ClientWords.of(context,name);

    // Do not expose a subscription URL in a title, a toast or an exception.
    // The clipboard changes only in response to its own explicit action.
    bool current() {
      if(!context.mounted || busy())return false;
      final latest=store.televisionSources().where((r)=>r.scope==id && r.guide==row.guide).firstOrNull;
      if(!stillCurrent() || latest==null || latest!=row || guide.sourceAddress(latest)!=address) {
        refresh((){});
        notice(context,word('同步设置已更改，请重新打开'));
        return false;
      }
      return true;
    }
    TvSourceChoice choice(String key,String label,IconData icon,{bool? active})=>
        (id:key,title:word(label),icon:icon,active:active);
    final external=row.guide && store.importedGuides.containsKey(id);
    final action=await showTvSourceChoices(context,television:tv,title:title,
      detail:_sourceDetail(context,row,full:true),
      choices:[
        if(!row.guide && selected!=id)choice('activate','切换',Icons.play_arrow_rounded),
        if(!row.guide && guide.popular!=id)choice('popular','在热门页显示',Icons.star_outline),
        if(!row.guide)choice('stations','管理频道',Icons.tune),
        if(external && store.defaultGuide!=id)choice('default','设为默认节目源',Icons.star_outline),
        if(external && selected.isNotEmpty && store.preference('selectedGuide.'+selected)!=id)
          choice('link','用于当前播放列表',Icons.playlist_add_check),
        if(row.remote && address!=null)...[
          choice('sync','立即同步',AstraIcons.refresh),
          choice('automatic','自动同步',Icons.sync,active:row.automatic),
          choice('copy','复制地址',Icons.copy),
        ],
        choice('remove','移除',Icons.delete_outline),
      ]);
    if(action==null || !current())return;
    try {
      if (const {'activate','popular','link','default','automatic'}.contains(action) && selection!=_selection) {
        refresh((){});
        notice(context,word('同步设置已更改，请重新打开'));
        return;
      }
      switch(action){
        case 'activate':refresh(()=>guide.select(id));
        case 'popular':refresh(()=>guide.showPopular(id));
        case 'stations':
          await _stations(context,refresh,scope:id);
        case 'default':refresh(()=>guide.prefer(id));
        case 'link':
          if(guide.current!=selected || !guide.playlists.containsKey(selected)) {
            notice(context,word('同步设置已更改，请重新打开'));
            return;
          }
          refresh(()=>guide.forList(selected,id));
        case 'automatic':
          refresh((){
            if(row.guide){guide.toggleGuide(id);}else{guide.togglePlaylist(id);}
          });
        case 'sync':
          await run(()=>guide.refreshSource(row));
        case 'copy':
          if(address==null)return;
          await Clipboard.setData(ClipboardData(text:address.toString()));
          if(context.mounted)notice(context,word('已复制地址'));
        case 'remove':
          final warning=row.guide?'仅移除节目单和对应的频道匹配，保留播放列表。':
              '移除此列表和其中的频道，保留其他列表。';
          final allowed=await confirm(context,word('移除')+' · '+title,word(warning),replacing:true);
          if(!allowed || !current())return;
          refresh((){
            if(row.guide){guide.removeGuide(id,current:stillCurrent);}else{guide.remove(id,current:stillCurrent);}
            guide.error=null;
            guide.syncReport=null;
          });
      }
    } catch (e) {
      if(context.mounted)notice(context,word(e is Failure?e.description:'操作未完成，请稍后重试'));
    }
  }
}
