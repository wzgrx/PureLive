// The player, caption list and composer share no absolute hit areas.
function danIcon(settings=false,off=false){
 const name=settings?'tune':off?'dan':'danActive';
 return '<span class="act '+(settings?'chatTune':'chatSwitch')+'" title="'+(settings?'弹幕设置':off?'显示弹幕':'隐藏弹幕')+'">'+mediaGlyph(name,24)+'</span>'
}
function headerRoom(p=0){
 let s=show(p),name=data.platforms[p].name;
 return row(act('arrow_left','返回','back')+avatar((p+6)%11)+box(txt(s[1],'feedtitle')+row(logo(p)+txt(s[2]+' · '+name,'cut')+ic('arrow_down_s',15),'byline'),'cardinfo')+(wide&&!fold?btn('查看回放','film','plain'):'')+btn(narrow||large?'关注':'已关注','heart_fill','pale follow')+act('roomMenu','房间菜单','moreRoom'),'rhead')
}
function composer(value=''){
 return row(row(ic('localTools',18)+txt(value||'发送本地弹幕，只有你看得到','cut single '+(!value?'muted':''))+spacer,'input')+'<span class="send" title="发送本地弹幕">'+mediaGlyph(value?'sendActive':'send',22)+'</span>','composer')
}
const talk=[
 ['一只海盐','这一路的景色也太好了吧'],['南方的云','来啦！'],['路过的小林','这是在哪儿拍的呀'],['二月飞鸟','光正好，像电影一样'],['咖啡加奶','这里海拔有多高？'],['小山羊','欢迎回来'],['想去旅行的阿澈','从清晨走到这里，终于看到雪山露出山尖了。'],['夜航','上次去一直在下雨'],['蓝莓汽水','今天的风好大！'],['一颗星球','镜头往左一点，看到了！'],['晴空','太美了'],['橙子','下次想看日落'],['布丁','记得多穿一件衣服'],['月亮邮局','云层散开的一瞬好漂亮'],['米粒','赶上直播啦！']
];
function message(i){
 const [n,t]=talk[i%talk.length],gift=i===5||i===13&&has('giftCombo','gift-effect','gift-banner'),vip=i%4===1||i===9,long=has('chatMixed')&&i===11;
 if(gift)return box(ic('gift_2',16)+txt(n,'author')+txt(' 送出 ')+txt('小星星  × '+(i===13?'36':'6'),'giftName'),'line gift');
 return box((vip?tag(i===9?'小分队  24':'旅行家  9',i%3?'fan':'cyan'):'')+(i%3===0?txt('Lv.'+(i+23),'level'):'')+txt(long?'带着相机环游世界的旅行摄影师小朋友':has('guest')&&i%2?'访***':n,'author c'+i%4)+txt('：'+(long?'我记得上个月也去过这条路，走过山口就能看到整片湖泊，太美了。':t),'words')+(has('emote')&&i>9?media('emoji_'+i%4+'.png','emote'):''),'line')
}
function chat(superchat=false,p=0){
 const unavailable=data.platforms[p].chat_factory==='未见注册',none=has('superEmpty')||is('empty');
 const head=tabs(['弹幕列表',has('superUnread')?'醒目留言  3':'醒目留言'],superchat?1:0,act('settings_3','弹幕设置','chatTune',20));
 let content=box('已连接弹幕服务器','chatStatus')+many(15,message);
 if(superchat)content=none?empty('chat_voice','暂无醒目留言','这里只保留本场直播收到的留言。'):many(3,i=>box(row(avatar(i+1)+col(talk[i][0],'12:2'+i)+tag(['¥ 30','¥ 50','¥ 100'][i]))+txt(['辛苦啦，终于等到这一刻。','祝旅途顺利！','期待下一段旅程。'][i],'words'),'letter'));
 if(unavailable)content=empty('chat_off','暂无平台弹幕','可以发送仅在本机显示的弹幕。');
 if(has('chatBackoff','reconnect')||is('lost'))content+=box('弹幕连接中断 · 5 秒后重试','chatStatus');
 if(has('guest'))content+=row(ic('user',15)+txt('访客模式下，部分昵称由平台隐藏','words')+ic('close',16),'sessionInfo');
 if(has('guest','giftCombo','chatMixed','emote','chatBackoff','reconnect')||is('lost'))content=content.replace('已连接弹幕服务器','本场弹幕');
 return box(box(head,'chatHead')+box(content,'chats')+composer(has('localSend','composer','local')?'今天的雪山真美':''),'chatBox'+(has('grab')?' grab':''))
}
// The container is the video, not the window. A desktop side panel and
// a folding hinge can leave a phone-sized player inside a wide layout.
function liveSelectors63(full,level='原画 1080P60',line='线路 1',station=false,muted=false){
 const button=(cls,title,icon,text='',style='cut')=>'<span class="act '+cls+'" role="button" title="'+safe(title)+'" aria-label="'+safe(title)+'">'+mediaGlyph(icon,20)+(text?txt(text,style):'')+'</span>';
 const send=full?button('plSend liveQuickSend'+(station?' stQuick':''),'发送本地弹幕','sendActive','发本地弹幕'):'';
 const volume=act(muted?'volume_mute':'volume_up',station?(muted?'取消静音':'静音'):'音量','plSound'+(station?' stMute':''));
 const short=level.replace(/^原画\s*(?=\d)/,'');
 const pickers=button('plQuality'+(station?' st-quality':''),'画质 · '+level,'quality',short)+
     button('plLine'+(station?' st-lines':''),line,'line',line)+
     button('plMerged quality'+(station?' stSelect':''),'画质与线路 · '+level+' · '+line,'quality',
         desktop?level+' · '+line:'','contentText');
 return send+volume+box(pickers,'plSelect')
}
function playTools(full,archive,p){
 const wideVideo=full&&W>680||wide&&W>900&&!fold,quality=wideVideo||W>=385&&!large&&!has('qualityTight')?'原画 1080P60':narrow||large?'原画':'1080P';
 const left=act(is('paused')?'play_fill':'pause_fill','播放与暂停','run',25)+act('refresh','刷新','refresh',22)+danIcon(false,has('unreadOff'))+danIcon(true);
 const right=(wideVideo&&archive?btn('1.0×','','rate'):'')+(wideVideo?act('volume_up','音量'):'')+row(txt(quality,'contentText')+ic('arrow_down_s',16),'quality')+act(full?'fullscreen_exit':'fullscreen','全屏','screen',24);
 const strip=archive||tv?row(left+spacer+right,'vbot'):
   row(left+liveSelectors63(full)+act(full?'fullscreen_exit':'fullscreen','全屏','screen',24),'vbot plControls');
 const top=row((full?act('arrow_left','退出全屏','back')+txt(show(p)[1]):'')+spacer+(full&&!has('unreadOff')&&W>650?act('chat_voice','醒目留言'):'')+act('headphone','仅音频')+act('cast','投屏')+act('picture_in_picture_2','小窗')+(full?act('roomMenu','菜单','moreRoom'):''),'vtop');
 const time=archive||is('seek')||has('rewind','seek','catch-up')?row(txt(archive?'18:32':'-01:08')+track(41)+txt(archive?'45:00':'直播中'),'dvr'):'';
 if(is('clean'))return '';
 if(is('lock')||has('lock'))return box(act('lock_2_fill','解锁'),'lockControl');
 if(has('top'))return top;
 return (has('bottom')?'':top)+box(time+strip,'transport')
}
function video(p=0,full=false,archive=false){
 let audio=has('audio-only','voice')||data.platforms[p].visual_mode==='语音封面',v=show(p);
 let scene=media(v[0]+'.jpg','film')+box(txt('山顶的风景真好','fly one')+txt('终于等到这一刻','fly two'),'onAir');
 if(archive)scene=media(has('player')?'fly_9.jpg':'fly_3.jpg','film')+(is('clean')?'':row(ic('film',15)+txt(has('player')?'本地录制':'直播回放'),'providerBadge'));if(audio)scene=box(avatar((p+6)%11)+txt('正在收听 · '+v[2],'strong')+box(many(19,i=>'<s style="height:'+(6+i*7%24)+'px"></s>'),'equal'),'audioOnly');
 let mid='';
 if(is('loading','error','offline')||has('buffer','offline','network','failure')){
  const fail=is('error')||has('failure','network'),off=is('offline')||has('offline');
  mid=box(ic(off?'offline':fail?'loadError':'loader_4',off||fail?44:27)+txt(off?'主播暂未开播':fail?'当前线路无法播放':'正在缓冲  ·  1.8 MB/s')+(fail?row(btn('重试','refresh')+btn('换线路','route')):off?btn('查看回放','film'):'') ,'filmState');
 }else if(is('seek')||has('seek'))mid=box(media(v[0]+'.jpg','thumb')+txt('24:18  /  45:00'),'seekPreview');
 else if(is('paused'))mid=box(ic('play_fill',35),'bigPlay');
 else if(has('swipe','zoom','gainRail','playback-status','portrait-tip','portrait-diagnostics','catch-up','gain'))mid=row(ic(has('zoom')?'zoom_in':'volume_up',19)+txt(has('zoom')?'画面缩放  125%':has('catch-up')?'追赶直播进度  1.5×':has('portrait-tip')?'双击切换画面比例':has('portrait-diagnostics')?'竖屏源    1080 × 1920':has('playback-status')?'H.264   60 fps   8.6 Mbps':'音量   85%'),'gesture');
 const hud=full&&W>H&&has('hud','hudStyle','hudLeft','iosBars')?row(ic('battery_2',15)+txt('12:28')+txt('1.8 MB/s'),'hud'):'';
 const extra=has('gift-banner','gift-effect')?row(avatar(2)+txt('小山羊  送出小星星 × 36')+ic('gift_fill',22),'giftOverlay'):has('running','verticalChat')?box(many(4,i=>message(i+6)),'verticalChat'):has('badge','polling','running')&&group==='record'?tag('录制  00:24:16','recBadge'):'';
 return box(scene+hud+mid+extra+playTools(full,archive,p),'picture'+(full?' full':'')+(archive?' replay':''))
}
function room(forceFull=false,replay=false){
 const p=Math.max(0,data.platforms.findIndex(x=>x.source_id===id.replace('site.','')));
 const full=!!forceFull||tv||land||is('full','vertical','lock','clean')||has('portraitStream','portraitInfo','verticalChat','unreadOff','hud','hudLeft','hudStyle','iosBars','chat-full','controls','channel','playback-state','portrait','portrait-fit');
 const archive=replay||has('ArchivePlayer','seek','controls','speed','speed-panel','player')&&group!=='tv';
 const film=video(p,full,archive);
 if(full)return box(film+(has('portraitInfo','portraitStream')?row(avatar(6)+col(show(p)[2],show(p)[1])+btn('关注','heart_3','primary'),'vertInfo'):'')+(tv&&!is('clean','loading','seek')?row(logo(p)+txt(data.platforms[p].name),'providerBadge'):''),'shell theater');
 const im=has('localSend')&&!wide;
 const chatView=chat(is('super')||has('super','superEmpty'),p);
 const mark=group==='provider'?row(logo(p)+txt(data.platforms[p].name),'providerLabel'):'';
 return box(status()+headerRoom(p)+box(box(film+mark,'playerSlot')+chatView,'roomWrap'+(im?' imeChat':''))+(im?keyboard():'') ,'shell roomScene')
}
function mini(){
 return box(media('fly_2.jpg','film')+row(act('fullscreen','恢复')+spacer+act('close','关闭'),'vtop')+box(ic('play_fill',25),'bigPlay')+(has('mini-chat')?txt('终于等到这一刻！','floatComment'):''),'miniPlayer')
}
function keyboard(){
 return box(row(txt('雪山')+txt('雪')+txt('学')+txt('学校')+spacer+ic('arrow_down_s',19),'suggest')+['QWERTYUIOP','ASDFGHJKL','ZXCVBNM'].map(line=>row(line.split('').map(c=>txt(c,'key')).join(''),'keys')).join('')+row(txt('123','key')+txt('空格','key space')+txt('发送','key enter'),'keys'),'keybed')
}
function switchRoom(){
 const ime=has('switchIme')&&!wide&&!land;
 const emptyState=has('switchEmpty');
 const query=has('switchIme','switchEmpty');
 const content=(query?search('主播、标题或房间号',emptyState?'露营小店':'雪'):'')+chips('关注|来源 29|历史|回放|列表',1)+row(ic('equalizer',15)+txt('正在观看','link')+txt('山野阿澈  ·  雪山之巅','cut'),'currentRoom')+(emptyState?empty('search','没有匹配的直播间','试试其他关键词或清除筛选。','清除筛选'):grid(12,2,'switch'));
 const tools=(narrow||large?'':act('refresh','刷新','refresh',19))+act('search','搜索','roomQuery',20)+(narrow?'':act('list_unordered','切换列表','toList',20));
 return room()+panel('切换直播间',content,(wide||land?'lateral':'sheet')+' swap'+(ime?' imeScene':''), '',tools)+(ime?keyboard():'')
}
function qualityMenu(){
 let q=!has('line-menu'),l=!has('quality-menu');
 const ls=is('detail')?'线路 1 · 主线路  32 ms|线路 2 · 备用线路  48 ms':'线路 1|线路 2';
 return room()+panel('',(q?label('选择清晰度')+choices('原画 · 1080P60|蓝光|超清|高清'):'')+(l?label('选择线路')+choices(ls):'')+item('restart','恢复房间默认值','',''),'popup stream')
}
function watchPanel(){
 if(has('switch','switchIme','switchEmpty','switchEdge'))return switchRoom();
 if(has('stream','quality-menu','line-menu','merged-menu','qualityTight'))return qualityMenu();
 if(has('menu','menu-panel'))return room()+panel('',[['aspect_ratio','画面比例','默认比例'],['smartphone','是否横屏直播方向','自动识别'],['volume_up','房间音量',''],['timer','定时关闭',''],['arrow_left_right','切换直播间',''],['record_circle','录制',''],['film','直播回放',''],['snapshot','截取视频帧','长按保存原图'],['cast','投屏',''],['route','获取直链',''],['bar_chart','播流信息',''],['share_forward','分享',''],['external_link','在浏览器打开',''],['localTools','本地互动体验','']].map(x=>item(...x,'','menuItem')).join(''),'popup roomActions');
 let content=choices(entry.rows);
 if(has('sleep'))content=chips('关闭|15 分钟|30 分钟|60 分钟')+slider('定时关闭',40,'40 分钟')+item('moon','仅关闭当前直播间','',toggle());
 if(has('gain','volume'))content=slider('房间音量',76,'76%')+slider('音量增益',40,'1.2×')+item('volume_mute','静音','',toggle(false));
 if(has('info','details'))content=mediaRow(0,'哔哩哔哩 · 直播中','')+list(['房间号|135627','清晰度|原画 1080P60','编码|H.264 / AAC','当前线路|线路 1','帧率|60 fps','实时速率|1.8 MB/s'].map(t=>item('',arr(t)[0],'',txt(arr(t)[1],'muted'))).join(''));
 if(has('orientation','fit','portrait-fit','portrait'))content=choices(has('orientation')?'自动识别|横屏直播|竖屏直播':'默认比例|完整显示|填满画面|拉伸|16:9|4:3')+note('长按选项查看说明');
 return room()+panel(entry.title,content,has('orientation','fit','portrait-fit')?'popup':'')
}
function chatPanel(){
 if(has('conversation','super','chat-wide','running','portrait','gift-effect','gift-banner','composer','local','chat-full'))return room();
 if(has('message','messagePlus'))return room()+panel('弹幕详情',message(6)+list(item('send_plane_2','跟发到本地')+item('file_copy','复制文字')+item('user_unfollow','屏蔽此用户')));
 let section=has('filter','blocks')?1:has('more')?2:0;
 let content=[chips('顶部 20%|均衡 50%|底部 35%|全屏',1)+list(slider('画面顶部占用高度',75,'75%')+slider('透明度',90,'90%')+slider('滚动速度',56,'120 px/s')+slider('字号',38,'16 px')+slider('描边宽度',25,'1.5 px')),search('添加屏蔽关键词')+list(item('filter_3','屏蔽重复弹幕','',toggle())+item('gift','隐藏礼物','',toggle(false))+item('user','屏蔽用户','2 位用户')),list(item('chat_3','显示粉丝牌','',toggle())+item('chat_voice','全屏醒目留言入口','',toggle())+item('history','本地弹幕记录')+item('refresh','恢复默认设置'))][section];
 return room()+panel('弹幕设置',chips('外观|屏蔽管理|更多',section,'segment')+box(txt('山野阿澈  ·  今天的雪山真美','sampleColor')+txt('实时预览    16 px    90%','meta'),'dpreview')+content)
}
