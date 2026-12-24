// Platform, genre and room selectors. Keep the source and category visible on detail screens.
const browseRoutes=['route.FavoriteAreas','route.Popular','route.Areas','route.AreaRooms'];
const zoneSamples=[
 ['网游','全部网游','英雄联盟','无畏契约','三角洲行动','CS2','绝地求生','APEX 英雄','魔兽世界','守望先锋','永劫无间','DOTA2','穿越火线','星际争霸','炉石传说','云顶之弈','最终幻想14','坦克世界','逆水寒'],
 ['手游','王者荣耀','和平精英','原神','明日方舟','第五人格','崩坏：星穹铁道','金铲铲之战','鸣潮'],
 ['单机游戏','主机游戏','动作冒险','模拟经营','赛车游戏','独立游戏','休闲益智','角色扮演'],
 ['娱乐','音乐现场','电台','舞蹈','聊聊天','绘画','虚拟主播','桌游','乐器'],
 ['生活','户外旅行','美食','运动健身','宠物','手作','科技数码','校园','历史人文']
];
const zoneMarks=['ALL','LOL','VAL','Δ','CS2','PUBG','APEX','WOW','OW','NARAKA','DOTA2','CF','SC','HS','TFT','FF14','WOT','逆水寒'];
function browseData(stage=mode){
 return {site:has('FavoriteAreas')?-1:0,stage,group:0,zonePages:{},zoneOffsets:{},order:0,topic:'户外旅行',bulk:false,chosen:new Set(),saved:new Set(['2|英雄联盟','1|CS2','2|原神','1|音乐现场','2|户外旅行','0|三角洲行动','3|美食','3|DOTA2']),following:false}
}
// The same Twitch directory can belong to several genres. Keep saved
// tiles keyed by site and title across all of the example groups.
const twitchGenres63=[
 ['射击游戏','无畏契约','CS2','Fortnite','APEX 英雄','守望先锋','三角洲行动','绝地求生','彩虹六号'],
 ['动作','Fortnite','英雄联盟','Grand Theft Auto V','魔兽世界','永劫无间','原神','动作冒险'],
 ['角色扮演','魔兽世界','英雄联盟','最终幻想14','原神','明日方舟','崩坏：星穹铁道'],
 ['IRL','谈天说地','特别活动','户外旅行','美食','音乐现场','宠物'],
 ['策略','英雄联盟','DOTA2','星际争霸','炉石传说','云顶之弈','坦克世界','Minecraft']
];
const twitchGroups63=[['全部',...new Set(twitchGenres63.flatMap(v=>v.slice(1)))],...twitchGenres63];
// The first four labels reflect live shelves in S01. The second page
// is only a local example of the continuation/keyboard interaction.
const youtubeGroups63=[['YouTube Live · 模拟续页','正在直播','新闻直播','游戏直播','体育直播',
 '音乐直播','户外直播','科技直播','动物直播']];
function zoneKey63(s){return JSON.stringify([s.site,s.group,s.zoneQuery||''])}
function zoneIdentity63(v){return v.site+'|'+v.name+(v.special?'|'+v.special:'')}
function zonePaged63(s){return ['youtube','twitch'].includes(data.platforms[s.site]?.source_id)}
const ccSpecials63={'永劫无间':'249133','漫威争锋':'341427600','全明星街球派对':'341436398','第五人格':'586568'};
function zoneGroups63(s){
 const site=data.platforms[s.site]?.source_id;
 if(site==='baidulive')return [['百度公开频道示例','推荐','购物','财经','健康','教育','新闻','休闲',
   ...(s.guestReason==='新增频道'?['城市漫游']:[])]];
 if(site==='kilakila')return [['全部','热门直播','萌星推荐']];
 if(site==='cc')return [['网游','梦幻西游','永劫无间','逆水寒','大话西游'],['手游','第五人格','阴阳师','全明星街球派对'],
  ['官方房间/专题',...Object.keys(ccSpecials63)]];
 if(site==='tiktok'&&s.guestReason==='首页频道')return [['首页频道','游戏','生活','活动']];
 if(site==='tiktok')return [
  ['游戏','游戏 · 冒险游戏','游戏 · 星光竞技场','游戏 · City Stories'],
  ['生活','生活 · 音乐','生活 · 户外旅行','生活 · 美食'],
  ['活动','活动 · 现场演出','活动 · 主题挑战']
 ];
 if(site==='youtube')return youtubeGroups63;
 return site==='twitch'?twitchGroups63:zoneSamples
}
function zoneMatches63(s,v){
 const query=(s.zoneQuery||'').trim().toLowerCase();
 const platform=data.platforms[v.site];
 const ids=platform?.source_id==='twitch'?{Fortnite:'33214','Minecraft':'27471'}:{};
 if(!query)return true;
 const text=[v.name,ids[v.name],platform?.name,platform?.source_id,
  v.special?'官方专题':'',v.special,v.group].filter(Boolean).join(' ').toLowerCase();
 return query.split(/\s+/).every(word=>text.includes(word))
}
function zoneMatchesList63(s){
 if(has('FavoriteAreas'))return [...s.saved].map(key=>{
  const [site,name,special='']=key.split('|');return {site:Number(site),name,special}
 }).filter(v=>(s.site<0||v.site===s.site)&&zoneMatches63(s,v));
 const groups=zoneGroups63(s),site=s.site,items=new Map();
 groups.forEach((group,index)=>{
  if(!s.zoneQuery&&index!==(groups[s.group]?s.group:0))return;
  for(const name of group.slice(1)){
   const special=data.platforms[site]?.source_id==='cc'&&index===2?ccSpecials63[name]:'';
   const entry={name,site,special,group:group[0]};
   if(zoneMatches63(s,entry))items.set(zoneIdentity63(entry),entry)
  }
 });
 return [...items.values()]
}
function zoneEntries(s){
 const items=zoneMatchesList63(s);
 return !has('FavoriteAreas')&&zonePaged63(s)?items.slice(0,(s.zonePages[zoneKey63(s)]||1)*4):items
}
function zoneTile(v,s,i){
 const {name,site}=v,mark=zoneMarks[zoneSamples[0].indexOf(name)-1],symbol=mark||name.slice(0,2);
 const identity=zoneIdentity63(v),picked=s.chosen.has(identity);
 const origin=data.platforms[site]?.source_id;
 const official=v.special;
 const marked=!s.bulk&&!has('FavoriteAreas')&&s.saved.has(identity);
 const waitingArt=origin==='tiktok'&&s.guestReason==='等待分区图';
 const example=!waitingArt&&['cc','huya','bilibili','douyu','missevan','chzzk','soop','tiktok','twitch','kick','kuaishou','yy','acfun'].includes(origin)&&i%4!==3;
 const face=box((example?media(show((i+site)%12)[0]+'.jpg','zonePhoto63'):
  txt(symbol,'monoMark'+(symbol.length>4?' longer':'')))+
  (official?box(ic('share_box',16),'zoneOfficial63'):''),'zoneArt '+(example?'zonePicture63':'tone'+(i%8)));
 const caption=txt(name,'zoneName')+(has('FavoriteAreas')?row(logo(site)+txt(data.platforms[site].name),'zoneOrigin'):'');
 return '<div role="button" class="genre zoneTile'+(picked?' activeTile':'')+'" data-zone="'+safe(name)+'" data-zsite="'+site+'" data-zone-id="'+safe(identity)+'" data-special="'+(official||'')+'" title="'+safe(name+(official?' · 在浏览器中打开':''))+'">'+face+caption+(marked?box(ic('heart_3_fill',16),'selectDot'):'')+(s.bulk?box(ic(picked?'checkbox_circle_fill':'checkbox_blank_circle',20),'selectDot'):'')+'</div>'
}
function zoneGrid(s,loading){
 const gridWidth=Math.max(1,W-(wide||land?116:24));
 const c=Math.max(1,Math.min(9,Math.floor(gridWidth/(gridWidth<520?103:166))));
 const tiles=loading?many(c*4,()=>box(box('','zoneArt')+box('','zoneName'),'zoneTile zoneBone')):zoneEntries(s).map((v,i)=>zoneTile(v,s,i)).join('');
 const more=!loading&&has('Areas')&&zonePaged63(s)&&
  zoneMatchesList63(s).length>(s.zonePages[zoneKey63(s)]||1)*4;
 const tail=more?btn('加载更多','arrow_down_s','plain zoneMore63'):
   !tiles&&s.zoneQuery?txt('没有匹配的分区','zoneEmpty63'):'';
 return '<div class="zoneGrid'+(phone?' zoneCompact63':'')+'" style="--zone-cols:'+c+'">'+tiles+tail+'</div>'
}
function browseHeader(s){
 const areas=has('Areas'),saved=has('FavoriteAreas'),detail=has('AreaRooms');
 const searchBtn=act('search','搜索','goFind');
 if(s.bulk)return row(act('close','取消','dropChoice')+txt('已选 '+s.chosen.size+' 项','strong')+spacer+btn('全选','','plain pickEvery')+btn(saved?'移除':'关注','','primary confirmChoice'),'browseHead');
 if(detail)return row(act('arrow_left','返回','back')+col(s.topic,data.platforms[s.site].name)+btn(s.following?'已关注':'关注',s.following?'heart_3_fill':'heart_3','pale saveZone')+searchBtn,'browseHead');
 const names=saved?[-1,...new Set([...s.saved].map(k=>+k.split('|')[0]))]:[0,1,2,3,4,5,6,7,8];
 const cap=phone&&!land?(saved?(W<375?2:3):areas?(W<354?1:2):(W<390?2:3)):land?5:W<960?6:9;
 const visible=names.slice(0,cap);
 if(!visible.includes(s.site))visible.splice(0,1,s.site);
 const strip=visible.map(i=>'<span class="platform'+(i===s.site?' on':'')+'" data-bsite="'+i+'">'+(i<0?'全部':logo(i)+txt(data.platforms[i].name))+'</span>').join('');
 const sources=row(strip,'panX browseSites')+act('arrow_down_s','切换平台','sourceDialog');
 if(saved)return row(act('arrow_left','返回','back')+txt('关注的分区','strong')+spacer+btn('管理','','plain organizeZones')+searchBtn,'browseHead')+row(sources,'browseHead compactHead');
 return row((wide||land?'':act('menu','菜单','back'))+(areas?act('heart_3','关注的分区','toFavorites'):'' )+sources+searchBtn,'browseHead')
}
function youtubeCard63(i){
 const [,title,owner]=show(i);
 const same=i===0||i===1;
 return {title,host:same?'沿途放映室':owner,showIndex:i,ytOwner:same?'studio-dual':'studio-'+i,
  avatarIndex:same?6:(i+6)%11,greeting:'这个角度很特别',reply:'画面很舒服'}
}
function publicStationCard63(i){
 const [,title,host]=show(i);
 return {title,host,showIndex:i}
}
function browseMetric63(s,i){
 const site=data.platforms[s.site]?.source_id;
 if(site==='youtube')return show(i)[3]+' 人在看';
 if(site==='baidulive')return ({1:'开播预告',4:'回放',6:'开播预告',10:'未开播'})[i]||'';
 if(site==='jdlive')return '累计看过 '+show(i)[3];
 if(site==='liveme'&&s.guestReason==='主播重开'&&i===(3+s.site)%shows.length)return '新场次';
 if(site==='tiktok')return s.guestReason==='仅用户名'?'状态未知':'在线 '+show(i)[3];
 if(site==='kilakila')return '累计 '+[635,320,75,184,631,590,608,421,72,818,206,401][i%12];
 return ''
}
function browseRooms(s){
 const rows=has('AreaRooms')&&s.topic==='户外旅行'?[3,0,2,5,6,8,10]:Array.from({length:shows.length},(_,i)=>(i+3+s.site)%shows.length);
 if(data.platforms[s.site]?.source_id==='liveme'&&s.guestReason==='短号冲突'){
  const index=rows.indexOf((3+s.site)%shows.length);
  if(index>=0)rows.splice(index,1)
 }
 if(s.order===1)rows.sort((x,y)=>x-y);
 if(s.order===2)rows.reverse();
 return '<div class="cards" style="--cols:'+plan.cols+'">'+rows.map(i=>'<div class="roomSlot'+(s.chosen.has(i)?' inChoice':'')+'" data-show="'+i+'">'+card(i,'',browseMetric63(s,i),data.platforms[s.site]?.source_id==='youtube'?youtubeCard63(i):null)+(s.bulk?box(ic(s.chosen.has(i)?'checkbox_circle_fill':'checkbox_blank_circle',20),'selectDot'):'')+'</div>').join('')+'</div>'
}
// The same source may have separate discovery and search scopes.
// Do not use a homepage description for a selected genre.
const directoryCoverage63={
 "17live": [
  "这里是 17LIVE 官网日本区的推荐直播，不是全部直播。",
  "关键词优先返回当前在播的房间"
 ],
 "baidulive": [
  "这里是百度直播官网的推荐直播。",
  "按房间号或当前推荐列表匹配"
 ],
 "bigo": [
  "这里是 Bigo Live 官网推荐的一部分直播，不是全部直播。",
  "按房间号或当前推荐列表匹配"
 ],
 "chzzk": [
  "这里是 CHZZK 官方的热门直播；主播允许时才显示在线人数。",
  "这里是 CHZZK 官方的热门直播，可以继续往下翻；主播允许时才显示在线人数。搜索能找到开播和未开播的频道。"
 ],
 "fc2live": [
  "这里是 FC2 Live 当前公开直播的一部分。",
  "这里是 FC2 Live 当前公开的一般向直播，不是全部直播；分类和关键词搜索都在这些直播里筛选。输入频道号或粘贴直播间链接也能找到未开播的房间。"
 ],
 "inke": [
  "这里是映客官网的精选直播，不是全部直播；少数直播间没有公开的播放地址。",
  "按房间号或当前推荐列表匹配"
 ],
 "jdlive": [
  "这里是京东直播官网的精选直播。",
  "按编号或当前目录搜索，可继续加载下一页"
 ],
 "kilakila": [
  "这里是克拉克拉官网的热门和萌星推荐，不是全部直播。",
  "这里是克拉克拉官网的热门和萌星推荐，不是全部直播；只能看公开的免费直播。关注记的是主播，搜索可以输入主播号、主页链接或昵称。"
 ],
 "kugoulive": [
  "这里是酷狗直播官网的推荐直播。",
  "酷狗直播的推荐和分类都来自官网，可以继续往下翻。搜索能找到开播和未开播的主播，输入房间号或粘贴酷狗直播链接可以直接打开。"
 ],
 "liveme": [
  "这里是 LiveMe 官网的热门直播。",
  "这里是 LiveMe 官网的热门直播，可以继续往下翻；搜索也能找到未开播的主播。"
 ],
 "looklive": [
  "这里是 LOOK 直播官网的视频和语音推荐。",
  "按房间号或当前推荐列表匹配"
 ],
 "niconico": [
  "这里是 niconico 综合分类里最近开始的直播，不是全站排行。",
  "默认是综合分类里最近开始的直播，不是全站排行，可以切换分类；关键词搜索只列出正在直播的节目。"
 ],
 "pandalive": [
  "这里是 PandaTV 官网的公开直播。",
  "这里是 PandaTV 官网的公开直播，可以继续往下翻。搜索会找正在直播的标题和主播，也会找未开播的主播；输入频道 ID 或粘贴直播间链接也可以。"
 ],
 "showroom": [
  "这里是 SHOWROOM 当前在播的直播；人数是本场累计观看，不是实时在线。",
  "这里是 SHOWROOM 当前在播的直播，按官网的分类显示，分类和搜索用的是同一份列表。人数是本场累计观看，不是实时在线。直播间链接也能查到未开播的房间。"
 ],
 "sixroom": [
  "这里是六间房大厅当前在播的直播。",
  "搜索直播间和主播，结果可能包含未开播的主播"
 ],
 "steambroadcast": [
  "这里是 Steam 社区的热门直播。",
  "按 Steam 编号、个人主页或热门直播搜索"
 ],
 "tiktok": [
  "这里展示当前可用的游客直播列表，刷新可获取新内容；也可输入用户名或直播链接。",
  "这里展示当前可用的游客直播列表，刷新可获取新内容；也可输入用户名或直播链接。"
 ],
 "weibo": [
  "按场次编号、直播链接、短链或推荐主播昵称搜索",
  "按场次编号、直播链接、短链或推荐主播昵称搜索"
 ],
 "xiaohongshu": [
  "可按分类浏览公开直播，也可以搜索房间号或粘贴直播分享链接。关注仅保留这一场直播，主播下次开播需要重新导入。",
  "可按分类浏览公开直播，也可以搜索房间号或粘贴直播分享链接。关注仅保留这一场直播，主播下次开播需要重新导入。"
 ],
 "youtube": [
  "这里是 YouTube 的直播推荐；要看某个频道，可在搜索里输入频道名、@账号或粘贴链接。",
  "支持热门直播、当前直播分区和关键词搜索；各分区独立翻页。"
 ]
};
function directoryNotice63(site,category=false,full=false){
 const source=data.platforms[site]?.source_id,entry=directoryCoverage63[source];
 if(!entry)return '';
 const [home,details]=entry;
 if(!category&&full&&["17live","baidulive","bigo","inke","jdlive","looklive","sixroom","steambroadcast"].includes(source)){
  return uiText63(home)+'\n'+uiText63(details)
 }
 return uiText63(category||full?details:home)
}
function browse(s=browseData()){
 const saved=has('FavoriteAreas'),areas=has('Areas'),detail=has('AreaRooms'),zone=areas||saved,loading=s.stage==='loading',failed=s.stage==='error';
 const source=data.platforms[s.site]?.source_id;
 const tiktok=source==='tiktok'&&!saved;
 const youtubeEmpty=detail&&data.platforms[s.site]?.source_id==='youtube'&&s.topic==='动物直播';
 const none=youtubeEmpty||s.stage==='empty'||(saved&&!s.zoneQuery&&!zoneEntries(s).length),pending=loading||failed||none;
 const groups=zoneGroups63(s).map(v=>v[0]),order=['推荐','热度',W<350?'最新':'最新开播'];
 const network=(areas||has('Popular'))&&data.platforms[s.site]?.source_id==='iptv';
 const sub=zone&&s.zoneQuery&&!s.bulk?row(btn(s.zoneQuery,'close','plain goFind zoneClear63'),'browseSort'):network?row(tabs(['本地频道','家庭电视'],s.group)+spacer+act('settings_3','管理频道','networkManage63'),'browseSort'):s.bulk?'':areas?tabs(groups,s.group):saved?'':pending?'':row(chips(order,s.order,'sortSwitch')+spacer+act('bar_chart_fill','加载统计','collectTotals browseTotals',18)+act('repeat','本页轮播与换台','pagePlay63',18)+act('refresh','刷新','reloadBrowse',20)+(W<398?act('checkbox_multiple','批量关注','browseBatch',19):btn('批量关注','','plain browseBatch')),'browseSort');
 const kind=areas?'分区列表':detail?'分区直播':saved?'关注的分区':'热门直播';
 let content;
 if(loading&&tiktok&&s.guestReason==='慢网'){
  const message=areas?'正在加载分区':'正在加载直播间';
  content=box('<span class="guestProgress63" aria-hidden="true"></span>'+
   '<span role="status" class="words muted">'+message+'</span>'+
   row(btn('在网页打开','share_box','plain guestPage63'),'guestActions63'),'empty guestDirectory63')
 }
 else if(loading)content=zone?zoneGrid(s,true):followState('loading');
 else if(failed&&tiktok){
  const reason=s.guestReason||'仅分类';
  const problem=reason==='超时'?'TikTok 直播目录加载超时，请重试':
    reason==='限流'?'请求频繁，请稍后再试':
    reason==='登录'?'平台要求登录后查看':
    reason==='格式'?'TikTok 直播目录格式已变化':
    reason==='地区'?'平台未在当前地区提供此内容':
    areas?'TikTok 暂未展示分类，请查看热门或使用直播链接':'TikTok 只返回了分类，未加载直播间。可重试或搜索 @用户名';
  content=box(box(ic('wifi_off',32),'halo')+txt(kind+'加载失败','strong')+txt(problem,'words muted')+
   row(btn('重试','refresh','pale')+btn('在网页打开','share_box','plain guestPage63'),'guestActions63'),'empty guestDirectory63')
 }
 else if(failed)content=empty('wifi_off',kind+'加载失败','检查网络连接后再试。','重新加载');
 else if(none)content=empty(areas?'shapes':'compass_3',areas?'当前分类暂无分区':saved?(s.saved.size?'这个平台还没有关注分区':'还没有关注的分区'):detail?'该分区暂无直播':'当前平台暂无热门直播',saved?'浏览分区后点关注，快速回到常看的内容。':areas?'试试其他分类，或切换平台。':detail?'可以先关注分区，稍后再来看。':'切换平台看看其他直播。',saved?'浏览分区':'刷新');
 else if(network){
  const channels=s.group?['家庭影院','电影精选','亲子时间','城市风光']:['综合频道','新闻现场','体育频道','自然纪实','音乐现场','城市旅行'];
  content='<div class="cards" style="--cols:'+plan.cols+'">'+channels.map((name,i)=>
   '<button class="genre networkCard63">'+media(show(i+3)[0]+'.jpg')+txt(name,'zoneName')+'</button>').join('')+'</div>'
 }else content=zone?zoneGrid(s,false):browseRooms(s);
 const rail=wide||land;
 const notice=zone||loading||failed||network||s.bulk?'':directoryNotice63(s.site,detail,none);
 const coverage=notice?'<div class="directoryNote63'+(none?' directoryEmpty63':'')+'" title="'+safe(directoryNotice63(s.site,detail,true))+'">'+safe(notice)+'</div>':'';
 const guestStatus=s.guestReason==='等待分区图'?'分区封面加载中':
    s.guestReason==='分区图已更新'?'分区封面已更新':
    s.guestReason==='同时返回'?(areas?'已取得完整分区 · 刷新时重读':'本栏已加载 · 刷新时重读'):
   s.guestReason==='首页频道'?'分区超时 · 保留首页频道':s.guestReason==='仅用户名'?'开播状态待核对':'访客目录';
 const example=s.bulk?'':network?txt('Studio · 本地播放列表示例','arEnd'):
   source==='youtube'?txt(areas?'Studio · 前四栏对应公开样本，后续为翻页示例':
    youtubeEmpty?'Studio · 模拟分区已无在播频道，不回填旧预览':'Studio · 沿途放映室同时有两场直播，播放分开，关注共用','arEnd'):
   source==='twitch'&&areas?txt('Studio · 试试按编号 33214 查找 Fortnite，收藏后仍保留原名称','arEnd'):
   source==='cc'&&areas?txt('Studio · 离线示例封面，带箭头的官方专题在浏览器中打开','arEnd'):source==='baidulive'?
   (areas?row(txt(s.guestReason==='新增频道'?'Studio · 新增频道示例':'Studio · 访客频道示例','muted')+
     btn('切换示例','arrow_down_s','plain guestExamples63'),'arEnd'):
     txt('Studio · 公开目录示例，可浏览的频道与场次以访客页为准','arEnd')):
   source==='liveme'&&has('Popular')?row(txt('Studio · '+(s.guestReason||'推荐首屏'),'muted')+
     btn('切换示例','arrow_down_s','plain guestExamples63'),'arEnd'):source==='tiktok'?
   (saved?'':row(txt('Studio · '+guestStatus,'muted')+btn('切换示例','arrow_down_s','plain guestExamples63'),'arEnd')):'';
 return shell(browseHeader(s)+sub+box(coverage+example+content,'feed browseFeed'+(pending?' waiting':'')+(loading?' loading':'')),!rail&&(saved||detail||s.bulk)?-1:has('Popular')?1:2,'browsePage')
}
