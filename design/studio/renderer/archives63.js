// Replay and public video have different sources and search scopes.
function arData63(){
 const catalog=part==='VideoCatalog',player=part==='ArchivePlayer',site=part==='DouyuVod'?1:2;
 return {catalog,player,site:catalog||player?0:site,cue:1,bullet:true,stage:mode,seed:0,range:0,sort:false,order:0,ordering:false,date:false,custom:false,from:'',to:'',batch:0,series:1,duView:0,duUploads:false,remoteTerm:'',pageSize:12,scanOff:false,keyword:'',lookup:'',scene:0,marks:{0:1112},auto:true,menu:'',initial:mode,paused:mode==='paused',full:land||mode==='full'||mode==='clean',clean:mode==='clean',pos:mode==='seek'?1620:1112,speed:1,quality:'1080P',follow:true,comments:false,folded:false,lines:[],overlay:true,copy:false,header:part==='ReplayArchives'}
}
const arDays63=['全部日期','今天','昨天','近 3 天','近 7 天','近 30 天','近 90 天','近 365 天','今年','去年全年','自定义日期'];
const arOrder63=['平台顺序','最新发布','最早发布','时长从长到短','时长从短到长','作者名称升序','作者名称降序'];
function arLabels63(){return arOrder63.map((title,i)=>(i===0?uiText63('默认')+' · ':'')+uiText63(title))}
function arCount63(count,matched){
 return uiText63('已加载 {count} 个视频 · 符合 {matched} 个').replace('{count}',count).replace('{matched}',matched)
}
function arIso63(i){
 const t=new Date(),d=new Date(t.getFullYear(),t.getMonth(),t.getDate()-i);
 return [d.getFullYear(),String(d.getMonth()+1).padStart(2,'0'),String(d.getDate()).padStart(2,'0')].join('-')
}
const arSpeed63=[.25,.5,.75,1,1.25,1.5,1.75,2,2.5,3,3.5,4];
function arClock63(v){
 const digits=n=>String(Math.floor(n)).padStart(2,'0');
 return (v>=3600?Math.floor(v/3600)+':':'')+digits(v/60%60)+':'+digits(v%60)
}
function arStep63(k,s,extra=''){return '<div class="row item '+extra+'" data-ar-choice="'+safe(k)+'">'+s+'</div>'}
const replayGroups63=['全部合集','户外旅行','雪山徒步','城市漫游'];
function arCatalogOptions63(s){
 if(s.catalog)return '';
 if(s.site===0){
  const value=replayGroups63[s.series];
  return row(btn(value,'list_unordered','plain arSeries')+spacer+act('arrow_down_s','回放合集','arSeries'),'arSelection')+
    (s.seriesOpen?chips(replayGroups63,s.series,'arPeriods arGroupOptions'):'')
 }
 if(s.site!==1)return '';
 const nav=chips(['回放推荐','回看记录','搜索斗鱼','主播回放','主播投稿'],s.duView,'arPeriods arDuViews');
 const toggle=s.duView===2?chips(['回放','投稿视频'],s.duUploads?1:0,'arPeriods arDuTypes'):'';
 return nav+toggle
}
// A title and its parts have separate identities. The preview never reads
// client history, even when the editor is opened from a local installation.
// These two video-only sites have no live platform or channel badge.
const arExtraSites63=new Map([[101,{source_id:'kwai',name:'Kwai'}],[102,{source_id:'instagram',name:'Instagram'}]]);
function arPlatform63(site){return arExtraSites63.get(site)??data.platforms[site]}
function arCategories63(s){
 switch(arVodSite63(s.site)){
  case 'youtube':return ['游戏热门','创作者精选','Shorts'];
  case 'douyu':return ['游戏推荐','户外','音乐'];
  case 'kwai':return ['影视','喜剧','生活记录','体育'];
  case 'tiktok':case 'instagram':return ['探索','#旅行','#生活'];
  default:return ['热门','#旅行','#生活']
 }
}
function arVideoCount63(s){
 return arVodSite63(s.site)==='youtube'&&s.seed===2?8:36-s.batch*12
}
function arVideoSeconds63(s,i){
 i+=s.batch*12;
 if(arVodSite63(s.site)==='youtube')return s.seed===2?22+i%8*4:i===0?45:198+i*37;
 return 192+i*43
}
function arVideoTitle63(s,i){
 const n=s.batch*12+i,source=arVodSite63(s.site);
 const name=show((n+s.seed*4)%12)[1];
 const suffix=n>=12?' · 第 '+(1+Math.floor(n/12))+' 期':'';
 if(source==='youtube'&&s.seed===2)return 'Shorts · '+name+suffix;
 return name+suffix
}
// The first Bilibili sample preserves a watch mark on the same episode
// while the catalogue moves it from position two to three on a revisit.
function arPartOrder63(entry){
 if(entry?.multi===false)return [entry.scene];
 return entry?.reordered?[0,2,1,3,4,5,6]:[0,1,2,3,4,5,6]
}
function arStepNumber63(entry,scene){
 return arPartOrder63(entry).indexOf(scene)+1
}
function arNextPart63(entry,scene){
 const order=arPartOrder63(entry),at=order.indexOf(scene);
 return at<0?null:order[at+1]??null
}
function arRecord63(s,i){
 const local=s.site===1&&s.duView===1;
 const key=s.catalog?JSON.stringify(['videos',s.site,s.seed,s.batch*12+i]):JSON.stringify([s.site,s.catalog,s.site===0?s.series:s.site===1?s.duView:s.batch,
  s.site===1&&s.duView===2?s.remoteTerm:s.site===1&&s.duView<2?'':s.creatorKey||'',s.site===1&&s.duUploads,i]);
 s.journal??=Object.create(null);
 if(!s.journal[key]){
  const multi=!s.catalog&&(s.site===0||s.site===1&&!s.duUploads||/soop/i.test(data.platforms[s.site]?.name||''));
  const initial=s.catalog||s.site===1&&s.cleared?0:local?[1112,516,180][i]||0:i===0?1112:0;
  const scene=multi&&initial?1:0;
  s.journal[key]={scene,multi,marks:{[scene]:initial}};
  if(s.catalog)Object.assign(s.journal[key],{
   video:true,seconds:arVideoSeconds63(s,i),name:arVideoTitle63(s,i),shelf:arCategories63(s)[s.seed]
  })
 }
 return s.journal[key]
}
function arCards63(s){
 const c=s.catalog,cols=W<560?2:W<885?3:W<1120?4:W<1380?5:6,loading=s.stage==='loading',bad=s.stage==='error',q=s.keyword.trim().toLowerCase();
 const local=!c&&s.site===1&&s.duView===1;
 const jd=!c&&arVodSite63(s.site)==='jdlive';
 const total=c?arVideoCount63(s):jd?10:local?(s.cleared?0:3):s.site===1&&s.duView===0?12:36;
 const count=Math.min(total,s.pageSize);
 const further=!loading&&s.stage==='main'&&count<total;
 const offset=!c&&s.site===0?s.series*3:!c&&s.site===1?s.duView*2+(s.duUploads?1:0):c?s.seed*4:s.batch*4;
 const ref=i=>(i+offset)%12;
 const presenters=i=>!c&&s.site===1&&s.duView>=3&&s.selectedHost?s.selectedHost:jd?'耳朵电台':show(ref(i))[2];
 const titleFor=i=>c?arVideoTitle63(s,i):jd?['探店 · 我的音乐角落','桌面音箱怎么摆','夜晚的黑胶唱片','家庭影院试听','木吉他与人声','收纳我的唱片','周末音乐分享','耳机选购问答','钢琴与小提琴','入门音响搭配'][i]:show(ref(i))[1]+(i>=12?' · 第 '+(1+Math.floor(i/12))+' 期':'');
 const rows=Array.from({length:count},(_,i)=>i).filter(i=>{
  const day=Number([999,1,2,3,7,30,90,365][s.range]);
  const stamp=arIso63(i),year=Number(arIso63(0).slice(0,4));
  const ok=c?true:s.range===2?i===1:
    s.range===8?stamp.startsWith(String(year)):s.range===9?stamp.startsWith(String(year-1)):
    s.range===10?stamp>=s.from&&stamp<=s.to:i<day;
  const label=[titleFor(i),presenters(i)].join(' ').toLowerCase();
  const remote=!c&&s.site===1&&s.duView===2?s.remoteTerm:'';
  return ok&&(q+' '+remote).trim().toLowerCase().split(/\s+/).every(term=>label.includes(term))
 });
 const scan=!c&&further&&!!(q||s.range)&&rows.length<30&&!s.scanOff;
 const footer=further?row(btn(c?uiText63(rows.length?'加载更多':'在下一批中继续筛选'):'加载下一页','arrow_down_s','plain arScan')+
  '<span data-ar-page="'+(scan?'scan':'scroll')+'"></span>','arFooter'):'';
 if(c&&s.order)rows.sort((a,b)=>s.order>=5?compareNames63(presenters(a),presenters(b),s.order===6):
    (s.order===1||s.order===4?a-b:b-a));
 if(!c&&s.sort)rows.reverse();
 if(s.stage==='empty'||!rows.length||bad){
  return box(box(ic(bad?'wifi_off':c?'film':'history',26),'halo')+txt(bad?(c?'视频列表加载失败':'回放加载失败'):c?'没有匹配的视频':local&&s.cleared?'本机暂无斗鱼回看记录':further?'已加载的回放中没有匹配项':'未找到符合条件的回放','strong')+
    txt(bad?'检查网络后重试，保留当前筛选。':c?'换个分类或清空关键词。':'试试全部日期或更短的关键词。','words muted')+
    btn(bad?'重试':local&&s.cleared?'回放推荐':c&&!q?'刷新当前分类':'清空筛选',bad||c&&!q?'refresh':'close','pale arReset'),'arNotice')+footer
 }
 const list=(loading?Array.from({length:cols*2},(_,i)=>i):rows).map(i=>{
  if(loading)return box(box('','arDummy')+box('','arLine')+box('','arLine arShort'),'arSkeleton');
  const [file]=show(ref(i)),name=titleFor(i),nick=presenters(i);
  const time=c?arClock63(arVideoSeconds63(s,i)):i?arClock63(3681+i*112):'45:00';
  const entry=arRecord63(s,i),seen=entry.marks[entry.scene]||0;
  const note=entry.multi?'上次看到第 '+arStepNumber63(entry,entry.scene)+' 段 · ':'上次看到 ';
  const known=!jd&&(!c||arVodSite63(s.site)!=='kwai');
  const resume=seen>0?note+arClock63(seen):'';
  const caption=[c?resume:'',known?time:''].filter(Boolean).join(' / ');
  const compact=(entry.multi?'#'+arStepNumber63(entry,entry.scene)+' · ':'')+arClock63(seen);
  const stamp=!c&&resume?'<span class="arLastSeen" aria-label="'+safe(resume)+'">'+txt(resume,'arLong')+txt(compact,'arCompact')+'</span>':'';
  const bar=c&&known&&seen>0?'<span class="arWatched" style="width:'+Math.min(100,100*seen/entry.seconds)+'%"></span>':'';
  const thumb=box(media(file+'.jpg','film')+stamp+(caption?txt(caption,'arStamp'):'')+bar,'arPhoto');
  const card='<div class="card arCard" data-ar-i="'+i+'" data-ar-cover="'+ref(i)+'">'+thumb+txt(name,'arName');
  if(!c&&s.site===1&&s.duView<3){
   const target=s.duView===2&&s.duUploads?'主播投稿':'主播回放';
   const by='<button type="button" class="btn plain arAuthor" data-author="'+safe(nick)+'" aria-label="'+safe(nick+' · '+target)+'">'+txt(nick,'arBy')+ic('arrow_right_s',16)+'</button>';
   return box(card+txt(arIso63(i),'arBy')+'</div>'+by,'arCreatorCard')
  }
  return card+txt(c?arPlatform63(s.site).name+' · '+nick:arIso63(i)+' · '+nick,'arBy')+'</div>'
 }).join('');
 return (loading?row(ic('loader_4',17)+txt(c?uiText63('正在加载视频'):'正在加载回放'),'arRead'):row(txt(c?arCount63(count,rows.length):'已加载 '+count+' 条 · 符合 '+rows.length+' 条')+spacer+txt(c?uiText63(arOrder63[s.order]):(s.sort?'最早在前':'最近在前')),'arRead'))+
  '<div class="arGrid" style="--num:'+cols+'">'+list+'</div>'+(loading?'':footer||txt('已显示全部内容','arEnd'))
}
// Use local calendar fields. Never convert a midnight through UTC.
function arCalendarBounds63(s){
 const slot=s.calendarStep??0,side=Math.floor(slot/3),field=slot%3;
 const high=arIso63(0).split('-').map(Number);
 const low=(side?s.dateDraft[0]:'2000-01-01').split('-').map(Number);
 const parts=s.dateDraft[side].split('-').map(Number);
 const [y,m]=parts;
 const min=field===0?low[0]:y!==low[0]?1:field===1?low[1]:m===low[1]?low[2]:1;
 const max=field===0?high[0]:field===1?(y===high[0]?high[1]:12):
  y===high[0]&&m===high[1]?high[2]:new Date(y,m,0).getDate();
 return {field,side,min,max,parts}
}
function arTvCalendar63(s){
 const {side,field,min,max,parts}=arCalendarBounds63(s);
 const numbers=Array.from({length:max-min+1},(_,i)=>field===0?max-i:min+i);
 const name=['开始日期','结束日期'][side];
 return box(row(txt(name+' · '+s.dateDraft[side],'strong')+spacer+btn('取消','','plain arDateClose'))+
  box(numbers.map(value=>'<div role="button" data-ar-value="'+value+'" class="btn arCalChoice '+
    (parts[field]===value?'pale':'plain')+'">'+value+['年','月','日'][field]+'</div>').join(''),'arDayFields'),'arCalendar arTvDate')
}
function arShelf63(s=arData63()){
 const c=s.catalog;
 const title=s.tvShelf&&s.duView===3&&s.selectedHost?s.selectedHost+' · 主播回放':c?'热门视频':part==='DouyuVod'?'斗鱼视频':part==='HuyaArchives'?'虎牙回放':'直播回放';
 const jd=data.platforms.findIndex(item=>item.source_id==='jdlive');
 const sites=c?[0,2,1,4,3,15,23,22,101,102]:[2,1,0,7,19,jd].filter(id=>id>=0);
 const compact=W<720,slots=W<355?2:3,short=compact&&!s.moreSites;
 const visibleSites=short&&!sites.slice(0,slots).includes(s.site)?[s.site,...sites.slice(0,slots-1)]:short?sites.slice(0,slots):sites;
 const tabs=c||s.header?row(visibleSites.map(i=>'<div data-source="'+i+'" class="btn arSite '+(i===s.site?'pale':'plain')+'">'+(arExtraSites63.has(i)?ic('film',17):logo(i))+txt(arPlatform63(i).name)+'</div>').join('')+(compact?act(s.moreSites?'arrow_up_s':'arrow_down_s',s.moreSites?'收起平台':'更多平台','arMoreSites'):'') ,'arSites'):row(logo(s.site)+txt(data.platforms[s.site].name,'strong')+txt(s.selectedHost||'山野阿澈','muted')+spacer+btn('更换主播','search','plain arSwitch'),'arSource');
 const actions=c?chips(arCategories63(s),s.seed,'arCategories'):btn(arDays63[s.range],'time','pale arRange')+(s.header?btn('更换主播','search','plain arSwitch'):'');
 const field=row(ic('search',18)+txt(s.keyword,'arKey')+act('close_circle','清空关键词','arErase',18),'arQuery');
 const contents=arCards63(s);
 const tools=row(actions+(c||!contents.includes('data-ar-page=')?'':btn(s.scanOff?'恢复自动查找':'暂停自动查找',s.scanOff?'play_fill':'pause_fill','plain arScanMode'))+spacer+(c?act('refresh','换一批','arShuffle'):'')+act(s.sort?'sort_asc':'sort_desc','排序','arSort'),'arActions');
 const dates=s.custom&&tv?arTvCalendar63(s):s.custom?'<div class="arCalendar"><label>开始<input type="date" max="'+arIso63(0)+'" min="2000-01-01" value="'+safe(s.from||arIso63(0))+'"></label><label>结束<input type="date" min="2000-01-01" max="'+arIso63(0)+'" value="'+safe(s.to||arIso63(0))+'"></label>'+btn('取消','','plain arDateClose')+btn('应用','','pale arDateApply')+'</div>':'';
 const visible=s.ordering?box(txt(uiText63('只排序已加载的 {count} 个视频。缺少日期、作者或时长的条目排在末尾。').replace('{count}',Math.min(s.pageSize,arVideoCount63(s))),'words muted')+chips(arLabels63(),s.order,'arPeriods arOrders'),'arSubmenu'):s.date?box(chips(arDays63,s.range,'arPeriods')+dates,'arSubmenu'):s.lookup?row(txt(s.hostInput||'','arHostInput')+btn('查看示例','','pale arLookup'),'arSubmenu'):'';
 const duSearch=s.duAsk?row(txt(s.duDraft||'','arHostInput arDuInput')+btn('搜索斗鱼','','pale arDuSubmit'),'arSubmenu'):'';
 const confirm=s.clearAsk?box(txt('清空本机斗鱼回放记录与进度？','strong')+txt('仅清除演示数据，保留其他平台和直播记录。','muted')+row(btn('取消','','plain arKeepVisits')+btn('清空记录与进度','','pale arDropVisits')),'arSubmenu'):'';
 const top=box(tabs+arCatalogOptions63(s)+duSearch+confirm+box(field+tools,'arFilters')+visible,'arControls');
 return shell(head(title,(!c&&s.site===1&&s.duView===1?act('delete_bin','清空记录与进度','arClearHistory'):'')+act('refresh','刷新列表','arReload'))+box(top+box(contents,'arResults'),'pageInner arMain'),-1,'arShelf '+(c?'arFilms':'arReplay'))
}
function filmShelf63(s){return arShelf63(s)}
function douyuVideo63(s){return arShelf63(s)}
function huyaVideo63(s){return arShelf63(s)}
function replayBrowser63(s){return arShelf63(s)}
// Local cues follow the selected episode and playhead, including backward seeks.
function arTimedRows63(s){
 if(!s.bullet||![0,1].includes(s.site)||['error','loading','seek'].includes(s.stage))return [];
 if(s.site===1&&s.dyWindow){
  // The two local pages overlap. The cursor advances past 53.98 s.
  // Only the actual playhead or a new seek limits which rows appear.
  const first=[{id:1,time:52,text:'镜头往左看'},{id:2,time:53.95,text:'看见灯塔了'}];
  const next=[first[1],{id:3,time:53.98,text:'灯塔亮起来了'}];
  const rows=new Map();
  for(const item of [...first,...next]){
   if(item.time>=s.dyWindow.origin&&item.time<=s.pos&&!rows.has(item.id))rows.set(item.id,item)
  }
  return [...rows.values()].reverse()
 }
 const phrases=['这段光线真好','镜头向左看','这里可以暂停看细节','远处还有一艘船','刚好赶上了','这一段再看一次','声音很清楚'];
 const tick=Math.floor(s.pos/5);
 return Array.from({length:Math.min(7,tick+1)},(_,i)=>{
  const index=tick-i;
  return {time:index*5,text:phrases[(index+Number(s.scene)*3)%phrases.length]}
 })
}
function arVodSite63(site){return arPlatform63(site)?.source_id||''}
function arSingle63(site){return ['huya','chzzk','jdlive'].includes(arVodSite63(site))}
function arEpisodes63(s){
 if(s.entry?.video){
  const label=arPlatform63(s.site).name+' · '+s.entry.shelf;
  return box(row(txt('视频信息','strong')+spacer+txt(arClock63(s.entry.seconds),'arClock'),'arPartsHeader')+
   box(txt(s.entry.name,'words strong')+txt(label,'muted')+
   btn('返回视频列表','arrow_left','pale arVideoBack'),'arVideoDetails'),'arSidebar')
 }
 const rows=arTimedRows63(s).map(x=>box(txt(arClock63(Math.floor(x.time)),'arCueTime')+txt(x.text,'words'),'arWord')).join('');
 const chats=box(txt('回放弹幕 · 本地示例','arEnd')+s.lines.map(x=>box(txt('我  ','link')+txt(x,'words'),'arWord')).join('')+rows,'chats');
 const single=arSingle63(s.site)||s.entry?.multi===false;
 const episodes=single?box(txt('当前录像没有分集，可从主播主页选择其他场次。','arEnd')+
  btn('查看主播回放','episodes','pale arCreatorShelf'),'arEpisodes'):box(arPartOrder63(s.entry).map(i=>{
  const [name,title]=show(i);
  return arStep63(i,box(media(name+'.jpg','film'),'arSmall')+col(title,i===s.scene?(s.paused?'已暂停':s.stage==='error'?'播放失败':s.stage==='loading'?'缓冲中':'正在播放')+' · '+arClock63(s.pos):s.marks[i]?'上次看到 '+arClock63(s.marks[i]):'11 月 '+(28-i)+' 日')+(i===s.scene?ic('play_fill',17):''),'arEpisode '+(s.scene===i?'arCurrent':''))
 }).join(''),'arEpisodes');
 if(s.tvPlayer&&!s.menu){
  const top=row(txt(single?'主播回放':'回放选集 · '+arStepNumber63(s.entry,s.scene)+' / '+arPartOrder63(s.entry).length,'strong')+spacer+act('fullscreen','全屏','arFull'),'arPartsHeader');
  const auto=single?'':btn('连续播放下一集',s.auto?'check':'',s.auto?'pale arAuto':'plain arAuto');
  return box(top+auto+episodes,'arSidebar')
 }
 const local=row(txt('','arLocal')+act('send_plane_2','发送本地弹幕','arPublish'),'arCompose');
 return box(tabs([single?'主播回放':'回放选集','弹幕列表'],s.comments?1:0,act('settings_3','弹幕设置','arSettings'))+(s.comments?chats+local:episodes),'arSidebar')
}
function arMenu63(s){
 if(!s.menu)return '';
 if(s.menu==='annotation'){
  const opts=['关闭','简体中文','English'].map((v,k)=>btn(v,'',k===s.cue?'pale arLang':'plain arLang')).join('');
  const subs=s.site===0;
  return box(row(txt(subs?'字幕与视频弹幕':'视频弹幕','strong')+spacer+act('close','关闭','arDismiss'))+
    (subs?row(ic(s.cue?'captionsActive':'captions')+txt('视频字幕')+spacer,'arTitle')+row(opts,'arLangs'):
      txt('斗鱼回放 · '+arClock63(s.pos)+' · 本地示例','arTimingNote'))+
    (s.site===1?row(btn(!s.dyWindow?'跨页示例':s.dyWindow.origin===34?'定位到 00:54':'结束示例','','plain arOverlap')+
      txt(!s.dyWindow?'查看两页相邻留言':s.dyWindow.origin===34?'跨页重复只展示一次':'定位前的留言已清空','arTimingNote'),'arTitle'):'')+
    row(ic(s.bullet?'danActive':'dan')+txt('视频弹幕')+spacer+btn(s.bullet?'已开启':'已关闭','','arBulletToggle '+(s.bullet?'pale':'plain')),'arTitle'),'arPopup arTrackMenu')
 }
 let rate=s.menu==='speed',showEpisodes=s.menu==='scenes';
 const platform=arVodSite63(s.site);
 const options=rate?arSpeed63.map(x=>x+'×'):s.entry?.video&&platform==='youtube'?['720p','360p']:s.site===1?['原画','1080P','720P','480P']:s.site===2?['原画','720P','360P']:
  platform==='bilibili'?['4K','1080P','720P','480P']:platform==='jdlive'?['原画']:platform==='chzzk'?['144P','720P','1080P']:platform==='soop'?['原画','720P','540P']:['原画 1080P60','1080P','720P','自动'];
 const list=showEpisodes?arEpisodes63({...s,comments:false}):!rate&&s.site===1?
  row(options.map(q=>'<div role="button" data-quality="'+q+'" class="opt'+(s.quality===q?' on':'')+'"'+
    (q==='原画'?' aria-disabled="true"':'')+'>'+txt(q)+
    (q==='原画'?txt('平台未开放此画质','arInternal'):'')+'</div>').join(''),'arOptions arVodOptions'):
  !rate&&platform==='bilibili'?
  row(options.map(q=>'<div role="button" data-quality="'+q+'" class="opt'+(s.quality===q?' on':'')+'"'+
    (q==='4K'?' aria-disabled="true"':'')+'>'+txt(q)+
    (q==='4K'?txt('需大会员','arInternal'):'')+'</div>').join(''),'arOptions arVodOptions'):
  !rate&&platform==='chzzk'?
  row(options.map(q=>'<div role="button" data-quality="'+q+'" class="opt'+(s.quality===q?' on':'')+'">'+
    txt(q)+(q==='1080P'?txt('此画质仅支持应用内播放','arInternal'):'')+'</div>').join(''),'arOptions arVodOptions'):
  chips(options,rate?arSpeed63.indexOf(s.rateDraft??s.speed):options.indexOf(s.quality),'arOptions');
 const edit=rate?box(
  '<input class="arRateBar" type="range" aria-label="播放倍速" min="0.25" max="4" step="0.05">'+
  '<label>播放倍速 <input class="arRateValue" inputmode="decimal" maxlength="12" autocomplete="off" aria-describedby="arRateRule"> ×</label>'+
  '<span id="arRateRule">0.25–4.00 · ±0.05</span>'+
  row(btn('−0.05','','plain arRateLess')+btn('+0.05','','plain arRateMore')+
   btn('恢复默认','','plain arRateDefault')+btn('应用','','pale arRateApply'),'arRateButtons'),'arRateEdit'):'';
 return box(row(txt(showEpisodes?'分集 · '+arPartOrder63(s.entry).length:rate?'播放倍速':'播放画质','strong')+spacer+act('close','关闭','arDismiss'))+(showEpisodes?btn('连续播放下一集',s.auto?'check':'',s.auto?'pale arAuto':'plain arAuto'):'')+list+edit,'arPopup')
}
// Authored, offline example for the first Studio episode only. Other
// episodes and missing time ranges have no substitute image.
function arSampleSheet63(s,seconds){
 if(!s.player||s.entry||s.site!==0||s.scene!==0||seconds<8||seconds>=2630)return '';
 return seconds<610?'fly_0.jpg':seconds<1395?'fly_3.jpg':seconds<2070?'fly_2.jpg':'fly_9.jpg'
}
function arSeekContents63(s,at,label){
 const file=arSampleSheet63(s,at);
 const shot=file?'<span aria-hidden="true" class="arShot">'+media(file,'arCell')+txt('示例分镜')+'</span>':'';
 return shot+txt(label,'arBubble arSeekLabel')+txt(arClock63(at),'arBubble arSeekTime')
}
// The count is part-specific. Do not reuse the previous part's value
// while loading or where the sample has no player metadata.
function arPartWatching63(s){
 if(arVodSite63(s.site)!=='bilibili'||s.stage==='loading'||s.stage==='error')return '';
 const count=[1248,0,372][s.scene];
 return count?'在线 '+count:''
}
function arPlayer63(s){
 const full=s.full,loading=s.stage==='loading',error=s.stage==='error',seek=s.stage==='seek';
 const pic=box(media(show(s.cover??s.scene)[0]+'.jpg','arStill'),'arImage');
 const timed=(s.site===0||s.site===1)&&!(loading||error);
 const cue=arTimedRows63(s)[0];
 const words=s.pos<600?['清晨，海岸渐渐亮起来。','First light reaches the shore.']:s.pos<1150?['沿着海岸走，风从远处吹来。','A breeze follows the coastline.']:['远处的灯塔已经清晰可见。','The lighthouse comes into view.'];
 const captions=timed&&!s.menu&&!seek?
  (cue?txt(cue.text,'arTimedBullet'):'')+
  (s.site===0&&s.cue?txt(words[s.cue-1],'arVideoCaption'+(s.clean?' arUncovered':'')):''):'';
 const captionKey=!timed?'':s.site===0?act(s.cue?'captionsActive':'captions','字幕与视频弹幕','arCaptionKey'):
  '<span class="act arCaptionKey arCommentKey" title="视频弹幕" aria-label="视频弹幕">'+
   ic('tune')+ic(s.bullet?'danActive':'dan')+'</span>';
 const bulletKey=timed?act(s.bullet?'danActive':'dan',s.bullet?'关闭视频弹幕':'开启视频弹幕','arBulletKey'):'';
 const watching=full||s.tvPlayer?arPartWatching63(s):'';
 const partName=s.entry?.video?s.entry.name:show(s.scene)[1];
 const heading=s.entry?.multi&&s.entry.name!==partName?s.entry.name+' · '+partName:partName;
 const top=row((full?act('arrow_left','退出全屏','arExit')+txt(heading,'cut'):txt(s.entry?.video?'视频':'回放','arMark'))+spacer+(watching?txt(watching,'arOnline'):'')+(s.tvPlayer?'':act('picture_in_picture_2','小窗','arMini'))+(s.tvPlayer||s.entry?.video?'':s.readingParts?act('close','正在读取分集，点击取消','arScenes arWaitingParts'):
   act('episodes',arSingle63(s.site)||s.entry?.multi===false?'主播回放':'选集','arScenes')),'arTop');
 const compose=full&&!tv&&!s.tvPlayer?act('send_plane_2_fill','发送本地弹幕','arQuick'):'';
 const controls=row(act(s.paused?'play_fill':'pause_fill',s.paused?'继续播放':'暂停','arPlay',24)+
  act('rewind','后退 10 秒','arPrev')+act('seekAhead','快进 10 秒','arNext')+spacer+
  (s.tvPlayer?act('episodes','选择分集','arScenes'):'')+btn(s.speed+'×','','plain arRate')+btn(s.quality,'','plain arQuality')+bulletKey+captionKey+compose+act(full?'fullscreen_exit':'fullscreen',full?'退出全屏':'全屏','arFull'),'arTransport');
 const progress=row(txt(arClock63(s.pos),'arClock')+'<input class="arTrack" type="range" min="0" max="'+(s.entry?.seconds??2700)+'" value="'+s.pos+'" aria-label="回放进度">'+txt(arClock63(s.entry?.seconds??2700),'arClock'),'arProgressBar');
 const middle=loading?row(ic('loader_4',22)+txt('正在缓冲回放'),'arLoad'):error?box(txt('回放播放失败','strong')+btn('重试','refresh','primary arRetry'),'arFail'):seek?box(arSeekContents63(s,s.pos,'定位至 '+arClock63(s.pos)+' · +00:30 · 上滑取消'),'arSeekDisplay'):s.paused?act('play_fill','继续播放','arPlay arMiddle',32):'';
 const display=error||loading?(full?act('arrow_left','返回','arExit arRecovery'):''):top+box(progress+controls,'arBottom');
 const contents=s.menu?arMenu63(s):display+(middle?box(middle,'arMiddleArea'):'');
 return box(pic+captions+box('','act arTap')+(s.clean?'':contents),'arPlayer'+(error||loading?' arProblem':''))
}
function archiveViewer63(s=arData63()){
 const player=arPlayer63(s);
 if(s.tvPlayer){
  if(s.full)return box(player,'shell arWatch arFullMode arTvReplay');
  return box(box(player+arEpisodes63(s),'arRoom'),'shell arWatch arTvReplay')
 }
 if(s.full)return box(player,'shell arWatch arFullMode');
 const [file,title,nick]=show(s.cover??s.scene);
 const watching=arPartWatching63(s);
 const extra=watching?' · '+watching:'';
 const header=s.entry?.video?row(act('arrow_left','返回','arVideoBack')+col(s.entry.name,nick+extra+(extra?'':' · '+arPlatform63(s.site).name)),'arHeader'):
  row(act('arrow_left','返回','back')+avatar((s.scene+6)%11)+col(title,nick+(extra||' · 直播回放'))+btn(s.follow?'已关注':'关注','heart_3','pale arFollow'),'arHeader');
 return box(status()+header+box(player+arEpisodes63(s),'arRoom'),'shell arWatch')
}

