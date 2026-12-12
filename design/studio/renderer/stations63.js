// Bundled illustrations and chat samples. Availability is separate from content.
const stationExamples63=[["bilibili","哔哩哔哩","雪山之巅，徒步大本营","山野阿澈","山顶的风景真好","云都在脚下了","landscape","live"],
 ["douyu","斗鱼","深夜窑炉 · 手作披萨","小北的厨房","刚出炉的边好脆","想看揉面的过程","landscape","live"],
 ["huya","虎牙","潮声与海岸边的灯塔","林间的风","听见海浪了","沿着海岸一直走","landscape","live"],
 ["douyin","抖音","开着小蓝去旅行","日落放映社","这条街太有电影感","蓝色车身好漂亮","portrait","live"],
 ["kuaishou","快手","街角的音乐小馆","耳朵电台","下一首是什么","门口的座位不错","portrait","live"],
 ["cc","网易 CC","晚霞与古城的钟声","小鹿在路上","天空变橙色了","听到了远处的钟声","landscape","live"],
 ["twitch","Twitch","住在海风里 · 岛屿日记","阿海漫游记","海水好清澈","这个机位很舒服","landscape","live"],
 ["soop","SOOP","画一座彩色的小镇","小陆画室","红色窗台好看","想看最后的成稿","landscape","live"],
 ["yy","YY","北境的冬天，雪中木屋","无声剧场","下雪了","屋里应该很暖和","landscape","live"],
 ["acfun","AcFun","海边集市的晚餐","七号厨房","今天吃什么","夏天就要配柠檬","landscape","live"],
 ["picarto","Picarto","云端之城 · 风景速写","阿南的背包","这片绿色好有层次","想学画远山","landscape","live"],
 ["twitcasting","TwitCasting","一杯咖啡的时间","半夏咖啡","窗边有阳光","今天用什么豆子","landscape","live"],
 ["missevan","猫耳 FM","今夜电台 · 山风入梦","阿澈电台","耳机准备好了","晚上好","voice","live"],
 ["inke","映客","深夜厨房 · 火候刚好","小北的厨房","","","portrait","local"],
 ["kilakila","克拉克拉","潮汐夜话","海岸来信","这一段真好听","安静听你说","voice","live"],
 ["xiaohongshu","小红书","遇见老街的蓝色小车","日落放映社","","","portrait","guest"],
 ["niconico","Niconico","城市小馆的周五演出","耳朵电台","坐等开场","来了来了","landscape","live"],
 ["weibo","微博直播","古城日落慢直播","小鹿在路上","","","landscape","local"],
 ["showroom","SHOWROOM","海上小屋的一天","阿海漫游记","今天很安静","海的颜色真好看","landscape","live"],
 ["chzzk","CHZZK","古镇散步 · 红窗与青瓦","小陆画室","这栋房子有故事","喜欢屋檐的线条","landscape","live"],
 ["kick","Kick","雪国小屋 · 冬日慢行","无声剧场","这里好安静","窗外一直在下雪","landscape","live"],
 ["liveme","LiveMe","今晚一起吃海鲜","七号厨房","","","landscape","local"],
 ["tiktok","TikTok","徒步穿越云端之城","阿南的背包","","","portrait","guest"],
 ["youtube","YouTube","清晨的手冲咖啡","半夏咖啡","闻到香气了","喜欢这里的木桌","landscape","live"],
 ["bigo","BIGO LIVE","雪线上的经幡","山野阿澈","风吹起来了","天空好蓝","portrait","live"],
 ["pandalive","PandaLive","手作窑炉 · 慢火披萨","小北的厨房","再烤一分钟","芝士融化了","landscape","live"],
 ["fc2live","FC2 Live","沿着海岸到灯塔","林间的风","水面在发光","远处是灯塔吗","landscape","live"],
 ["steambroadcast","Steam 直播","小蓝的自由驾驶之旅","日落放映社","这车颜色好看","下一站去哪里","landscape","live"],
 ["jdlive","京东直播","探店 · 我的音乐角落","耳朵电台","音响摆在哪里","墙上的装饰真好看","portrait","live"],
 ["kugoulive","酷狗直播","晚霞里的音乐会","小鹿在路上","歌声配上了晚霞","再来一首","landscape","live"],
 ["baidulive","百度直播","岛屿观察 · 海上栈道","阿海漫游记","栈道通向哪里","蓝色的海真漂亮","landscape","live"],
 ["sixroom","六间房","小镇的午后时光","小陆画室","窗台的颜色好暖","午后阳光正好","portrait","live"],
 ["looklive","LOOK 直播","雪落木屋 · 冬日歌单","无声剧场","适合围炉听歌","这首叫什么名字","landscape","live"],
 ["17live","17LIVE","海鲜宵夜开桌啦","七号厨房","加点柠檬汁","看饿了","portrait","live"],
 ["iptv","IPTV","风光频道 · 云端之城","本地频道","","","landscape","guide"]];
function stationState63(){
 const p=stationExamples63.findIndex(v=>v[0]===part),site=data.platforms[p];
 if(p<0||site.source_id!==part)throw Error('Station catalogue mismatch: '+part);
 const [code,name,title,host,greeting,reply,shape,channel]=stationExamples63[p];
 const voice=site.visual_mode==='语音封面';
 if(voice!==(shape==='voice')||(site.chat_factory==='未见注册')!==['local','guide'].includes(channel))throw Error('Station capability mismatch: '+part);
 return {code,name,title,host,greeting,reply,channel,shape,p,voice,ready:channel==='live',stage:mode,guide:channel==='guide',
   supported:[0,1,2,7,19].includes(p),expanded:mode==='full',messages:[],following:true,paused:false,hidden:false,muted:false,locked:false,chatOff:false,temporary:false,marked:false,programs:false,
   quality:voice?'原声':channel==='guide'?'频道源':'原画 1080P60',line:1}
}
function stChip63(s){
 return row(logo(s.p)+txt(s.name),'stChip')
}
function stHeader63(s){
 return row(act('arrow_left','返回','back')+avatar((s.p+6)%11)+
 box(txt(s.title,'feedtitle')+row(logo(s.p)+txt(s.name+' · '+s.host,'cut'),'byline'),'cardinfo')+
 (s.supported&&wide?btn('查看回放','film','plain stReplay'):'')+
 btn(s.following?'已关注':'关注',s.following?'heart_fill':'heart_3','pale stFollow')+act('apps_2','房间菜单','stMore'),'rhead')
}
function stGuide63(s){
 return box(row(ic('time',19)+txt('节目单','strong')+spacer+act('refresh','更新节目单','stGuideRefresh'),'stEpgHead')+
  (s.programs?box([['11:30','海岸与风'],['12:00','云端之城'],['13:00','北境木屋'],['14:00','古城漫游']].map(([time,title],i)=>row(txt(time,'muted')+txt(title)+spacer+(i===1?tag('正在播放'):''),'stProgram')).join('')+txt('本地节目表示例','arEnd'),'stGuideList'):
   box(ic('film',28)+txt('还没有节目单','strong')+txt('导入后即可查看频道播出时间。','words muted')+btn('导入节目单','add','pale stImport'),'stWait')),'stPanel stGuide')
}
function stMessages63(s){
 if(s.guide)return stGuide63(s);
 const connected=s.channel==='live'&&s.stage!=='loading'&&s.stage!=='error';
 const heads=tabs(['弹幕列表',...(s.ready?['醒目留言']:[])],s.marked?1:0,act('settings_3','弹幕设置','stChatPrefs',20));
 const status=s.channel==='local'?['本房间仅支持本地弹幕','发送后仅在本机显示。']:s.channel==='guest'?['平台弹幕暂不可用','可继续观看或发送本地弹幕。']:s.stage==='loading'?['等待弹幕接入','直播画面和弹幕分别连接。']:['暂无新弹幕','本地消息会保留在当前房间。'];
 const samples=['晚上好，刚进来',s.greeting,'这个角度很特别',s.reply,'来啦，今天能待到最后'];
 const stream=box((connected?samples.map((v,i)=>box(txt(talk[i][0]+'  ','stNick n'+i%3)+txt(v,'words'),'stMsg')).join(''):'')+
  s.messages.map(v=>box(txt('我  ','stNick')+txt(v,'words'),'stMsg')).join(''),'stLines');
 const wait=!connected&&!s.messages.length?box(ic(s.channel==='local'?'chat_off':'chat_3',24)+txt(status[0],'strong')+txt(status[1],'words muted')+(s.channel==='guest'?btn('重连弹幕','refresh','pale stReconnect'):''),'stWait'):'';
 const content=s.marked?box(ic('chat_voice',24)+txt('暂无醒目留言','strong')+txt('只保留本场收到的留言。','words muted'),'stWait'):wait||stream;
 return box(box(heads,'chatHead')+box(content,'chats stChat')+
  row(row(ic('magic',17)+txt('','stDraft'),'stField')+act('send_plane_2_fill','发送本地弹幕','stSend'),'stLocal'),'stPanel')
}
function stationBackdrop63(s){
 if(s.voice)return box(box(avatar((s.p+6)%11)+txt(s.host,'strong')+row(ic('headphone',16)+txt(s.paused?'已暂停':'语音直播'),'stAudioCaption'),'stHost'),'stRadio');
 const img=show(s.p)[0]+'.jpg';
 return box((s.shape==='portrait'?media(img,'stBackdrop'):'')+media(img,'stFrame'),'stCanvas '+(s.shape==='portrait'?'stPortrait':'stLandscape'))
}
function stationTools63(s,full){
 const hud=full&&W>H&&phone?row(ic('battery_2',15)+txt('12:28'),'miniHud'):'';
 const top=row((full?act('arrow_left','退出全屏','stExit')+stChip63(s)+txt(s.title,'stTitle'): '')+hud+spacer+
  (s.voice?'':act('headphone','仅音频','stAudio'))+act('cast','投屏','stCast')+
  (s.voice?'':act('picture_in_picture_2','小窗','stMini'))+(full?act('apps_2','房间菜单','stMore'):''),'vtop');
 const details=s.quality+((full&&W>640||wide)&&!s.guide?' · 线路 '+s.line:'');
 const left=act(s.paused?'play_fill':'pause_fill',s.paused?'播放':'暂停','stToggle',24)+act('refresh','刷新','stRefresh')+
  (s.guide?act('time','频道节目','stGuideButton'):danIcon(false,s.chatOff)+danIcon(true));
 const bottom=row(left+spacer+((full&&W>690&&!s.guide)?btn('本地弹幕','send_plane_2_fill','stQuick liveQuickSend'):'')+
  ((wide||land)?act(s.muted?'volume_mute':'volume_up',s.muted?'取消静音':'静音','stMute'):'')+
  row(txt(details,'contentText')+ic('arrow_down_s',17),'quality stSelect')+act(full?'fullscreen_exit':'fullscreen','全屏','stFull screen',24),'vbot');
 return top+box(bottom,'transport')+(full?box(act('lock_unlock','锁定控制栏','stLock'),'lockControl'):'')
}
function stationTv63(s){
 const main=s.stage==='main',hot=s.stage==='error'?'retry':s.stage==='loading'?'leave':'play';
 const option=(name,icon,value)=>btn(name,icon,'stTvKey st-'+value+(value===hot?' tvfocus':''));
 const title=row(stChip63(s)+txt(s.title,'stTitle')+spacer+txt('12:28'),'stTvTop');
 const advice=txt('方向键选择    确认执行    返回退出','stTvHelp');
 const panel=s.stage==='error'?row(option('重试','refresh','retry')+option(s.guide?'更换频道源':'换线路','route','lines'),'stTvActions'):
 s.stage==='loading'?row(option('返回','arrow_left','leave'),'stTvActions'):
 row(option(s.paused?'播放':'暂停',s.paused?'play_fill':'pause_fill','play')+option(s.quality,'arrow_down_s','quality')+
 option(s.guide?'节目单':s.voice?'声音':'弹幕设置',s.guide?'time':s.voice?'volume_up':'chat_3','extra')+
 option('播放设置','settings_3','options'),'stTvActions');
 return title+box((main?row(txt(s.host,'strong')+txt(s.voice?'语音直播':s.guide?'正在播放':'正在直播','stOn'),'stTvInfo'):'')+panel+advice,'stTvStrip')
}
function stationStage63(s,full){
 const fail=s.stage==='error',busy=s.stage==='loading',ok=!fail&&!busy;
 const active=ok||!s.voice?stationBackdrop63(s):'';
 const caption=s.voice?'音频':s.guide?'频道':'直播源';
 const text=fail?s.guide?'当前频道播放失败':s.voice?'音频播放失败':'当前线路播放失败':'正在连接'+caption;
 const recover=fail&&!tv?row(btn('重试','refresh','primary stRetry')+btn(s.guide?'更换频道源':'换线路','route','stChoose'),'stRecover'):'';
 const status=ok?'':box((full&&!tv?act('arrow_left','退出全屏','liveExit stExit'):'')+ic(fail?'wifi_off':'loader_4',tv?40:26)+txt(text,'stState')+recover,'filmState stMask');
 const fly=ok&&!s.chatOff&&!s.paused&&!s.voice&&(s.messages.length||s.ready)?txt(s.messages.at(-1)||s.greeting,'stFly'):'';
 const parts=s.hidden?'':s.locked?act('lock_2_fill','解锁','stUnlock'):tv?stationTv63(s):ok?stationTools63(s,full):'';
 return box(active+box('','act stTap')+fly+status+parts,'picture stPlayer'+(full?' full':'')+(ok?'':' stProblem'))
}
function clientStation63(s=stationState63()){
 const full=tv||s.expanded,body=stationStage63(s,full);
 if(full)return box(body,'shell livePage station63 stCinema'+(tv?' stTv':''));
 return box(status()+stHeader63(s)+box(body+stMessages63(s),'stContent'),'shell station63 livePage')
}

