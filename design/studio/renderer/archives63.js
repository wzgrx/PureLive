// Replay and public video have different sources and search scopes.
function arData63(){
 const catalog=part==='VideoCatalog',player=part==='ArchivePlayer',site=part==='DouyuVod'?1:2;
 return {catalog,player,site:catalog?0:site,stage:mode,seed:0,range:0,sort:false,date:false,batch:0,keyword:'',lookup:'',scene:0,menu:'',initial:mode,paused:mode==='paused',full:land||mode==='full'||mode==='clean',clean:mode==='clean',pos:mode==='seek'?1620:1112,speed:1,quality:'1080P',follow:true,comments:false,folded:false,lines:[],overlay:true,copy:false,header:part==='ReplayArchives'}
}
const arDays63=['全部日期','今天','昨天','近 3 天','近 7 天','近 30 天','近 90 天','近一年'];
const arSpeed63=[.25,.5,.75,1,1.25,1.5,1.75,2,2.5,3,3.5,4];
function arClock63(v){return Math.floor(v/60)+':'+String(Math.floor(v%60)).padStart(2,'0')}
function arStep63(k,s,extra=''){return '<div class="row item '+extra+'" data-ar-choice="'+safe(k)+'">'+s+'</div>'}
function arCards63(s){
 const c=s.catalog,cols=W<560?2:W<885?3:W<1120?4:W<1380?5:6,loading=s.stage==='loading',bad=s.stage==='error',q=s.keyword.trim().toLowerCase();
 const rows=Array.from({length:12},(_,i)=>(i+s.batch*4)%12).filter(i=>{
  const day=Number([999,1,2,3,7,30,90,365][s.range]);
  const ok=c?s.seed===0||i%2===s.seed-1:s.range===2?i===1:i<day;
  return ok&&[show(i)[1],show(i)[2]].join(' ').toLowerCase().includes(q)
 });
 if(s.sort)rows.reverse();
 if(s.stage==='empty'||!rows.length||bad){
  return box(box(ic(bad?'wifi_off':c?'film':'history',26),'halo')+txt(bad?(c?'视频列表加载失败':'回放加载失败'):c?'没有匹配的视频':'未找到符合条件的回放','strong')+
    txt(bad?'检查网络后重试，保留当前筛选。':c?'换个分类或清空关键词。':'试试全部日期或更短的关键词。','words muted')+
    btn(bad?'重试':'清空筛选',bad?'refresh':'close','pale arReset'),'arNotice')
 }
 const list=(loading?Array.from({length:cols*2},(_,i)=>i):rows).map(i=>{
  if(loading)return box(box('','arDummy')+box('','arLine')+box('','arLine arShort'),'arSkeleton');
  const [file,name,nick]=show(i);
  const time=c?arClock63(192+i*43):i?'1:'+arClock63(81+i*112).padStart(5,'0'):'45:00';
  const thumb=box(media(file+'.jpg','film')+txt(time,'arStamp')+(i===0&&!c?box('','arProgress'):'') ,'arPhoto');
  return '<div class="card arCard" data-ar-i="'+i+'">'+thumb+txt(name,'arName')+txt(c?nick:'11 月 '+(28-i)+' 日 · '+(i===0?'已看 18:32':'19:30'),'arBy')+'</div>'
 }).join('');
 return (loading?row(ic('loader_4',17)+txt(c?'正在加载视频':'正在加载回放'),'arRead'):row(txt(c?'共 '+rows.length+' 个视频':'已加载 12 条 · 符合 '+rows.length+' 条')+spacer+txt(c?(s.sort?'倒序':'默认排序'):(s.sort?'最早在前':'最近在前')),'arRead'))+
  '<div class="arGrid" style="--num:'+cols+'">'+list+'</div>'+(loading?'':txt('已显示全部内容','arEnd'))
}
function arShelf63(s=arData63()){
 const c=s.catalog;
 const title=c?'热门视频':part==='DouyuVod'?'斗鱼视频':part==='HuyaArchives'?'虎牙回放':'直播回放';
 const sites=c?[0,2,1,4,3,15,23,22]:[2,1,0,7,19];
 const compact=W<720,slots=W<355?2:3,short=compact&&!s.moreSites;
 const visibleSites=short&&!sites.slice(0,slots).includes(s.site)?[s.site,...sites.slice(0,slots-1)]:short?sites.slice(0,slots):sites;
 const tabs=c||s.header?row(visibleSites.map(i=>'<div data-source="'+i+'" class="btn arSite '+(i===s.site?'pale':'plain')+'">'+logo(i)+txt(data.platforms[i].name)+'</div>').join('')+(compact?act(s.moreSites?'arrow_up_s':'arrow_down_s',s.moreSites?'收起平台':'更多平台','arMoreSites'):'') ,'arSites'):row(logo(s.site)+txt(data.platforms[s.site].name,'strong')+txt('山野阿澈','muted')+spacer+btn('更换主播','search','plain arSwitch'),'arSource');
 const actions=c?chips(['热门','旅行','生活'],s.seed,'arCategories'):btn(arDays63[s.range],'time','pale arRange')+(s.header?btn('更换主播','search','plain arSwitch'):'');
 const field=row(ic('search',18)+txt(s.keyword,'arKey')+act('close_circle','清空关键词','arErase',18),'arQuery');
 const tools=row(actions+spacer+(c?act('refresh','换一批','arShuffle'):'')+act(s.sort?'sort_asc':'sort_desc','排序','arSort'),'arActions');
 const visible=s.date?box(chips(arDays63,s.range,'arPeriods'),'arSubmenu'):s.lookup?row(txt(s.hostInput||'','arHostInput')+btn('查看示例','','pale arLookup'),'arSubmenu'):'';
 const top=box(tabs+box(field+tools,'arFilters')+visible,'arControls');
 return shell(head(title,act('refresh','刷新列表','arReload'))+box(top+box(arCards63(s),'arResults'),'pageInner arMain'),-1,'arShelf '+(c?'arFilms':'arReplay'))
}
function filmShelf63(s){return arShelf63(s)}
function douyuVideo63(s){return arShelf63(s)}
function huyaVideo63(s){return arShelf63(s)}
function replayBrowser63(s){return arShelf63(s)}
function arEpisodes63(s){
 const chats=box(txt('回放弹幕 · 本地示例','arEnd')+s.lines.map(x=>box(txt('我  ','link')+txt(x,'words'),'arWord')).join('')+many(8,i=>message(i)),'chats');
 const episodes=box(Array.from({length:7},(_,i)=>{
  const [name,title]=show(i);
  return arStep63(i,box(media(name+'.jpg','film'),'arSmall')+col(title,i===s.scene?(s.paused?'已暂停':s.stage==='error'?'播放失败':s.stage==='loading'?'缓冲中':'正在播放')+' · '+arClock63(s.pos):'11 月 '+(28-i)+' 日')+(i===s.scene?ic('play_fill',17):''),'arEpisode '+(s.scene===i?'arCurrent':''))
 }).join(''),'arEpisodes');
 const local=row(txt('','arLocal')+act('send_plane_2','发送本地弹幕','arPublish'),'arCompose');
 return box(tabs(['回放选集','弹幕列表'],s.comments?1:0,act('settings_3','弹幕设置','arSettings'))+(s.comments?chats+local:episodes),'arSidebar')
}
function arMenu63(s){
 if(!s.menu)return '';
 let rate=s.menu==='speed',showEpisodes=s.menu==='scenes';
 const options=rate?arSpeed63.map(x=>x+'×'):['原画 1080P60','1080P','720P','自动'];
 const list=showEpisodes?arEpisodes63({...s,comments:false}):chips(options,rate?arSpeed63.indexOf(s.speed):options.indexOf(s.quality),'arOptions');
 return box(row(txt(showEpisodes?'选择回放':rate?'播放倍速':'播放画质','strong')+spacer+act('close','关闭','arDismiss'))+list,'arPopup')
}
function arPlayer63(s){
 const full=s.full,loading=s.stage==='loading',error=s.stage==='error',seek=s.stage==='seek';
 const pic=box(media(show(s.scene)[0]+'.jpg','arStill'),'arImage');
 const top=row((full?act('arrow_left','退出全屏','arExit')+txt(show(s.scene)[1]):txt('回放','arMark'))+spacer+act('picture_in_picture_2','小窗','arMini')+act('apps_2','选集','arScenes'),'arTop');
 const controls=row(act(s.paused?'play_fill':'pause_fill',s.paused?'继续播放':'暂停','arPlay',24)+
  btn('−10','','plain arPrev')+btn('+10','','plain arNext')+spacer+
  btn(s.speed+'×','','plain arRate')+btn(s.quality,'','plain arQuality')+act(full?'fullscreen_exit':'fullscreen',full?'退出全屏':'全屏','arFull'),'arTransport');
 const progress=row(txt(arClock63(s.pos),'arClock')+'<input class="arTrack" type="range" min="0" max="2700" value="'+s.pos+'" aria-label="回放进度">'+txt('45:00','arClock'),'arProgressBar');
 const middle=loading?row(ic('loader_4',22)+txt('正在缓冲回放'),'arLoad'):error?box(txt('回放播放失败','strong')+btn('重试','refresh','primary arRetry'),'arFail'):seek?box(txt(arClock63(s.pos)+' / 45:00','strong'),'arBubble'):s.paused?act('play_fill','继续播放','arPlay arMiddle',32):'';
 const display=error||loading?(full?act('arrow_left','返回','arExit arRecovery'):''):top+box(progress+controls,'arBottom');
 const contents=s.menu?arMenu63(s):display+(middle?box(middle,'arMiddleArea'):'');
 return box(pic+box('','act arTap')+(s.clean?'':contents),'arPlayer'+(error||loading?' arProblem':''))
}
function archiveViewer63(s=arData63()){
 const player=arPlayer63(s);
 if(s.full)return box(player,'shell arWatch arFullMode');
 const [file,title,nick]=show(s.scene);
 const header=row(act('arrow_left','返回','back')+avatar((s.scene+6)%11)+col(title,nick+' · 直播回放')+btn(s.follow?'已关注':'关注','heart_3','pale arFollow'),'arHeader');
 return box(status()+header+box(player+arEpisodes63(s),'arRoom'),'shell arWatch')
}

