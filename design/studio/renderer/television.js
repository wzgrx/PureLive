// Ten-foot UI. Keep the focused item inside the visible window, even when labels wrap.
const tvNames=['关注','热门','分区','关注分区','观看记录','搜索','录制中心','网络电视','多画面','视频','音乐','设置'];
const tvIcons=['heart_3','fire','shapes','star','history','search','record_circle','tv','layout_grid','film','music_2','settings_3'];
function tvShell(a,title,body,aside='',bar='',expanded=false){
 const navs=tvNames.map((v,i)=>row(ic(tvIcons[i],22)+(expanded?txt(v):''),'tvNav '+(i===a?'current':''))).join('');
 const brand=row(logo('app')+(expanded?txt('纯粹直播'):'') ,'tvBrand');
 return box(box(brand+navs,'tvRail '+(expanded?'expanded':''))+box(row('<h1>'+safe(title)+'</h1>'+bar+spacer+ic('wifi',19)+txt('12:28','clock'),'tvHead')+row(aside?box(aside,'tvSide')+box(body,'tvBody'):box(body,'tvBody'),'tvMain'),'tvWork'),'tvLayout')
}
function tvSettings(){
 const names=arr('外观与导航|平台与刷新|播放与解码|弹幕与屏蔽|账号与同步|系统与关于');
 let local=['appearance','navigation','playback','danmaku','accounts','general'].indexOf(part);
 if(has('tvProxy','tvLogs'))local=5;
 if(has('room-danmaku','room-shield','danmaku-page'))local=3;
 if(has('room-record','room-tools','tvReturn'))local=2;
 const ix=Math.max(local,0);
 const cats=names.map((t,i)=>choice(t,i===ix,prefIcons[[0,1,2,3,5,10][i]],'')).join('');
 let definitions=[
 [['界面模式','电视'],['焦点放大',true],['导航栏始终展开',false],['背景设置',''],['主题颜色','海蓝'],['切换语言','简体中文'],['文字大小','100%']],
 [['首页菜单',''],['首选直播平台','哔哩哔哩'],['关注自动刷新',true],['启动时刷新首页',true],['显示平台图标',true],['平台排序','']],
 [['首选清晰度','原画'],['优先视频编码','自动'],['画面比例','默认比例'],['默认以竖屏显示',false],['解码方式','自动'],['全局静音',false],['音量增强','100%']],
 [['显示弹幕',true],['弹幕字号','24 px'],['弹幕透明度','90%'],['滚动速度','120 px/s'],['屏蔽关键词',''],['显示礼物',true],['醒目留言',true]],
 [['平台账号','1 / 9'],['本地备份',''],['从手机导入',''],['WebDAV 同步',false],['遥控与投屏','']],
 [['启动时检查更新',true],['应用代理',false],['播放代理',false],['本地日志',''],['清空缓存','86 MB'],['关于与更新','']]
 ][ix];
 if(has('menu-settings','icons','room-danmaku','room-shield','room-record','room-tools','section','danmaku-page'))definitions=entry.rows.map((v,i)=>[v,i%2?'':true]);
 const nodes=definitions.map(([t,v],i)=>item(prefIcons[(i+ix)%12],t,prefDesc[t]||'',typeof v==='boolean'?toggle(v):v?txt(v,'muted'):ic('arrow_right_s'),has('tvProxy')&&i===3?'aim':''));
 const ledger=label(['布局','首页','直播画面','弹幕样式','账号与设备','应用'][ix])+list(nodes.slice(0,4).join(''))+(nodes.length>4?label(['主题','显示','声音','互动','连接','系统'][ix])+list(nodes.slice(4).join('')):'');
 return tvShell(11,local===-1&&!has('settings')?entry.title:'设置',ledger,cats)
}
function music(){
 const player=has('music-player','music-now'),searching=has('music-search');
 const tracks=['晴天','海边的一天','盛夏光年','七里香','小半','日落之前','夜航星','晚风','在路上'];
 const album=box(media('sleep_8.jpg','film'),'albumCover');
 if(player)return box(row(album+box(txt('晴天','songTitle')+txt('周杰伦  ·  叶惠美','muted')+box(txt('暂无歌词','muted'),'lyric'),'song'),'albumHero')+row(txt('01:19')+track(30)+txt('04:29'),'musicTime')+row(btn('上一首','skip_back')+btn('暂停','pause_fill','primary aim')+btn('下一首','skip_forward')+btn('列表循环','repeat')+btn('纯音频')+btn('音质')+btn('播放队列  9','play_list'),'musicKeys'),'musicView');
 const nav=arr('发现音乐|每日推荐|音乐搜索|歌单|我的音乐|最近播放|本地导入').map((t,i)=>choice(t,i===Math.max(0,['music-discover','music-daily','music-search','music-playlists','music-mine','music-recent','music-import'].indexOf(part)),['music_2','calendar','search','play_list','user','history','folder'][i])).join('');
 let rows=list(tracks.map((t,i)=>row(txt('0'+(i+1),'meta')+media(show(i)[0]+'.jpg','recordArt')+col(t,show(i)[2])+txt('04:2'+i,'meta')+act('more_2','更多'),'item')).join(''));
 if(has('music-playlists','music-discover','music-artists','music-follow','music-mine'))rows=grid(12,4,'replay');
 if(has('music-import'))rows=empty('folder_music','导入歌单','从本地文件或歌单链接导入。','选择文件');
 return tvShell(10,entry.title,(searching?search('搜索歌曲、歌手、歌单','晴天'):row(album+col(has('music-author')?'阿澈':entry.title,'9 首歌曲 · 38 分钟')+btn('播放全部','play_fill','primary'),'albumBar'))+rows,nav)
}
function television(which=part){
 if(['settings','appearance','navigation','playback','danmaku','accounts','general','section','danmaku-page','menu-settings','icons','room-danmaku','room-shield','room-record','room-tools','tvReturn','tvProxy'].includes(which))return tvSettings();
 if(which.startsWith('music-'))return music();
 if(which==='video-player')return room(true,true);
 if(which==='multi')return multiview();
 const videoList=which.startsWith('video-')||['anime','series'].includes(which),wallpaper=which.startsWith('wallpaper')||which==='tvMotion';
 let a=videoList?9:wallpaper?11:['area','areas'].includes(which)?2:which==='followed-areas'?3:['popular','pop'].includes(which)?1:which==='iptv'?7:['search','link'].includes(which)?5:which==='history'?4:0;
 const cols=Math.max(3,plan.cols-(videoList||wallpaper||a===7?1:0));
 let core=grid(cols*4,cols,videoList?'replay':a===4?'history':''),side='',top=chips('全部|在播中|特别关注|近期观看');
 if(a===2||a===3){core=categories();top=chips('网游|手游|生活|音乐|单机游戏|户外')}
 if(a===1)top=platforms(0,false,7);
 if(a===7){side=choices('热门频道|我的收藏|本地频道|纪录片|体育|频道管理');top=search('输入频道编号');core=grid(cols*4,cols)}
 if(a===5||which==='video-search'){top=search('搜索直播间、主播和链接',is('results')?'户外旅行':'');if(!is('results'))core=box(arr('A|B|C|D|E|F|G|H|I|J|K|L|M|N|O|P|Q|R|S|T|U|V|W|X|Y|Z|0|1|2|3|4|5|6|7|8|9').map(t=>btn(t)).join(''),'tvKeyboard')+label('搜索历史')+chips('户外旅行|音乐现场|城市直播')}
 if(a===5){if(is('people'))core=list(many(9,i=>row(avatar(i)+col(show(i)[2],show(i)[1])+btn('关注','heart_3','pale'),'item')));if(is('recent'))core=label('最近搜索')+chips('户外旅行|音乐现场|城市直播')+label('最近观看')+grid(8,cols,'history');if(is('results'))core=grid(12,cols)}
 if(videoList){
  side=choices('推荐|热门|分类|追番|影视|动态|稍后再看|收藏|观看历史',Math.max(0,['video-recommended','video-popular','video-areas','anime','video-cinema','video-dynamics','video-later','video-folders','video-history'].indexOf(which)));
  if(which!=='video-search')top=chips('综合|最近更新|最多播放|最多收藏');
  if(has('video-detail','video-season','video-space','series','video-folder'))core=row(media('fly_2.jpg','thumb')+col('雪山之巅 · 旅行纪录片','山野阿澈  ·  12 集全',row(btn('立即播放','play_fill','primary')+btn('收藏','star'))),'seriesBar')+label('选集')+grid(8,cols,'replay')
 }
 if(wallpaper){side=choices('纯色背景|图片库|自定义地址|从手机发送|显示方式');top=has('wallpaper-solid')?swatches():has('wallpaper-api')?field('图片地址','https://example.org/wallpaper') :chips('默认|风景|城市|我的背景');core=(has('tvMotion')?note('播放直播时，视频壁纸已暂停。'):'')+box(media('fly_3.jpg','film'),'poster')+chips('填充|适应|居中')+btn('应用背景','check','primary')}
 if(is('loading')||which==='tvLoad')core=box(many(12,()=>box('','ghostCard')),'cards ghost');
 if(is('empty','error')||which==='tvEmpty')core=empty(a===5?'search':'heart_3',is('error')?'列表加载失败':a===5?'没有匹配的直播间':a===2||a===1?'这个分区暂无直播':'暂无关注直播',a===5?'换个关键词试试。':'按确认键打开搜索，找到主播后即可关注。',is('error')?'重试':'搜索主播');
 if(has('tvLong','tvEdge'))side='';
 let labelText=videoList||wallpaper||which===part&&!['Initial','favorites'].includes(which)?entry.title:tvNames[a];
 return tvShell(a,labelText,top+box(core,'tvGrid'),side,'',which==='tvEmpty')
}
