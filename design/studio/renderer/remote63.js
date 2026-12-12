// Sync exchanges selected data. A controller instead operates a receiver.
// Both use local samples. No listener or network is created in the browser.
function remoteState63(stage=mode){
 return {phase:stage,local:stage!=='error'&&id==='route.RemoteSync',allow:false,cookies:false,code:false,pause:false,level:55,pending:false,manual:stage==='scroll1',choice:null,peer:'客厅电视',last:''}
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
 if(control)return label('当前设备')+list(device+mediaRow(0,s.pause?'已暂停':'正在播放',act(s.pause?'play_fill':'pause_fill',s.pause?'播放':'暂停','peerPause')));
 return label('当前设备')+list(device+row(btn('接收配置','download','pale pullData')+btn('发送配置','upload','primary pushData'),'dataDir')+
   box(txt('接收前可预览变化，发送前可选择内容。','words muted'),'pairHint'));
}
function localReceiver(s,control){
 const name=control?'允许其他设备遥控':'开启局域网同步',hint=control?'接收同一网络内的遥控请求':'让同一网络内的设备发现本机';
 const row1=item(control?'tv':'cast',name,hint,toggle(s.local),'localReceiver');
 const token=box(row(txt('本机配对码','meta')+spacer+btn(s.code?'收起':'显示','','plain revealCode'),'pairHead')+
  row(txt(s.code?'000 000':'••• •••','pairCode')+spacer+act('qr_scan','显示配对二维码','pairQR'))+
  txt('配对前，请先核对对方的设备名称。','words muted'),'pairInfo');
 const extra=control?item('picture_in_picture_2','允许接收屏幕镜像',s.local?'收到请求后单独确认':'先允许其他设备遥控',toggle(s.local&&s.allow),'allowMirror'+(s.local?'':' disabled')):item('lock','同步平台登录状态','仅在信任的设备间使用',toggle(s.cookies),'shareLogin');
 return label('本机')+list(row1+(s.local?token:'')+extra)
}
function manualWays(control,s){
 if(s.manual)return label('手动连接')+box(row(ic('computer',18)+txt('设备地址','meta')+spacer+btn('收起','','plain collapsePeer'),'manualLabel')+row(txt('输入对方的地址与端口','words muted'),'input addressPeer')+
  row(txt('输入六位配对码','words muted'),'input peerDigits')+btn('下一步','','primary nextPeer'),'manualForm');

 const manual=item('link','手动填入地址','输入对方设备提供的地址',ic('arrow_right_s',18),'manualPeer');
 const scan=desktop?'':item('qr_scan','扫码连接','扫描对方的配对二维码',ic('arrow_right_s',18),'scanPeer');
 return label('其他连接方式')+list(scan+manual+(control?item('settings_3','屏幕共享提示','管理接收时的提醒方式',ic('arrow_right_s',18),'hintPeer'):''))
}
function controlFace(s){
 const key=(icon,t,code)=>act(icon,t,'peerKey key'+code,23);
 const center=btn('确定','','primary peerKey cmdOK');
 const remote=box(key('arrow_up_s','向上','Up')+key('arrow_left_s','向左','Left')+center+key('arrow_right_s','向右','Right')+key('arrow_down_s','向下','Down'),'controllerPad');
 const system=row(key('arrow_go_back','返回上一级','Back')+key('home','回到首页','Home')+key('menu','菜单','Menu'),'controllerNav');
 const volume=row(act('subtract','减小音量','peerMinus',17)+box(slider('电视音量',s.level,s.level+'%'),'levelTrack')+act('add','增大音量','peerPlus',17),'levelRow');
 return label('遥控器')+box(remote+system+volume,'controllerCard');
}
function mirrorStage63(s){
 const picture=box(media('fly_2.jpg','receiveFrame'),'frameArea');
 const bar=remoteTitle('接收屏幕镜像',btn('停止接收','','plain stopMirror'));
 return shell(bar+picture+row(ic('cast',18)+col(s.peer+' · 正在接收','结束后返回之前的页面。')+act('fullscreen','放大画面','mirrorExpand'),'mirrorBottom'),-1,'remote63 mirroring63')
}
function remotePage63(s=remoteState63()){
 if(id==='route.ScreenMirror')return mirrorStage63(s);
 const ctrl=id==='route.PlaybackRemote',ok=s.phase==='connected',bad=s.phase==='error';
 const heading=ctrl?'播放遥控':'局域网设备同步';
 const bar=remoteTitle(heading,ok?txt('已连接','linked'):bad?'':act('refresh','刷新附近设备','refreshPeer'));
 const peers=nearbyState(s,ctrl);
 const controlMore=label('发送到电视')+list(item('link','推送链接或文字','',ic('arrow_right_s',18),'sendUrl')+item('cast','共享本机屏幕','共享前需单独确认',ic('arrow_right_s',18),'castPeer'));
 const local=localReceiver(s,ctrl);
 const left=ctrl&&ok?peers+controlMore:local;
 const right=ctrl&&ok?controlFace(s):peers+(!ok?manualWays(ctrl,s):item('exchange','更换设备','先断开当前连接',ic('arrow_right_s',17),'newPeer'));
 const reverse=bad||(!ctrl&&ok);
 const leftPanel=box(left,'peerLocal'),rightPanel=box(right,'peerRemote');
 const layout=box(reverse&&!wide&&!land?rightPanel+leftPanel:leftPanel+rightPanel,'peerGrid'+(ctrl&&ok?' padActive':''));
 return shell(bar+box(layout,'pageInner peerBody'),-1,'remote63')
}
