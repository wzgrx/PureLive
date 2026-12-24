// Full-width search. Results, filters and the previous query are separate.
function searchModel(localStage=mode){
 const initial=['main','recent'].includes(localStage);
 return {phase:localStage,people:localStage==='people',query:initial?'':'旅行',site:-1,offline:true,sort:0,recents:['山野阿澈','手作披萨','旅行'],followed:new Set(['0/0']),excluded:new Set(),limit:6,submitted:initial?'':'旅行'}
}
function findSavedLabel(s){
 const count=findEnabled(s).length;
 return count===findPlatforms(s).length?uiText63('全部平台'):uiText63('共 {count} 个平台').replace('{count}',String(count))
}
function findHint(s){
 return s.people?uiText63('搜索主播'):uiText63('搜索或粘贴链接','nav')
}
function findBar(s){
 const field=row(ic('search',19)+txt(s.query||findHint(s),'queryText cut'+(s.query?'':' muted'))+spacer+(s.query?act('close_circle',uiText63('清空'),'clearWord',18):act('clipboard',uiText63('粘贴并打开或搜索'),'pasteQuery',18)),'searchbox queryField');
 const top=row(act('arrow_left',uiText63('返回'),'back')+field+btn(uiText63(s.phase==='loading'?'取消':'搜索'),'','plain submitQuery'),'findTop');
 const scope=btn(s.site<0?findSavedLabel(s):data.platforms[s.site].name,'arrow_down_s','plain findScope');
 const filters=row(chips([uiText63('直播间'),uiText63('主播')],s.people?1:0,'findKind')+spacer+scope+act('equalizer',uiText63('筛选与排序'),'findFilter'),'findControls');
 const show=!s.people&&['liveme','chzzk','fc2live','niconico','showroom'].includes(data.platforms[s.site]?.source_id);
 const notice=show?directoryNotice63(s.site,true):'';
 const description=notice&&s.phase!=='main'?'<div class="directoryNote63" title="'+safe(notice)+'">'+safe(notice)+'</div>':'';
 return box(top+filters+description,'findBar')
}
function findRecents(s){
 const keys=s.recents.length?row(txt('最近搜索','strong')+spacer+btn('清除','','plain clearRecents'),'findLabel')+row(s.recents.map(k=>txt(k,'opt')).join(''),'chips queryWords'):'';
 return keys+row(txt('看过的直播间','strong')+spacer+btn('全部记录','history','plain findHistory'),'findLabel')+box(many(4,i=>mediaRow(i,show(i)[2],ic('arrow_right_s',18))),'recentGrid')
}
// Preview rows are local. The platform selector mirrors HostSearch eligibility.
function findPlatforms(s){
 const hosts=new Set(['bilibili','douyu','huya','kuaishou','cc','twitch','yy','acfun','picarto','showroom','chzzk','kick','xiaohongshu','kilakila','liveme','tiktok']);
 return data.platforms.map((p,i)=>i).filter(i=>!s.people||hosts.has(data.platforms[i].source_id))
}
function findEnabled(s){
 return findPlatforms(s).filter(i=>!s.excluded.has(i))
}
function findPlatform(s,i){
 if(s.site>=0)return s.site;
 const ids=findEnabled(s);
 return ids[i%ids.length]
}
function findState(s,i){
 const id=data.platforms[findPlatform(s,i)].source_id;
 if(id==='kilakila'||id==='twitch'&&i===2)return '状态未知';
 if(['cc','twitch'].includes(id)&&i===3)return '重播';
 if(id==='baidulive'&&i===5)return '开播预告';
 if(i===5)return '状态未知';
 return i===8?'未开播':i===10?'回放':'直播中'
}
function findOrders63(){return ['智能排序','平台顺序','观众优先','粉丝优先','主播名升序','主播名降序'].map(x=>uiText63(x))}
function findFollowers63(s,i){
 const id=data.platforms[findPlatform(s,i)].source_id;
 if(['baidulive','kilakila'].includes(id))return null;
 return [23,116,2258,807,19005,42,703,68,10,833,331,501][i]??null
}
// An omitted CC heat value is distinct from its public follower count.
function findHeat63(s,i){
 const site=data.platforms[findPlatform(s,i)].source_id;
 if(site==='cc'&&[0,3,5,8].includes(i))return null;
 return [284,3540,734,1268,108,0,918,64,0,382,0,217][i]??null
}
function findMatches(s){
 if(s.site<0&&!findEnabled(s).length)return [];
 const q=(s.submitted??s.query).trim().toLowerCase(),tags=['旅行 徒步','美食','旅行 海岸','旅行','音乐','旅行 古城','旅行 海边','画画','旅行 雪山','美食','旅行 徒步','咖啡'];
 const filter=(s.filter||'').trim().toLowerCase();
 const hits=shows.map((_,i)=>i).filter(i=>{
  if(!s.offline&&['未开播','开播预告'].includes(findState(s,i)))return false;
  const [,name,host]=show(i),fields=[name,host,tags[i]||'',String(10001+i)];
  const site=data.platforms[findPlatform(s,i)].source_id;
  if(site==='bilibili'){
   if(i===8)fields.splice(0,1);
   fields.push('哔哩哔哩','B站','bilibili')
  }
  if(site==='cc')fields.push('网易 CC','网易CC');
  if(site==='baidulive'&&i===0)fields.push('家居饰品','家居日用','新中式玄关挂画');
  if(site==='baidulive'&&i===5)fields.push('新闻','社会','预告');
  if(site==='tiktok'&&i===0)fields.push('demo_trail','@demo_trail');
  if(q&&!fields.some(w=>w.toLowerCase().includes(q)))return false;
  const subject=s.scope===1?(site==='bilibili'&&i===8?'':name):s.scope===2?host:[...fields,data.platforms[findPlatform(s,i)].name].join(' ');
  return !filter||subject.toLowerCase().includes(filter)
 });
 const rank=i=>({'直播中':0,'回放':1,'重播':1,'状态未知':2})[findState(s,i)]??3;
 return hits.sort((a,b)=>{
  const state=rank(a)-rank(b);if(state)return state;
  const platform=findPlatform(s,a)-findPlatform(s,b);
  const crowd=rank(a)===0?(findHeat63(s,b)??0)-(findHeat63(s,a)??0):0;
  const fans=(findFollowers63(s,b)??-1)-(findFollowers63(s,a)??-1);
  if(s.sort===4||s.sort===5)return compareNames63(show(a)[2],show(b)[2],s.sort===5)||a-b;
  return [crowd||fans||platform,platform||crowd||fans,crowd||platform||fans,
   fans||crowd||platform][s.sort]||a-b
 })
}
function findSamples(s){
 const hits=findMatches(s);
 return hits.filter(i=>i<(s.limit??shows.length))
}
function findResults(s){
 const hits=findSamples(s),more=hits.length<findMatches(s).length;
 const next=more?row(btn('继续加载','arrow_down_s','pale findMore'),'findNext'):'';
 if(!hits.length){
  if(!more)return '';
  return box(ic('emptySearch',38)+txt('本页没有新匹配项，可继续加载','words')+next,'findSparse')
 }
 const title=row(txt((s.people?'相关主播':'相关直播间')+' · '+hits.length,'strong')+(!s.people&&hits.length>1?act('repeat','本页轮播与换台','pagePlay63',18):'')+act('bar_chart_fill','搜索结果统计','collectTotals findTotals',18)+spacer+txt('示例 · '+findOrders63()[s.sort],'meta cut'),'findSummary');
 const items=hits.map(i=>{
  const [,name,host]=show(i),site=findPlatform(s,i),platform=data.platforms[site].name;
  const followed=s.followed.has(site+'/'+i),status=findState(s,i);
  const followers=findFollowers63(s,i);
  const user=avatar((i+6)%11)+col(host,platform+' · '+status+(followers!=null?' · 粉丝 '+followers:''))+btn(followed?'已关注':'关注',followed?'heart_fill':'heart_3','pale personFollow');
  const cc=data.platforms[site].source_id==='cc';
  const alternate=cc&&findHeat63(s,i)==null&&followers!=null;
  const caption=(status==='直播中'?'':status+' · ')+(alternate?'粉丝 '+followers+' · ':'')+host+' · '+platform;
  const hostOnly=data.platforms[site].source_id==='bilibili'&&i===8;
  const video=(hostOnly?avatar((i+6)%11)+col(host,platform+' · '+status):
    media(show(i)[0]+'.jpg','thumb')+col(name,alternate?caption:host+' · '+platform+(status==='直播中'?'':' · '+status)))+ic('arrow_right_s',17);
  return '<div class="row item found" data-result="'+i+'" data-site="'+site+'">'+(s.people?user:video)+'</div>'
 });
 return title+box(items.join(''),'foundGrid')+next
}
function searchPage(s=searchModel()){
 const kind=s.people?'主播':'直播间';
 const description=!s.people&&s.site>=0?directoryNotice63(s.site,true):'';
 let body;
 if(s.phase==='recent')body=findRecents(s);
 else if(s.phase==='main')body=empty('search','搜索直播间和主播',
  data.platforms[s.site]?.source_id==='baidulive'?'输入房间号、粘贴链接，或在当前推荐中查找标题和标签。':description||'输入关键词，或粘贴直播链接直接找房间。','查看最近搜索');
 else if(s.phase==='loading')body=empty('loader_4','正在搜索“'+(s.query.length>20?s.query.slice(0,19)+'…':s.query)+'”','可取消本次搜索，保留已输入的内容。');
 else if(s.phase==='error')body=empty('loadError','搜索服务连接失败','请检查网络，稍后再试。','重新搜索');
 else if(s.phase==='link'&&(s.link==='克拉克拉 · 需在客户端核对分享页'||/^LiveMe · v-/i.test(s.link))){
  body=empty('links','已识别分享链接','尚未确认主播。可打开原网页继续。','查看分享页')
 }
 else if(s.phase==='link'&&s.link.startsWith('斗鱼 · ')){
  const demo=/^斗鱼 · lpl$/i.test(s.link),number=/^斗鱼 · [1-9][0-9]{0,17}$/.test(s.link);
  body=empty('links',demo?'斗鱼 · 房间别名示例':number?'已识别直播间链接':'斗鱼 · 待核对别名',
    demo?s.link+' → 288016':s.link,demo||number?'查看直播间示例':'如何确认')
 }
 else if(s.phase==='link')body=empty('links','已识别直播间链接',s.link,'进入直播间');
 else if(s.phase==='badLink')body=empty('links','暂未识别这个链接','检查地址或输入房间号。','修改关键词');
 else if(s.site<0&&!findEnabled(s).length)body=empty('emptySearch',uiText63('当前范围没有可搜索的平台'),uiText63('点击名称只搜该站，勾选多个平台后应用范围。'),uiText63('搜索范围'));
 else if(s.phase!=='empty')body=findResults(s);
 if(!body)body=empty('emptySearch','没有找到相关'+kind,'更换关键词或调整平台范围。','修改关键词');
 const state=body.startsWith('<div class="empty');
 const content=box(findBar(s)+box(body,'feed searchResults'+(state?' queryState':'')),'queryBody');
 return shell(content,wide?4:-1,'search63')
}
