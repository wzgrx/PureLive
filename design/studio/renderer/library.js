// Broadcasts have individual mastheads. The room name stays outside the photograph.
const shows=[
 ['fly_2','雪山之巅，徒步大本营','山野阿澈','12.6万','走向雪线','ON THE TRAIL'],
 ['eat_0','深夜窑炉 · 手作披萨','小北的厨房','8.5万','炉火正好','夜食堂  LIVE'],
 ['sleep_8','潮起时，远方的灯塔','林间的风','6.7万','海岸来信',''],
 ['fly_9','开着小蓝去旅行','日落放映社','3.8万','一路向南','ROAD TRIP'],
 ['eat_5','周五的城市音乐会','耳朵电台','2.9万','City Jam','RADIO 97.3'],
 ['fly_10','晚霞与古城的钟声','小鹿在路上','2.3万','暮色降临',''],
 ['fly_4','住进海风里 | 慢直播','阿海漫游记','1.9万','岛屿日记','ISLAND LIFE'],
 ['sleep_7','直播画一座彩色小镇','小陆画室','1.3万','画里有光',''],
 ['fly_0','北境的冬天，雪中木屋','无声剧场','9286','初雪','WINTER'],
 ['eat_8','海边集市的晚餐','七号厨房','8660','海味',''],
 ['fly_3','徒步穿越云端之城','阿南的背包','5231','云上之城','WALK  03'],
 ['eat_9','一杯咖啡的时间','半夏咖啡','3270','COFFEE','手冲课堂']
];
const show=i=>shows[i%shows.length];
// The offline studio uses the browser's pinyin collation for its sample
// names. The client uses its own dictionary on every target.
const studioNames63=new Intl.Collator('zh-Hans-CN-u-co-pinyin',{sensitivity:'base'});
function compareNames63(a,b,reverse=false){
 const key=value=>{
  const name=String(value??'').normalize('NFKC').trim();
  return name.replace(/^[\s\p{P}\p{S}\p{Cf}\uFE0F]+/u,'')||name
 };
 const x=key(a),y=key(b);
 if(!x||!y)return x?-1:y?1:0;
 return studioNames63.compare(x,y)*(reverse?-1:1)
}
function platforms(t=0,allOn=false,count=35){
 let ids=Array.from({length:count},(_,i)=>i);
 return row((allOn?txt('全部','platform '+(t===-1?'on':'')):'')+ids.map(i=>row(logo(i)+txt(data.platforms[i].name),'platform '+(i===t?'on':''))).join(''),'panX platforms')
}
function cover(i,flag='',stamp='',followed=false){
 const heart=followed?'<span class="savedCard63" role="img" aria-label="已关注">'+ic('heart_fill',15)+'</span>':'';
 const [f,a,b,v,title,over]=show(i),bad=i===0&&has('cardFallback');
 return box((bad?box(ic('image',29),'noCover'):media(f+'.jpg','film')+box((over?txt(over,'eyebrow'):'')+txt(title,'artTitle'),'mast m'+i%6))+(flag?tag(flag,'stamp'):'')+heart+row((stamp?'':ic('fire_fill',13))+txt(stamp||v),'hot'),'cover')
}
function card(i,fmt='',metric='',channel=null){
 const [f,a,b]=show(i),batch=is('batch')||fmt==='batch',history=fmt==='history',archive=fmt==='replay',focused=has('tvLong')&&i===0||has('tvEdge')&&i===(plan.cols-1);
 let t=i===0&&has('longName','tvLong')?'穿越云海与山脊 · 一路向西直到最后一缕霞光消失':a;
 const nick=channel?.host||(has('longName')&&i===0||is('marquee')?'追着日落去看山的阿澈':b);
 const state=archive?'回放':history?'':i===0&&fmt==='switch'?'观看中':fmt==='switch'?'直播中':'';
 let by=archive?'11月'+(28-i%17)+'日  19:30':history?'今天  '+(12-i%4)+':24':nick;
 const followed=!state&&!has('FavoriteAreas')&&
    (history||has('Popular','AreaRooms','Search','search.rooms'))&&(channel?.followed??(i%4===0));
  const foot=row((archive?'':avatar(channel?.avatarIndex??(i+6)%11))+box(txt(t,'feedtitle')+row(txt(by,'cut')+(is('time')?txt('1:25:30','duration'):'') ,'byline'),'cardinfo'),'identity');
 return '<article class="card '+fmt+(focused?' aim':'')+'">'+cover(i,state,archive?'01:2'+i%6+':05':metric,followed)+foot+(batch?box(ic(i%3?'checkbox_blank_circle':'checkbox_circle_fill',22),'selectDot'):'')+(history?box('<div style="width:64%"></div>','progress'):'')+'</article>'
}
function grid(n,cols,fmt='',start=0){
 return '<div class="cards" style="--cols:'+cols+'">'+many(n,i=>card(start+i,fmt))+'</div>'
}
function mediaRow(i,sub='',end=ic('more_2',19),title=''){
 return row(media(show(i)[0]+'.jpg','thumb')+col(title||show(i)[1],sub||show(i)[2])+end,'mediaRow')
}
function categories(){
 const entries=arr('全部游戏|热门赛事|音乐现场|主机游戏|户外旅行|生活日常|聊聊天|手游|绘画|虚拟主播|桌游|美食|科技数码|运动健身|校园|历史人文|乐器|电影|电台|手工|科普|本地生活|宠物|动漫');
 const icons=arr('gamepad|trophy|headphone|switch|landscape|cup|chat_smile_3|smartphone|palette|aliens|dice|restaurant|macbook|basketball|school|book_open|music_2|movie_2|radio|scissors|planet|map_pin_2|bear_smile|ghost');
 const c=narrow||phone&&!land?3:tv?6:Math.max(4,plan.cols+1);
 return '<div class="genres" style="--cols:'+c+'">'+entries.map((t,i)=>box('<div class="art g'+i%7+'">'+ic(icons[i],tv?44:30)+'</div>'+txt(t),'genre')).join('')+'</div>'
}
function listingTop(which){
 const fav=which==='fav',history=which==='history',area=which==='area',pop=which==='pop';
 const bar=row(act(history?'arrow_left':'menu',history?'返回':'菜单','back')+(history?'<h1>观看记录</h1>':platforms(fav?-1:0,fav,wide?9:5))+(history?act('filter_3','筛选')+act('more_2','更多'):act('arrow_down_s','全部平台')+act('search','搜索')),'titlebar homeTop');
 let filters=area?tabs('网游|手游|单机游戏|娱乐|电台|虚拟主播|生活'):history?tabs('历史记录|本地观看记录'):fav?chips('全部 32|在播 16|未开播 16|特别关注|户外|音乐'):'';
 const sub=row((fav?txt('正在直播','strong'):'')+spacer+(has('refresh','refreshStop')?btn('12 / 32','stop_circle','plain'):!fav&&wide?btn('刷新','refresh','plain'):'')+btn('排序','arrow_up_down','plain')+btn(fav||history?'整理':'批量关注','checkbox_multiple','plain'),'filterline');
 return bar+box(filters+(area?'':sub),'listBar')
}
function home(which='fav'){
 const hist=which==='history',area=which==='area',fav=which==='fav',pop=which==='pop',cols=fold?2:plan.cols;
 if(tv)return television(which);
 const n=Math.max(12,cols*5);
 let body=area?categories():(hist?label('今天  ·  6'):'')+grid(hist?6:n,cols,hist?'history':is('batch')?'batch':'')+(hist?label('昨天  ·  4')+grid(4,cols,'history',6):'');
 if(is('empty')||has('platformCold'))body=empty(fav?'heart_3':'compass_3',fav?'还没有关注的主播':hist?'暂无观看记录':'这里暂时没有直播',fav?'关注常看的主播，开播后就能在这里找到。':'换个平台看看，或者稍后刷新。',fav?'发现直播':'刷新');
 if(is('loading'))body=box(many(12,()=>box('','ghostCard')),'cards ghost');
 if(is('error'))body=empty('wifi_off','直播列表加载失败','已保留上次的关注列表。','重新加载');
 if(has('batchSkip','batchFile'))body=note(has('batchSkip')?'已添加 12 个直播间，跳过 3 个重复项。':'从文件导入了 18 个直播间，勾选需要关注的主播。')+grid(12,cols,'batch');
 if(is('pip')||has('floating','mini','mini-chat'))body+=mini();
 if(has('refresh','refreshStop'))body=box('<div style="width:38%"></div>','progress now')+body;
 if(fold)body=row(box(body,'feed')+box((area?label('户外旅行'):label('特别关注'))+grid(10,2,'',4),'feed'),'foldGrid');
 return shell(listingTop(which)+box(body,'feed')+(desktop&&!area&&!is('empty','error')?row(btn('上一页','arrow_left_s','plain')+btn('1','','primary')+btn('2')+btn('下一页','arrow_right_s','plain')+txt('每页')+btn('自动','arrow_down_s'),'pages'):'')+(is('batch')?actions('编辑  4 项','全选'):''),hist?-1:fav?0:pop?1:2)
}
function discover(){
 const recent=is('recent','history')||has('history'),people=is('people')||has('anchors'),result=people||is('results','error','empty','loading')||has('rooms','searchPartial','searchEmpty','room-banner','web-error');
 let inner=result?grid(plan.cols*4,plan.cols):empty('compass_3','搜索全平台直播','输入主播、直播间名称，或粘贴直播链接。');
 if(recent)inner=label('最近搜索','清除')+chips('山野阿澈|手作披萨|旅行')+label('看过的直播间')+many(4,i=>mediaRow(i));
 if(people)inner=list(many(10,i=>row(avatar(i)+col(show(i)[2],data.platforms[i%5].name+'  ·  '+show(i)[3])+btn(i===0?'已关注':'关注',i===0?'heart_fill':'heart_3','pale'),'item')));
 if(has('searchPartial'))inner=note('已显示 5 个平台的结果，其余 2 个平台连接超时。')+btn('仅重试失败平台','refresh','plain')+inner;
 if(is('empty','error','loading')||has('searchEmpty','web-error'))inner=empty(is('loading')?'loader_4':'search',is('loading')?'正在搜索':is('error')||has('web-error')?'无法连接搜索服务':'没有找到直播间','检查关键词或切换平台。','重新搜索');
 if(has('room-banner','link','jump','shareSelect','clipboardCancel'))inner=list(mediaRow(0,'识别到直播间链接',btn('进入','','primary')))+inner;
 const filters=row(act('arrow_left','返回','back')+search(undefined,result?'户外旅行':'',ic('clipboard',18))+act('search','搜索'),'titlebar')+box(platforms(-1,true,8)+chips('直播间|主播|包含未开播|综合排序',people?1:0)+row(btn('搜索范围','equalizer','plain')+spacer+txt('全部平台','meta'),'filterline'),'listBar');
 return shell(filters+box(inner,'feed'),wide?4:-1)
}
function archive(){
 const end=has('archiveMore','archiveEnd'),find=has('archiveFind','archiveEmpty');
 const picks=row(btn('近 30 天','calendar_2')+btn('全部分类','arrow_down_s')+spacer+act('sort_desc','排序'),'filterline');
 let results=is('empty','error')||has('archiveEmpty')?empty('film',is('error')?'回放加载失败':'没有匹配的回放','调整日期或清空关键词再试。','重置筛选'):grid(plan.cols*(end?2:5),plan.cols,'replay');
 if(end)results+=row(spacer+txt(has('archiveMore')?'加载下一页失败':'已经到底了','muted')+(has('archiveMore')?btn('重试','refresh','plain'):'')+spacer,'filterline');
 const channel=has('VideoCatalog','videoBrowser')?platforms(0,false,6):has('HuyaArchives')?row(logo(2)+col('小鹿在路上','虎牙直播 · 42 场回放')+avatar(2),'profile'):has('DouyuVod','douyu')?row(logo(1)+col('斗鱼视频','官方回放与主播作品')+act('external_link','网页打开'),'profile'):has('collection')?tabs('回放合集|最近观看')+mediaRow(1,'共 12 集',tag('更新中')):has('creator')?tabs('主播回放|分集') :'';let html=page(has('VideoCatalog','videoBrowser')?'公开视频':has('creator')?'主播作品':has('collection')?'回放合集':has('DouyuVod','douyu')?'斗鱼视频':has('HuyaArchives')?'虎牙回放':'直播回放',channel+search(has('DouyuVod')?'搜索关键词或粘贴官方视频网址':'搜索回放标题',find?'雪山':'')+picks+(find?chips('11 月 1 日至 11 月 30 日|清空'):'')+results,act('more_2','更多'));
 if(has('date-range','date'))html+=panel('选择回放日期',chips('今天|近 7 天|近 30 天|自定义',3)+row(act('arrow_left_s')+spacer+txt('2026 年 11 月','strong')+spacer+act('arrow_right_s'))+box(arr('日|一|二|三|四|五|六').map(t=>txt(t,'muted')).join('')+many(30,i=>txt(i+1,i===6||i===20?'rangeEnd':i>6&&i<20?'range':'day')),'calendar'),'dialog',actions('应用范围'));
 return html
}
