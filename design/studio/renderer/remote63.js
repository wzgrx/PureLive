// Sync exchanges selected data. A controller instead operates a receiver.
// Both use local samples. No listener or network is created in the browser.
function remoteState63(stage=mode){
 return {phase:stage,local:stage!=='error'&&id==='route.RemoteSync',allow:false,code:false,pause:false,level:55,pending:false,manual:stage==='scroll1',choice:null,peer:'客厅电视',last:''}
}
function remoteTitle(title,right=''){
 return head(title,right)
}
function nearbyState(s,control){
 const problem=s.phase==='error',ok=s.phase==='connected';
 const status=problem?'连接已断开':ok?'已连接':'同一局域网';
 const device=item('tv',s.peer,status,ok?btn('断开','','plain leavePeer'):problem?'':btn(control?'配对':'连接','','pale startPair'),'peerName');
 const search=s.manual?'':item('computer','书房电脑','离线',txt('暂不可用','meta'),'disabled');
 if(problem)return label('上次连接')+list(device+box(txt('请检查两台设备是否在同一局域网。','words')+
 row(btn('更换设备','','plain newPeer')+btn('重新连接','refresh','primary startPair'),'resolveLink'),'linkReason'));
 if(!ok)return s.manual?'':label('附近设备')+list(device+search);
 if(control)return label('当前设备')+list(device+(s.deck?.picker?label('正在选择'):mediaRow(0,s.pause?'已暂停':'正在播放',act(s.pause?'play_fill':'pause_fill',s.pause?'播放':'暂停','peerPause'))));
 return label('当前设备')+list(device+row(btn('接收配置','download','pale pullData')+btn('发送配置','upload','primary pushData'),'dataDir')+
   box(txt('接收前可预览变化，发送前可选择内容。','words muted'),'pairHint'));
}
function localReceiver(s,control){
 const name=control?'允许其他设备遥控':'允许本机接收连接',hint=control?'接收同一网络内的遥控请求':'仅限可信局域网。每次请求都需确认，十分钟后自动关闭。';
 const row1=item(control?'tv':'cast',name,hint,toggle(s.local),'localReceiver');
 const token=box(row(txt('本机配对码','meta')+spacer+btn(s.code?'收起':'显示','','plain revealCode'),'pairHead')+
  row(txt(s.code?'000 000':'••• •••','pairCode')+spacer+act('qr_scan','显示配对二维码','pairQR'))+
  txt('配对前，请先核对对方的设备名称。','words muted'),'pairInfo');
 const extra=control?item(s.local&&s.allow?'shareScreenActive':'shareScreen','允许接收屏幕镜像',s.local?'收到请求后单独确认':'先允许其他设备遥控',toggle(s.local&&s.allow),'allowMirror'+(s.local?'':' disabled')):item('lock','不传输登录信息','本地互动记录需要单独选择。','','disabled');
 return label('本机')+list(row1+(s.local?token:'')+extra)
}
function manualWays(control,s){
 if(s.manual)return label('手动连接')+box(row(ic('computer',18)+txt('设备地址','meta')+spacer+btn('收起','','plain collapsePeer'),'manualLabel')+row(txt('输入对方的地址与端口','words muted'),'input addressPeer')+
  row(txt('输入六位配对码','words muted'),'input peerDigits')+btn('下一步','','primary nextPeer'),'manualForm');

 const manual=item('link','手动填入地址','输入对方设备提供的地址',ic('arrow_right_s',18),'manualPeer');
 const scan=desktop?'':item('qr_scan','扫码连接','扫描对方的配对二维码',ic('arrow_right_s',18),'scanPeer');
 return label('其他连接方式')+list(scan+manual+(control?item('settings_3','屏幕共享提示','管理接收时的提醒方式',ic('arrow_right_s',18),'hintPeer'):''))
}
// Local controller state, shared by the app and browser boards. The preview
// switch chooses a sample receiver; it never changes an actual player.
function receiverDeck63(s,tools=false){
 const d=s.deck||{},playback=!!d.replay,part=d.part??1,picker=d.picker||'';
 const music=!!d.music,song=d.song??0;
 const pos=music?(d.songTime??73):(d.pos??1112),duration=music?[263,252,228,196,248,231][song]:2700;
 const clock=x=>Math.floor(x/60)+':'+String(x%60).padStart(2,'0');
 const press=(name,key,options={})=>{
  const {icon='',main=false,off=false,selected=false}=options;
  const cls='r63key '+(tools?'s63btn':'btn')+(main?' r63main':'')+(off?' disabled':'')+(selected?' r63on':'');
  return '<button type="button" class="'+cls+'" data-rkey="'+key+'"'+(tools?' data-sc="receiverKey"':'')+
    (off?' disabled':'')+' aria-label="'+safe(name)+'" title="'+safe(name)+'">'+(icon?ic(icon,24):safe(name))+'</button>'
 };
 const choose=row(txt('演示','muted')+press('直播','sampleLive',{selected:!playback&&!music})+
   press('回放','sampleReplay',{selected:playback})+press('音乐','sampleMusic',{selected:music})+
   press('歌单输入','enterList'),'r63demo');
 const pad=box(press('上','up',{icon:'arrow_up_s'})+press('左','left',{icon:'arrow_left_s'})+
   press('确定','ok',{main:true})+press('右','right',{icon:'arrow_right_s',off:picker==='queue'})+
   press('下','down',{icon:'arrow_down_s'}),'r63pad');
 const shown=music?(picker==='queue'?'播放队列 · '+(d.index+1)+' / 6':'正在播放 · '+(song+1)+' / 6'):
   picker==='episodes'?'分集 · 第 '+((d.index??part)+1)+' 集':
   picker==='speed'?'播放速度 · '+[.5,1,1.5,2,3,4][d.index]+'×':
   picker==='stations'?'房间列表 · '+(d.index+1):playback?'第 '+(part+1)+' 集 · '+(d.rate||1)+'×':'';
 const status=shown?row(txt(shown,'strong'),'r63now'):'';
 const meter=(playback||music)&&!picker?row(txt(clock(pos),'r63at')+
   '<input class="r63scrub" type="range" min="0" max="'+duration+'" value="'+pos+'" aria-label="'+
   (music?'播放进度':'回放进度')+'">'+txt(clock(duration)),'r63time'):'';
 const keys=picker?press('返回','back'):music?
   press('上一首','previous')+press(s.pause?'播放':'暂停','toggle',{main:true})+press('下一首','next')+
   press('后退 10 秒','seekBack')+press('播放队列','menu')+press('快进 10 秒','seekForward')+
   press('返回','back')+press('首页','home'):
   press(playback?'上一集':'上一台','previous',{off:playback&&part===0})+
   press(s.pause?'播放':'暂停','toggle',{main:true})+
   press(playback?'下一集':'下一台','next',{off:playback&&part===3})+
   (playback?press('后退 10 秒','seekBack')+press('播放速度','speed')+press('快进 10 秒','seekForward')+
    press('分集','episodes'):press('换台','stations'))+
   press('全屏','full',{selected:!!d.full})+press('弹幕','chat',{selected:!!d.chat})+
   press('静音','mute',{selected:!!d.muted})+press('刷新','refresh')+press('返回','back')+press('首页','home');
 return box(choose+box(pad+box(status+meter+box(keys,'r63grid'),'r63panel'),'r63body'),'r63deck')
}
function controlFace(s){
 const volume=row(act('subtract','减小音量','peerMinus',17)+box(slider('电视音量',s.level,s.level+'%'),'levelTrack')+act('add','增大音量','peerPlus',17),'levelRow');
 return label('遥控器')+box(receiverDeck63(s)+(s.deck?.picker||s.deck?.music?'':volume),'controllerCard');
}
function mirrorStage63(s){
 const note=s.big&&s.last&&s.last!=='录制中'?'<div role="status" class="mirrorNote">'+safe(uiText63(s.last))+'</div>':'';
 const picture=box(media('fly_2.jpg','receiveFrame')+note+(s.big?act('fullscreen_exit',uiText63('还原画面'),'mirrorExpand mirrorRestore'):''),'frameArea');
 const shot=uiText63(apple||desktop?'镜像截图':'截图存相册');
 const movie=uiText63(s.recordAt?'停止并保存':'镜像录像'),stop=uiText63('停止接收');
 const named=W>=850&&!large;
 const command=(name,icon,cls,wide,budget)=>{
  const chars=Array.from(name).reduce((sum,c)=>sum+(/[^\x00-\xff]/.test(c)?16:9),0);
  return wide&&chars+78<=budget?btn(name,icon,'plain '+cls):act(icon,name,cls)
 };
 const space=(W-240)/3;
 const actions=command(shot,s.last==='镜像截图已保存'?'snapshotActive':'snapshot','mirrorShot',named,space)+
   command(movie,s.recordAt?'stop_circle':'record','mirrorRecord',named,space)+
   command(stop,'close','stopMirror',W>=550&&!large,W<850?W-360:space);
 const clock='<time class="mirrorClock" role="timer">00:00</time>';
 const title=s.recordAt?(W<550?clock:safe(uiText63('无声录像 · {time}')).replace('{time}',clock)):
   safe(W<550?s.peer:uiText63('接收屏幕镜像'));
 const bar=row((W>=335?act('arrow_left',uiText63('返回'),'back'):'')+'<h1>'+title+'</h1>'+actions,'titlebar');
 const desc=uiText63(s.last||'无声录像保存至录制中心，单段最多 10 分钟或约 128 MiB').replaceAll(' MiB','\u00a0MiB');
 const foot=s.big?'':row((W>=550&&!large?ic('shareScreenActive',18):'')+col(s.peer+' · '+uiText63('正在接收'),desc)+act('fullscreen',uiText63('放大画面'),'mirrorExpand'),'mirrorBottom');
 return shell(bar+picture+foot,-1,'remote63 mirroring63')
}
function remotePage63(s=remoteState63()){
 if(id==='route.ScreenMirror')return mirrorStage63(s);
 const ctrl=id==='route.PlaybackRemote',ok=s.phase==='connected',bad=s.phase==='error';
 const heading=ctrl?'播放遥控':'局域网设备同步';
 const bar=remoteTitle(heading,ok?txt('已连接','linked'):bad?'':act('refresh','刷新附近设备','refreshPeer'));
 const peers=nearbyState(s,ctrl);
 const controlMore=label('发送到电视')+list(item('link','推送链接或文字','',ic('arrow_right_s',18),'sendUrl')+item('shareScreen','共享本机屏幕','共享前需单独确认',ic('arrow_right_s',18),'castPeer'));
 const local=localReceiver(s,ctrl);
 const left=ctrl&&ok?peers+(s.deck?.picker?'':controlMore):local;
 const right=ctrl&&ok?controlFace(s):peers+(!ok?manualWays(ctrl,s):item('exchange','更换设备','先断开当前连接',ic('arrow_right_s',17),'newPeer'));
 const reverse=bad||(!ctrl&&ok);
 const leftPanel=box(left,'peerLocal'),rightPanel=box(right,'peerRemote');
 const layout=box(reverse&&!wide&&!land?rightPanel+leftPanel:leftPanel+rightPanel,'peerGrid'+(ctrl&&ok?' padActive':''));
 return shell(bar+box(layout,'pageInner peerBody'),-1,'remote63')
}
