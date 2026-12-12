// Full-width search. Results, filters and the previous query are separate.
function searchModel(localStage=mode){
 const initial=['main','recent'].includes(localStage);
 return {phase:localStage,people:localStage==='people',query:initial?'':'旅行',site:-1,offline:true,sort:0,recents:['山野阿澈','手作披萨','旅行'],followed:new Set([0])}
}
function findBar(s){
 const field=row(ic('search',19)+txt(s.query||(W<355?'主播、房间或链接':'主播、直播间或粘贴链接'),'queryText cut'+(s.query?'':' muted'))+spacer+(s.query?act('close_circle','清除关键词','clearWord',18):act('clipboard','粘贴直播链接','pasteQuery',18)),'searchbox queryField');
 const top=row(act('arrow_left','返回','back')+field+btn(s.phase==='loading'?'取消':'搜索','','plain submitQuery'),'findTop');
 const scope=btn(s.site<0?'全部平台':data.platforms[s.site].name,'arrow_down_s','plain findScope');
 const filters=row(chips('直播间|主播',s.people?1:0,'findKind')+spacer+scope+act('equalizer','筛选与排序','findFilter'),'findControls');
 return box(top+filters,'findBar')
}
function findRecents(s){
 const keys=s.recents.length?row(txt('最近搜索','strong')+spacer+btn('清除','','plain clearRecents'),'findLabel')+row(s.recents.map(k=>txt(k,'opt')).join(''),'chips queryWords'):'';
 return keys+row(txt('看过的直播间','strong')+spacer+btn('全部记录','history','plain findHistory'),'findLabel')+box(many(4,i=>mediaRow(i,show(i)[2],ic('arrow_right_s',18))),'recentGrid')
}
function findSamples(s){
 const q=s.query.trim().toLowerCase(),tags=['旅行 徒步','美食','旅行 海岸','旅行','音乐','旅行 古城','旅行 海边','画画','旅行 雪山','美食','旅行 徒步','咖啡'];
 let hits=shows.map((_,i)=>i).filter(i=>(s.site<0||i%4===s.site)&&(s.offline||i!==8)&&(!q||[show(i)[1],show(i)[2],tags[i],String(10001+i)].some(w=>w.toLowerCase().includes(q))));
 if(s.sort===1)hits.reverse();
 return hits
}
function findResults(s){
 const hits=findSamples(s);
 if(!hits.length)return '';
 const title=row(txt((s.people?'相关主播':'相关直播间')+' · '+hits.length,'strong')+spacer+txt((s.offline?'包含未开播':'仅看直播')+' · '+(s.sort?'最新':'综合'),'meta'),'findSummary');
 const items=hits.map(i=>{
  const [,name,host]=show(i),followed=s.followed.has(i),platform=data.platforms[i%4].name;
  const user=avatar((i+6)%11)+col(host,platform+' · '+(i===8?'未开播':'直播中'))+btn(followed?'已关注':'关注',followed?'heart_fill':'heart_3','pale personFollow');
  const video=media(show(i)[0]+'.jpg','thumb')+col(name,host+' · '+platform+(i===8?' · 未开播':''))+ic('arrow_right_s',17);
  return '<div class="row item found" data-result="'+i+'">'+(s.people?user:video)+'</div>'
 });
 return title+box(items.join(''),'foundGrid')
}
function searchPage(s=searchModel()){
 const kind=s.people?'主播':'直播间';
 let body;
 if(s.phase==='recent')body=findRecents(s);
 else if(s.phase==='main')body=empty('search','搜索直播间和主播','输入关键词，或粘贴直播链接直接找房间。','查看最近搜索');
 else if(s.phase==='loading')body=empty('loader_4','正在搜索“'+(s.query.length>20?s.query.slice(0,19)+'…':s.query)+'”','可取消本次搜索，保留已输入的内容。');
 else if(s.phase==='error')body=empty('wifi_off','搜索服务连接失败','请检查网络，稍后再试。','重新搜索');
 else if(s.phase==='link')body=empty('links','已识别直播间链接',s.link,'进入直播间');
 else if(s.phase==='badLink')body=empty('links','暂未识别这个链接','检查地址或输入房间号。','修改关键词');
 else if(s.phase!=='empty')body=findResults(s);
 if(!body)body=empty('search','没有找到相关'+kind,'更换关键词或调整平台范围。','修改关键词');
 const state=body.startsWith('<div class="empty');
 const content=box(findBar(s)+box(body,'feed searchResults'+(state?' queryState':'')),'queryBody');
 return shell(content,wide?4:-1,'search63')
}
