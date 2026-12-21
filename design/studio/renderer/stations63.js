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
 ["xiaohongshu","小红书","遇见老街的蓝色小车","日落放映社","蓝色的小车好像电影里的道具","这条街好有生活气息","portrait","guest"],
 ["niconico","Niconico","城市小馆的周五演出","耳朵电台","坐等开场","来了来了","landscape","live"],
 ["weibo","微博直播","古城日落慢直播","小鹿在路上","","","landscape","local"],
 ["showroom","SHOWROOM","海上小屋的一天","阿海漫游记","今天很安静","海的颜色真好看","landscape","live"],
 ["chzzk","CHZZK","古镇散步 · 红窗与青瓦","小陆画室","这栋房子有故事","喜欢屋檐的线条","landscape","live"],
 ["kick","Kick","雪国小屋 · 冬日慢行","无声剧场","这里好安静","窗外一直在下雪","landscape","live"],
 ["liveme","LiveMe","今晚一起吃海鲜","七号厨房","","","landscape","local"],
 ["tiktok","TikTok","徒步穿越云端之城","阿南的背包","云从山谷里升起来了","这段山路视野真好","portrait","guest"],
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
// Editable samples only. Runtime menus always use the current manifest.
// Independent offline examples. #280 compares declared dimensions within
// one codec family. The second shows two encodes of one tier.
function douyinMedia63(codecExample=false){
 return codecExample?
  {qualities:['超清','流畅'],counts:[2,1],
   byLevel:[['FLV · H.264 · 1280 × 720 · 6 Mbps','FLV · HEVC · 1280 × 720 · 6 Mbps'],['FLV · H.264 · 640 × 360 · 0.8 Mbps']]}:
  {qualities:['蓝光','原画'],counts:[1,1],
   byLevel:[['FLV · 1920 × 1080 · 8 Mbps'],['FLV · 1280 × 720 · 9 Mbps']]}
}
// S07 supplies twelve 720p alternatives when a request for 10000 is
// served at 250. Paired, unmarked and converted routes below are offline
// illustrations. No address or measured bandwidth is part of the fixture.
function biliMedia63(sample='paired',prefer=false,codec='H.264'){
 const make=(id,format,codec,size,hint='')=>({id,format,codec,size,hint,
  label:[codec,format,'AAC-LC',size,hint].filter(Boolean).join(' · ')});
 const lower=[];
 const encodings=sample==='standard'?['H.264']:['H.264','H.265'];
 for(const encoding of encodings){
  for(const form of ['FLV','HLS · TS','HLS · fMP4']){
   for(const edge of [1,2])lower.push(make([form,encoding,edge].join('-'),form,encoding,'1280 × 720'))
  }
 }
 const group=sample==='unknown'?[make('unknown','FLV','H.264','1920 × 1080')]:
  [make('converted','FLV','H.264','1920 × 1080','转码标记'),
   make('converted-hevc','HLS · fMP4','H.265','1920 × 1080','转码标记')];
 if(sample==='paired')group.push(make('candidate','HLS · TS','H.264','1920 × 1080','Raw 候选'));
 const rank=r=>(codec!=='自动'&&r.codec!==codec?100:0)+
  (prefer&&sample==='paired'&&r.id!=='candidate'?10:0)+(r.codec==='H.264'?0:3)+
  (r.format==='FLV'?0:r.format==='HLS · TS'?1:2);
 const routes=[group,[make('blue','FLV','H.264','1280 × 720')],lower];
 for(const items of routes)items.sort((a,b)=>rank(a)-rank(b));
 return {qualities:['原画','蓝光','超清'],routes,counts:routes.map(v=>v.length),
  byLevel:routes.map(v=>v.map(r=>r.label))}
}
const stationMedia63={
 bilibili:biliMedia63(),
 douyin:douyinMedia63(),
 kick:{qualities:['1080p60','720p60','480p','360p','160p','自动'],counts:[1,1,1,1,1,1],
   byLevel:[['HLS · 1920 × 1080 · 9.05 Mbps'],['HLS · 1280 × 720 · 3.42 Mbps'],
     ['HLS · 852 × 480 · 1.43 Mbps'],['HLS · 640 × 360 · 0.63 Mbps'],['HLS · 284 × 160 · 0.23 Mbps'],['HLS']]},
 fc2live:{qualities:['超清 2M','高清','标清','流畅','自动'],counts:[1,1,1,1,1],formats:['HLS']},
 niconico:{qualities:['1080p','720p','480p','自动'],counts:[1,1,1,1],
   byLevel:[['HLS · 1920 × 1080'],['HLS · 1280 × 720'],['HLS · 854 × 480'],['HLS']]},
 tiktok:{qualities:['原画','1080p60','720p60','720p','540p','360p'],counts:[2,2,2,4,2,2],
  byLevel:[['FLV · H.264','HLS · H.264'],['FLV · H.265','HLS · H.265'],
   ['FLV · H.265','HLS · H.265'],['FLV · H.264','HLS · H.264','FLV · H.265','HLS · H.265'],
   ['FLV · H.265','HLS · H.265'],['FLV · H.265','HLS · H.265']]},
 // S01, one public HD tier, different delivery endpoints.
 xiaohongshu:{qualities:['高清'],counts:[4],formats:['HLS · H.264','FLV · H.264','FLV · H.264','FLV · H.264']},
 jdlive:{qualities:['HLS','FLV'],counts:[1,1],byLevel:[['HLS'],['FLV']]},
 kugoulive:{qualities:['FLV · 4 档'],counts:[2],byLevel:[['FLV · 1440 × 1080 · AVC','FLV · 1440 × 1080 · AVC']]},
 baidulive:{qualities:['原画','1080p','720p','540p','480p'],counts:[2,1,7,1,4],
   byLevel:[['FLV','HLS'],['FLV · AVC'],['FLV · AVC','HLS · AVC','FLV · AVC','FLV · AVC','FLV · AVC','HLS · AVC','HLS · AVC'],
     ['FLV · AVC'],['FLV · AVC','FLV · AVC','HLS · AVC','HLS · AVC']]},
 twitcasting:{qualities:['高清','标清','流畅'],counts:[1,1,1],formats:['HLS']},
 pandalive:{qualities:['原画','720p','480p','360p','160p'],counts:[1,1,1,1,1],
   byLevel:[['HLS · 1920 × 1080 · 7.82 Mbps'],['HLS · 1280 × 720 · 2.37 Mbps'],
    ['HLS · 852 × 480 · 1.43 Mbps'],['HLS · 640 × 360 · 0.63 Mbps'],['HLS · 284 × 160 · 0.23 Mbps']]},
 '17live':{qualities:['原画','增强高清','高清','H.264'],counts:[2,2,2,1],
   byLevel:[['FLV · Tencent','FLV · Wansu'],['FLV · Tencent','FLV · Wansu'],
     ['FLV · Tencent','FLV · Wansu'],['FLV · Tencent · H.264']]},
 acfun:{qualities:['蓝光 8M','蓝光 4M','超清','高清'],counts:[1,1,1,1],
   byLevel:[['FLV · 8 Mbps'],['FLV · 4 Mbps'],['FLV · 2 Mbps'],['FLV · 1 Mbps']]},
 inke:{qualities:['FLV','原画'],counts:[1,1],byLevel:[['FLV · H.264'],['FLV · HEVC']]},
 kilakila:{qualities:['原画'],counts:[2],formats:['FLV','HLS']},
 bigo:{qualities:['直播自动'],counts:[1],formats:['HLS']},
 showroom:{qualities:['原画','中画质','低画质','自动'],counts:[1,1,1,1]},
 chzzk:{qualities:['1080P60','720P60','480P','自动'],counts:[2,2,1,2],formats:['HLS','LL-HLS']},
 picarto:{qualities:['1080P','720P','480P','自动'],counts:[1,1,1,1]},
 cc:{qualities:['原画','超清','高清','标清'],counts:[3,2,2,1]},
 // S06 sample. Actual CDNs and audio tracks come from the current master.
 twitch:{qualities:['原画 · 1080P50','720P60','480P','360P','160P','自动'],counts:[1,1,1,1,1,1]},
 youtube:{qualities:['1080P60 · H264 · HLS','720P · VP9 · HLS','480P · H264 · HLS','360p · H264 · MP4','HLS 自动','DASH 自动'],
   counts:[2,2,1,1,1,1],formats:['HLS','HLS'],tracks:[['原声','English'],['English','原声'],['原声'],[],[],[]],
   byLevel:[['HLS','HLS'],['HLS','HLS'],['HLS'],['MP4'],['HLS'],['DASH']]},
 soop:{qualities:['原画','1080P','720P','480P'],counts:[3,3,2,1]},
 yy:{qualities:['高清','流畅'],counts:[2,2],formats:['FLV','FLV'],
   byLevel:[['FLV · 720 × 1280 · 2.30 Mbps','FLV · 720 × 1280 · 2.30 Mbps'],
            ['FLV · 360 × 640 · 0.60 Mbps','FLV · 360 × 640 · 0.60 Mbps']]},
 liveme:{qualities:['原画','流畅'],counts:[2,1],formats:['FLV','HLS'],byLevel:[['FLV','HLS'],['FLV']]},
 looklive:{qualities:['HLS 原始线路','FLV 原始线路'],counts:[1,1],
   byLevel:[['HLS'],['FLV']]},
 steambroadcast:{qualities:['1080p60','720p','480p','360p','自动'],counts:[1,1,1,1,1],
   byLevel:[['HLS · 1920 × 1080 · 7.16 Mbps'],['HLS · 1280 × 720 · 3.66 Mbps'],
    ['HLS · 854 × 480 · 1.66 Mbps'],['HLS · 640 × 360'],['HLS']]},
 sixroom:{qualities:['原画'],counts:[1],formats:['FLV · 1024 × 768 · 2.65 Mbps · AVC']},
 weibo:{qualities:['原画'],counts:[1],formats:['FLV']}
};
function stationState63(){
 const p=stationExamples63.findIndex(v=>v[0]===part),site=data.platforms[p];
 if(p<0||site.source_id!==part)throw Error('Station catalogue mismatch: '+part);
 const [code,name,title,host,greeting,reply,shape,channel]=stationExamples63[p];
 const voice=site.visual_mode==='语音封面';
 if(voice!==(shape==='voice')||(site.chat_factory==='未见注册')!==['local','guide'].includes(channel))throw Error('Station capability mismatch: '+part);
 return {code,name,title,host,greeting,reply,channel,shape,p,voice,ready:channel==='live',stage:mode,guide:channel==='guide',
   supported:['bilibili','douyu','huya','chzzk','soop','jdlive'].includes(code),expanded:mode==='full',messages:[],following:true,paused:false,hidden:false,muted:false,locked:false,chatOff:false,temporary:false,marked:false,programs:false,
   media:stationMedia63[code],
   appOnly:['bigo','fc2live','niconico'].includes(code),
   quality:code==='17live'?'H.264':code==='douyin'?'原画':stationMedia63[code]?.qualities[0]??(voice?'原声':channel==='guide'?'频道源':'原画 1080P60'),line:1}
}
function stCurrentTitle63(s){return s.code==='cc'&&s.ccRerun?'【重播】'+s.title:s.title}
function stChip63(s){
 return row(logo(s.p)+txt(s.name),'stChip')
}
function stHeader63(s){
 const audience=s.code==='cc'&&s.ccRerun?' · 在线 628':
   s.code==='youtube'&&s.ready&&!s.preview?' · 在线 '+(s.ytViewers??128):'';
 return row(act('arrow_left','返回','back')+avatar(((s.showIndex??s.p)+6)%11)+
 box(txt(stCurrentTitle63(s),'feedtitle')+row(logo(s.p)+txt(s.name+' · '+s.host+audience,'cut'),'byline'),'cardinfo')+
 (s.supported&&wide?btn('查看回放','film','plain stReplay'):'')+
 btn(s.following?'已关注':'关注',s.following?'heart_fill':'heart_3','pale stFollow')+act('roomMenu','房间菜单','stMore'),'rhead')
}
// A fixed local programme clock makes the replay state reproducible offline.
function stSampleGuide63(s){
 return [
  ['10:00','11:30','清晨小城','已超出频道回看期限'],
  ['11:30','12:00','海岸与风','尝试回看'],
  ['12:00','13:00','云端之城','直播中'],
  ['13:00','14:00','北境木屋','节目尚未开始'],
  ['14:00','15:30','古城漫游','节目尚未开始']
 ].map(([start,end,name,state],index)=>({start,end,name,index,
    state:index===s.guidePlaying?'回看中':state}))
}
function stGuide63(s){
 const head=row(ic('time',19)+txt('节目单','strong')+spacer+
    act('link','手动匹配','stBindGuide')+act('refresh','更新节目单','stGuideRefresh'),'stEpgHead');
 const list=stSampleGuide63(s);
 const replay=list[s.guidePlaying];
 const rows=list.filter(e=>s.guidePast||replay||e.index>=2).map(e=>{
  const active=e.index===(replay?.index??2);
  return '<div class="stProgram row stProgrammeChoice'+(active?' stProgrammeActive':'')+'" data-program="'+e.index+'">'+
    box(txt(e.name,'strong')+txt(e.start+' – '+e.end,'muted'),'stProgrammeText')+spacer+
    txt(e.state==='节目尚未开始'?'未开始':e.state==='已超出频道回看期限'?'已过期':e.state,'stProgrammeState')+'</div>'
 }).join('');
 const nav=replay?row(txt(replay.name,'strong')+spacer+btn('返回直播','play_fill','pale stGuideLive'),'stGuideNav'):
    row(txt(s.guideStation||'今天 · 风光频道','muted')+spacer+
       btn(s.guidePast?'从当前开始':'包括已播','time','plain stGuidePast'),'stGuideNav');
 return box(head+(s.programs?box(nav+rows+txt('Studio · 本地节目表示例','arEnd'),'stGuideList'):
   box(ic('film',28)+txt('还没有节目单','strong')+txt('导入后即可查看频道播出时间。','words muted')+
    btn('导入节目单','add','pale stImport'),'stWait')),'stPanel stGuide')
}
function stDouyuRows63(s,marked=false){
 const sample=(content,kind)=>box(content,'stMsg stDouyuSample '+kind);
 const nick=(name,n)=>s.dyHidden?'':txt(name+'  ','stNick n'+n);
 const paid=sample((s.dyHidden?'':avatar(2))+nick('星野',1)+txt('¥30','stQuestionCost')+
   txt('能再讲讲醒面的时间吗？','words'),'stQuestion63');
 // A second copy of the same payment from voice chat is ignored. Two
 // independent purchases with no ID can still have identical text.
 const cards=paid+(s.dySecond?paid:'');
 if(marked)return cards;
 const gift=(who,n,count)=>sample(ic('gift_2',16)+nick(who,n)+
  txt('送出 超级火箭 ×'+count,'words'),'stGift63');
 return sample(nick('江南',0)+txt(s.greeting,'words'),'')+
  gift('小满',2,1)+(s.dyOther?gift('山风',1,1):'')+cards+
  sample(nick('阿泽',0)+txt(s.reply,'words'),'')
}
function stTwitchChat63(s){
 const sample=(text,kind='')=>'<div class="stMsg stTwitchSample '+kind+'" title="Twitch 消息演示">'+text+'</div>';
 const nick=txt('橘子海  ','stNick');
 const picture=s.noTwitchPicture?txt('Kappa','words'):
  '<span class="stInlineFace" role="img" aria-label="Kappa 示例表情">'+ic('emotion_laugh',19)+'</span>';
 const body=nick+txt('Cheer100 今天的海风太舒服了 🌊 ','words')+picture;
 const guest=s.twDenied?sample(txt('Twitch 弹幕授权已失效，已切回访客模式','words muted'),'stTwGuest'):'';
 return guest+sample(ic('megaphone',16)+txt('频道公告 · 今天一起看日落','words'),'stNotice63')+
  sample(ic('vip_crown',16)+txt('星野向社区赠送了 5 份订阅','words'),'stMember63')+
  box(txt('星野  ','stNick')+txt('又一起看了一年！','words'),'stMsg')+
  (s.twitchRemoved?'':(s.noTwitchGift?'':sample(ic('gift_2',16)+nick+txt('送出 Bits ×100','words'),'stGift63'))+
    sample(body,'stCheer63'))+
  box(txt('晚风  ','stNick')+txt(s.reply,'words'),'stMsg')
}
function stYouTubeChat63(s,onlyCards=false){
 const sample=(html,kind='')=>'<div class="stMsg stYouTubeSample '+kind+'" title="YouTube · 置顶和撤回示例">'+html+'</div>';
 const card=s.ytDeleted?'':sample(
  row(txt('橘子海','stNick')+spacer+txt('US$10.00','stYouTubePrice'),'stYouTubeByline')+
  txt('想请你聊聊拍摄时的光线。','words')+
  txt(s.ytExpired?'已结束':'置顶剩余 2 分 08 秒','stYouTubeRemaining'),'stYouTubePaid');
 const milestone=sample(ic('vip_crown',16)+txt('星野  ','stNick')+
  txt('成为会员 12 个月（同行者）','words'),'stMember63');
 if(onlyCards)return card+milestone;
 const gift=sample(ic('gift_2',16)+txt('晚风  ','stNick n2')+txt('送出 咖啡 ×1','words'),'stGift63');
 const retry=s.ytRetry?sample(txt('正在重新连接','words muted'),'stPublicNote'):'';
 return retry+card+box(txt('一木  ','stNick')+txt(s.greeting,'words'),'stMsg')+milestone+gift+
  box(txt('南风  ','stNick')+txt('画面很舒服 ','words')+
    '<span class="stInlineFace" role="img" aria-label="微笑">'+ic('emotion_laugh',19)+'</span>','stMsg')
}
function stRedChat63(s){
 const gift=(n,priced=true)=>'<div class="stMsg stRedSample" title="Studio · 演示礼物连击">'+
  ic('gift_2',16)+txt('日落 12  ','stNick n1')+txt('一木  ','stNick')+
  txt('送出 小心心 ×'+n+(priced?' · '+n+' 平台币':''),'words')+'</div>';
 return box(txt('海浪  ','stNick n2')+txt(s.greeting,'words'),'stMsg')+
  (s.redUnpriced?gift(2,false):gift(40)+(s.redGift?gift(10):''))+
  (s.redPresence?box(txt('星野  ','stNick')+txt('为主播点赞了','words muted'),'stMsg'):'')+
  box(txt('南风  ','stNick')+txt(s.reply,'words'),'stMsg')
}
// Studio uses a fixed offline page. A reloaded list contains the same
// history; only the newly delivered line can appear over the picture.
// All four JD states intentionally retain the current programme. Only an
// explicit refresh can re-enter playback. Opening a replay is a separate act.
function stJdStatus63(s){
 if(s.code!=='jdlive')return '';
 return ({jdPaused:'主播已暂停直播',jdEnded:'本场直播已结束',
  jdMissing:'未取得公开线路',jdUpcoming:'当前场次未开播'})[s.publicPhase]||''
}
function stPublicRows63(s){
 const jd=s.code==='jdlive';
 const stopped=stJdStatus63(s);
 if(stopped)return box(txt(stopped,'words muted'),'stMsg stPublicSample stPublicNote');
 const line=(author,body,n=1)=>box((author?txt(author+'  ','stNick n'+n):'')+
   txt(body,'words'),'stMsg stPublicSample');
 const delivered=s.publicPhase??(s.ready?'incoming':'waiting');
 const watching=['noMetric','staleCount'].includes(delivered)?'':delivered==='zero'?'在线 0':'在线 128';
 const counts=[watching,jd?(delivered==='staleCount'?'累计看过 2,041':'累计看过 2,036'):''].filter(Boolean).join('  ·  ');
 const notice=({changed:'直播场次已变化，请刷新房间',unknown:'场次状态未知',
   waiting:'公开聊天区已加载，等待第一条弹幕',entered:'弹幕服务器连接正常',
   jdFeedReady:'弹幕服务器连接正常',jdQuiet:'弹幕服务器连接正常',jdTail:'本场直播已结束',jdRetracted:'本场直播已结束',
   serverClosed:'服务器已关闭弹幕连接',lost:'直播间消息已断开'})[delivered]||counts;
 const note=value=>box(txt(value,'words muted'),'stMsg stPublicSample stPublicNote');
 const interrupted=['lost','serverClosed'].includes(delivered);
 const history=interrupted||s.keepPublicRows?s.publicHistory:delivered;
 let html=interrupted||['jdTail','jdRetracted'].includes(delivered)||!notice?'':note(notice);
 if(history==='jdFeedReady'&&!interrupted)html+=note(counts);
 else if(history==='jdRetracted')html+=line('小满',s.greeting)+(interrupted?'':note(notice));
 else if(history==='jdTail')html+=line('主播','谢谢大家，明天见。',2)+(interrupted?'':note(notice));
 else if(history==='reading'){
  // Fixed, simulated rows. A real room never obtains messages from Studio.
  const comments=['山顶的风声好清楚','这个机位能再停一会吗','太阳出来了','左边有一艘小船','今天的颜色真好看',s.greeting,s.reply];
  for(let i=0;i<42;i++){
   const who=talk[i%5][0],text=comments[i%comments.length];
   html+=i===s.recalled63?box(txt('消息已移除','words muted'),'stMsg'):line(who,text,i%3);
  }
  if(!s.readHold63)html+=line('小满','那片云散开了')+line('山间听风','好像看见灯塔了',2)+line('溪流','收到，谢谢！',0)
 }
 else if(history==='afterHistory')html+=line('小满',s.greeting)+line('小满',s.greeting);
 else if(['removedFirst','zero','noMetric','staleCount'].includes(history))html+=line(jd?'主播':'山间听风',s.reply,2);
 else if(history==='counts')html+=note('公开聊天区已加载，等待第一条弹幕');
 else if(['waiting','paired','twice','incoming','reloaded','removed','handoff'].includes(history)){
  html+=line(jd?'主播':'山间听风',s.reply,2);
  if(['paired','twice','handoff'].includes(history))html+=line('小满',s.greeting,1);
  if(history==='twice')html+=line('小满',s.greeting,1);
  if(['incoming','reloaded'].includes(history))html+=line('',s.greeting)
 }
 if(interrupted)html+=note(notice);
 if(interrupted||['waiting','counts','changed','unknown'].includes(delivered)){
  html+=btn(delivered==='changed'?'刷新直播间':s.joining?'连接中':'重连弹幕','refresh','pale stReconnect')
 }
 return html
}
function stMessages63(s){
 if(s.guide)return stGuide63(s);
 if(s.preview&&s.code==='youtube')return box(txt('开播预告','strong')+
  txt('今天 20:30 · '+s.host,'words muted')+txt(s.title,'words'),'stPanel stWait');
 if(s.preview)return box(txt('开播预告','strong')+txt('今天 20:30 · 新闻','words muted')+
  txt('海岸线特别报道，走进海边的社区，听当地人讲述生活的变化。','words'),'stPanel stWait');
 const connected=s.ready&&s.stage!=='loading'&&s.stage!=='error';
 const publicRoom=['jdlive','tiktok'].includes(s.code)&&!['error','loading'].includes(s.stage);
 const heads=tabs(['弹幕列表',...(s.ready?['醒目留言']:[])],s.marked?1:0,act('settings_3','弹幕设置','stChatPrefs',20));
 const status=s.channel==='local'?['本房间仅支持本地弹幕',s.code==='liveme'?'弹幕仅自己可见。热度、正在观看和累计观看分别显示。':'发送后仅在本机显示。']:s.channel==='guest'?(s.stage==='error'?['平台弹幕暂不可用','本地弹幕仍可使用。']:['等待公开弹幕','新留言出现后会自动显示。']):s.stage==='loading'?['等待弹幕接入','直播画面和弹幕分别连接。']:['暂无新弹幕','本地消息会保留在当前房间。'];
 const question=()=>box(avatar(5)+txt('小满  ','stNick')+txt('18 红豆  ','stQuestionCost')+
  txt('下一首想听海岸来信，可以吗？','words'),'stMsg stQuestion63');
 const samples=['晚上好，刚进来',s.greeting,'这个角度很特别',s.reply,'来啦，今天能待到最后'];
 const stream=box((publicRoom?stPublicRows63(s):connected?s.code==='douyu'?stDouyuRows63(s):s.code==='twitch'?stTwitchChat63(s):s.code==='youtube'?stYouTubeChat63(s):s.code==='xiaohongshu'?stRedChat63(s):samples.map((v,i)=>{
  const name=s.code==='jdlive'&&i===3?'主播':talk[i][0];
  if(i===2&&s.code==='cc'){
   if(s.ccJustChanged)return box(txt('弹幕服务器连接正常','words muted'),'stMsg stCcReceipt');
   return stCcReceipt63(s,name)
  }
  if(i===2&&s.code==='kilakila'){
   if(!s.kilaOrders)return question();
   const order=units=>box(ic('gift_2',16)+txt('小满  ','stNick')+txt('送出 桃花风车 ×'+units,'words')+
     txt('  '+units*100+' 红豆','stQuestionCost'),'stMsg');
   return order(7)+order(2)
  }
  const nick=s.code==='cc'&&s.ccAnonymous?'':txt(name+'  ','stNick n'+i%3);
  return box(nick+txt(v,'words'),'stMsg')
 }).join(''):'')+
  s.messages.map(v=>box(txt('我  ','stNick')+txt(v,'words'),'stMsg')).join(''),'stLines');
 const wait=!publicRoom&&!connected&&!s.messages.length?box(ic(s.channel==='local'?'chat_off':'chat_3',24)+txt(status[0],'strong')+txt(status[1],'words muted')+(s.channel==='guest'?btn(s.joining?'连接中':'重连弹幕','refresh','pale stReconnect'):''),'stWait'):'';
 const content=s.marked&&connected&&s.code==='douyu'?stDouyuRows63(s,true):
  s.marked&&connected&&s.code==='kilakila'?question():
  s.marked&&connected&&s.code==='youtube'?stYouTubeChat63(s,true):
  s.marked&&connected&&s.code==='twitch'?
  box(ic('vip_crown',22)+txt('星野向社区赠送了 5 份订阅','words'),'stMember63 stMsg stTwitchSample'):
  s.marked?box(ic('chat_voice',24)+txt('暂无醒目留言','strong')+txt('只保留本场收到的留言。','words muted'),'stWait'):wait||stream;
 const reading=publicRoom&&s.publicPhase==='reading'&&!s.marked;
 const list=box(content,'chats stChat');
 const jump=reading?btn(s.readHold63?'3 条新消息':'回到最新','arrow_down_s','pale stLatest63'):'';
 return box(box(heads,'chatHead')+(reading?box(list+jump,'stReading63'+(s.readHold63?' stHeld63':'')):list)+
  row(row(ic('localTools',17)+txt('','stDraft'),'stField')+act(s.draft?.trim()?'send_plane_2_fill':'send_plane_2','发送本地弹幕','stSend'),'stLocal'),'stPanel')
}
function stCcReceipt63(s,author){
 // The examples have no known price. They only update the transcript.
 const stage=s.ccReceipt||0;
 const first=s.ccRaised?4:3;
 const amount=stage>=2?first+2:first;
 const sender=s.ccAnonymous?'':txt(author+'  ','stNick n2');
 const line=(label,n)=>ic('gift_2',16)+sender+txt('送出 '+label+' ×'+n,'words');
 const sample=(label,n)=>'<div class="stMsg stCcReceipt" title="Studio · '+(s.ccSingles?'独立礼物':stage?'已补批次':'首报缺少批次')+'">'+line(label,n)+'</div>';
 // Even when a sender is anonymous, a later copy can fill the name
 // of its own serial. It must never change the other delivery's count.
 if(s.ccSingles)return sample(s.ccFirstNamed?'星光':'礼物 708',3)+sample('礼物 708',2);
 return sample(stage===0?'礼物 708':'星光',amount)+(stage===3?sample('星光',1):'')
}
function stationFlights63(s,ok){
 if(!ok||s.chatOff||s.voice)return '';
 const local=s.localUntil>Date.now()?s.messages.at(-1):'';
 const active=s.ready&&(!s.publicPhase||['incoming','paired','twice','handoff','afterHistory','reading'].includes(s.publicPhase));
 const text=active?txt(s.greeting,'stFly stRemoteLine')+
   (s.publicPhase==='twice'?txt(s.greeting,'stFly stRemoteLine stNextLine'):''):'';
 // A pause leaves the remote line where it was. Keep a separate line for
 // the local post, then remove it without resetting the player or draft.
 const lines=text+(local?txt(local,'stFly stLocalLine'):'');
 return lines?box(lines,'stFlightStack'):''
}
function stationBackdrop63(s){
 if(s.voice)return box(box(avatar((s.p+6)%11)+txt(s.host,'strong')+row(ic('headphone_fill',16)+txt(s.paused?'已暂停':s.code==='kilakila'?'语音直播 · 在线 193':'语音直播'),'stAudioCaption'),'stHost'),'stRadio');
 const img=show(s.showIndex??(s.code==='youtube'?11:s.p))[0]+'.jpg';
 return box((s.shape==='portrait'?media(img,'stBackdrop'):'')+media(img,'stFrame'),'stCanvas '+(s.shape==='portrait'?'stPortrait':'stLandscape'))
}
function stationTools63(s,full){
 const hud=full&&W>H&&phone?row(ic('battery_2',15)+txt('12:28'),'miniHud'):'';
 const top=row((full?act('arrow_left','退出全屏','stExit')+stChip63(s)+txt(stCurrentTitle63(s),'stTitle'): '')+hud+spacer+
  (s.voice?'':act('headphone','仅音频','stAudio'))+(s.appOnly?'':act('cast','投屏','stCast'))+
  (s.voice?'':act('picture_in_picture_2','小窗','stMini'))+(full?act('roomMenu','房间菜单','stMore'):''),'vtop');
 const qualityText=s.code==='youtube'&&W<500?s.quality.split(' · ')[0]:s.quality;
 const alternatives=s.media?.counts[s.media.qualities.indexOf(s.quality)]??3;
 const details=qualityText+((full&&W>640||wide)&&!s.guide&&alternatives>1?' · 线路 '+s.line:'');
 const left=act(s.paused?'play_fill':'pause_fill',s.paused?'播放':'暂停','stToggle',24)+act('refresh','刷新','stRefresh')+
  (s.guide?act('time','频道节目','stGuideButton'):danIcon(false,s.chatOff)+danIcon(true));
 const bottom=!s.guide?
  row(left+liveSelectors63(full,qualityText,'线路 '+s.line,true,s.muted)+act(full?'fullscreen_exit':'fullscreen','全屏','stFull screen',24),'vbot plControls'):
  row(left+spacer+
  ((wide||land)?act(s.muted?'volume_mute':'volume_up',s.muted?'取消静音':'静音','stMute'):'')+
  row(txt(details,'contentText')+ic('arrow_down_s',17),'quality stSelect')+act(full?'fullscreen_exit':'fullscreen','全屏','stFull screen',24),'vbot');
 return top+box(bottom,'transport')+(full?box(act('lock_unlock','锁定控制栏','stLock'),'lockControl'):'')
}
function stationTv63(s){
 const main=s.stage==='main',hot=s.stage==='error'?'retry':s.stage==='loading'?'leave':'play';
 const option=(name,icon,value)=>btn(name,icon,'stTvKey st-'+value+(value===hot?' tvfocus':''));
 const title=row(stChip63(s)+txt(stCurrentTitle63(s),'stTitle')+spacer+txt('12:28'),'stTvTop');
 const advice=txt('方向键选择    确认执行    返回退出','stTvHelp');
 const panel=s.stage==='error'?row(option('重试','refresh','retry')+(s.media?.counts.every(n=>n===1)?'':option(s.guide?'更换频道源':'换线路','route','lines')),'stTvActions'):
 s.stage==='loading'?row(option('返回','arrow_left','leave'),'stTvActions'):
 row(option(s.paused?'播放':'暂停',s.paused?'play_fill':'pause_fill','play')+option(s.quality,'arrow_down_s','quality')+
 option(s.guide?'节目单':s.voice?'声音':'弹幕设置',s.guide?'time':s.voice?'volume_up':'chat_3','extra')+
 option('播放设置','settings_3','options'),'stTvActions');
 return title+box((main?row(txt(s.host,'strong')+txt(s.voice?'语音直播':s.guide?s.guidePlaying!=null?'回看中':'正在播放':'正在直播','stOn'),'stTvInfo'):'')+panel+advice,'stTvStrip')
}
function stationStage63(s,full){
 const jdState=stJdStatus63(s);
 if(jdState){
  const ended=s.publicPhase==='jdEnded';
  const actions=btn(ended?'查看主播回放':'重试',ended?'time':'refresh',
    'primary '+(ended?'stReplay':'stJdRetry')+(tv?' stTvKey tvfocus':''))+
   btn('直播间详情','settings_3','plain stMore'+(tv?' stTvKey':''));
  const mask=box(ic(ended?'time':s.publicPhase==='jdPaused'?'pause_fill':
   s.publicPhase==='jdUpcoming'?'time':'wifi_off',tv?40:22)+txt(jdState,'stState')+
   row(actions,'stRecover'),'filmState stMask');
  return box(stationBackdrop63(s)+mask+(full&&!tv?act('arrow_left','退出全屏','liveExit stExit'):''),
   'picture stPlayer'+(full?' full':'')+' stProblem')
 }
 if(s.preview){
  const actions=btn('重试','refresh','primary stRetry'+(tv?' tvfocus':''))+
   btn('直播间详情','time','plain stPreviewDetails');
  const controls=box(ic('time',tv?40:22)+txt('开播预告 · 今天 20:30','stState')+
   row(actions,'stRecover'),'filmState stMask stPreview');
  return box(stationBackdrop63(s)+controls+(full?act('arrow_left','返回','back stPreviewBack'):''),
   'picture stPlayer'+(full?' full':'')+' stProblem')
 }
 const fail=s.stage==='error',busy=s.stage==='loading',ok=!fail&&!busy;
 const active=ok||!s.voice?stationBackdrop63(s):'';
 const caption=s.voice?'音频':s.guide?'频道':'直播源';
 const text=fail?s.shareProblem||(s.guide?'当前频道播放失败':s.voice?'音频播放失败':'当前线路播放失败'):'正在连接'+caption;
 const recover=fail&&!tv?row(btn('重试','refresh','primary stRetry')+(s.media?.counts.every(n=>n===1)?'':btn(s.guide?'更换频道源':'换线路','route','stChoose')),'stRecover'):'';
 const status=ok?'':box((full&&!tv?act('arrow_left','退出全屏','liveExit stExit'):'')+ic(fail?'wifi_off':'loader_4',tv?40:26)+txt(text,'stState')+recover,'filmState stMask');
 const fly=stationFlights63(s,ok);
 const parts=s.hidden?'':s.locked?act('lock_2_fill','解锁','stUnlock'):tv?stationTv63(s):ok?stationTools63(s,full):'';
 return box(active+box('','act stTap')+fly+status+parts,'picture stPlayer'+(full?' full':'')+(ok?'':' stProblem'))
}
function clientStation63(s=stationState63()){
 const full=tv||s.expanded,body=stationStage63(s,full);
 if(full)return box(body,'shell livePage station63 stCinema'+(tv?' stTv':''));
 return box(status()+stHeader63(s)+box(box(body,'stMedia63')+stMessages63(s),'stContent'),'shell station63 livePage')
}

