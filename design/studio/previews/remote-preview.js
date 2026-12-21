// Standalone local demonstration. No discovery packets, credentials or real QR tokens.
const peerSessions=new Map();
// Simulation only. Reference boards never open a real media stream or device.
function bindMirrorClock63(root,s,finish){
 const node=root.querySelector('.mirrorClock');
 if(!node||!s.recordAt)return;
 const started=s.recordAt;
 const tick=()=>{
  if(!present||!node.isConnected||node.ownerDocument!==iframeDoc||s.recordAt!==started)return;
  const seconds=Math.max(0,Math.floor((Date.now()-started)/1000));
  if(seconds>=600){finish();return}
  node.textContent=String(Math.floor(seconds/60)).padStart(2,'0')+':'+String(seconds%60).padStart(2,'0');
  setTimeout(tick,1000)
 };
 tick()
}

function peerSetup(){
 if(!present||!iframeDoc.querySelector('.remote63'))return;
 let s=peerSessions.get(current.key);
 if(!s){
  s=frame.remoteState63(current.stage);peerSessions.set(current.key,s);
 }else paintPeer(s)
 bindPeerForm(s)
}
function bindSampleSeek63(root,s){
 const track=root.querySelector('.r63scrub'),deck=s.deck;
 if(!track||!deck)return;
 const music=!!deck.music,owner=music?deck.song:deck.part,length=Number(track.max);
 const current=()=>track.isConnected&&deck===s.deck&&!deck.picker&&
   (music?deck.music&&deck.song===owner:deck.replay&&deck.part===owner);
 const clock=t=>Math.floor(t/60)+':'+String(t%60).padStart(2,'0');
 const paint=()=>{
  const stamp=clock(Number(track.value)),label=root.querySelector('.r63at');
  if(label)label.textContent=stamp;
  track.setAttribute('aria-valuetext',stamp+' / '+clock(length))
 };
 let cancelled=false;
 const cancel=()=>{
  cancelled=true;
  if(!current())return;
  track.value=String(music?deck.songTime:deck.pos);paint()
 };
 track.onpointerdown=()=>{cancelled=false};
 track.onpointercancel=cancel;
 track.onkeydown=e=>{
  if(e.key==='Escape'){e.preventDefault();cancel()}
  else cancelled=false
 };
 track.oninput=()=>{if(current()&&!cancelled)paint()};
 track.onchange=()=>{
  if(!current()||cancelled)return;
  const value=Number(track.value);
  if(music)deck.songTime=value;else deck.pos=value;
  paint()
 };
 paint()
}
function bindPeerForm(s){
 bindSampleSeek63(iframeDoc,s);
 for(const [cl,prop] of [['.addressPeer','address'],['.peerDigits','digits']]){
  const el=iframeDoc.querySelector(cl+' .words');if(!el)continue;
  el.setAttribute('aria-label',prop==='digits'?'示例配对码':'示例设备地址');
  el.contentEditable='plaintext-only';el.setAttribute('role','textbox');el.style.cssText='flex:1;user-select:text;min-height:26px;outline:none';
  if(!iframeDoc.querySelector('#manualHint')){
   const st=iframeDoc.createElement('style');st.id='manualHint';st.textContent='.manualForm [contenteditable]:empty:before{content:attr(data-hint)}';iframeDoc.head.append(st)
  }
  el.dataset.hint=el.textContent;el.textContent=s[prop]||'';
  el.oninput=()=>{
   const val=el.textContent,clean=prop==='digits'?val.replace(/\D/g,'').slice(0,6):val.slice(0,160);
   if(val!==clean)el.textContent=clean;
   s[prop]=clean
  };
  el.onkeydown=e=>{
   if(e.key==='Enter'&&!e.isComposing){
    e.preventDefault();e.stopPropagation();
    iframeDoc.querySelector(prop==='address'?'.peerDigits .words':'.nextPeer')[prop==='address'?'focus':'click']()
   }
  }
 }
}
function paintPeer(s,reset=false){
 const app=iframeDoc.querySelector('#app'),pos=app.querySelector('.peerBody')?.scrollTop||0;
 const keep=['mirrorRecord','mirrorShot','mirrorExpand'].find(key=>iframeDoc.activeElement?.classList.contains(key));
 app.innerHTML=frame.remotePage63(s);
 for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 for(const x of demoTargets()){x.tabIndex=0;x.setAttribute('role','button');x.style.cursor='pointer'}
 if(keep)app.querySelector('.'+keep)?.focus({preventScroll:true});
 const feed=app.querySelector('.peerBody');if(feed)feed.scrollTop=reset?0:pos;
 bindPeerForm(s);
 bindMirrorClock63(app,s,()=>{s.recordAt=0;s.last='达到录像上限，已保存至录制中心';paintPeer(s)})
}
function previewReceiverKey63(s,code){
 const d=s.deck??={replay:false,part:1,pos:1112,rate:1,station:0};
 const clamp=(x,hi)=>Math.max(0,Math.min(x,hi));
 const rates=[.5,1,1.5,2,3,4];
 if(['sampleLive','sampleReplay','sampleMusic'].includes(code)){
  d.music=code==='sampleMusic';d.song??=0;d.songTime??=73;
  d.replay=code==='sampleReplay';d.picker='';s.pause=false;d.full=false;return
 }
 if(d.music){
  const lengths=[263,252,228,196,248,231],count=lengths.length;
  if(d.picker==='queue'){
   if(code==='up'||code==='down')d.index=clamp(d.index+(code==='up'?-1:1),count-1);
   if(code==='ok'){d.song=d.index;d.songTime=0;s.pause=false}
   if(['ok','left','back'].includes(code))d.picker='';
  }else if(code==='menu'){d.picker='queue';d.index=d.song}
  else if(code==='previous'||code==='next'){
   if(code==='next'||d.songTime<=5)d.song=(d.song+(code==='next'?1:-1)+count)%count;
   d.songTime=0;s.pause=false
  }else if(['seekBack','seekForward','left','right'].includes(code)){
   d.songTime=clamp(d.songTime+(['seekForward','right'].includes(code)?10:-10),lengths[d.song])
  }else if(code==='toggle'||code==='ok')s.pause=!s.pause;
  else say(({back:'返回音乐列表',home:'首页'})[code]||'移动焦点');
  return
 }
 if(d.picker){
  if(code==='back'){d.picker='';return}
  if(code==='ok'){
   if(d.picker==='episodes'&&d.index!==d.part){d.part=d.index;d.pos=0;s.pause=false}
   if(d.picker==='speed')d.rate=rates[d.index];
   if(d.picker==='stations')d.station=d.index;
   d.picker='';return
  }
  const step={up:-1,down:1,left:-5,right:5}[code]||0;
  d.index=clamp(d.index+step,d.picker==='speed'?rates.length-1:d.picker==='episodes'?3:10);return
 }
 if(code==='up'&&d.replay)code='episodes';
 if(code==='left'||code==='right')code=d.replay?(code==='left'?'seekBack':'seekForward'):(code==='left'?'stations':'next');
 if(['stations','speed','episodes'].includes(code)){
  d.picker=code;d.index=code==='speed'?rates.indexOf(d.rate):code==='stations'?d.station:d.part;return
 }
 if(code==='toggle')s.pause=!s.pause;
 else if(code==='previous'||code==='next'){
  const delta=code==='next'?1:-1;
  if(d.replay){d.part=clamp(d.part+delta,3);d.pos=0;s.pause=false}
  else{d.station=(d.station+11+delta)%11;say('示例频道 '+(d.station+1))}
 }else if(code==='seekBack'||code==='seekForward')d.pos=clamp(d.pos+(code==='seekForward'?10:-10),2700);
 else if(code==='mute')d.muted=!d.muted;
 else if(code==='chat')d.chat=!d.chat;
 else if(code==='full')d.full=!d.full;
 else if(code==='back'&&d.full)d.full=false;
 else say(({up:'向上',down:'进入控制栏',ok:'显示播放控件',refresh:'重新加载示例',back:'返回',home:'首页'})[code]||'已选中')
}
function previewPlaylistInput63(){
   const owner=current.key,field=E('input'),help=E('p','','电视端已打开歌单输入框。此处只演示填写，确认由电视端完成。');
   field.maxLength=512;field.placeholder='歌单链接或编号';field.setAttribute('aria-label',field.placeholder);
   const submit=()=>{
    const text=field.value.trim();if(!text){field.focus();return}
    closeModal();if(!present||owner!==current.key)return;
    demoRoom.pendingListInput=text;
    previewTo('ui.tv.music-import-url','main','tv');
    if(current.id!=='ui.tv.music-import-url')delete demoRoom.pendingListInput
   };
   field.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing){e.preventDefault();submit()}};
   modal('手机输入 · 本地示例',field,help,B('取消',closeModal),B('填写',submit,'solid'));field.focus()
}
function peerClick(n){
 if(!n.closest('.remote63'))return false;
 const s=peerSessions.get(current.key);if(!s)return false;
 if(s.phase==='connected'&&n.dataset.rkey){
  const pressed=n.dataset.rkey;
  if(pressed==='enterList'){previewPlaylistInput63();return true}
  previewReceiverKey63(s,pressed);paintPeer(s);
  iframeDoc.querySelector('[data-rkey="'+pressed+'"]')?.focus({preventScroll:true});
  return true
 }
 const rr=()=>paintPeer(s,true);
 const open=(t,action)=>B(t,()=>{closeModal();action()},'wide');
 const halt=()=>B('取消',closeModal,'wide');
 const pair=()=>modal('与客厅电视配对',E('p','','本地预览仅模拟配对结果，不接入设备。'),
  open('确认连接',()=>{s.phase='connected';s.pause=false;s.manual=false;s.digits='';rr()}),
  open('模拟连接中断',()=>{s.phase='error';s.manual=false;s.digits='';rr()}),halt());
 const leave=()=>{s.phase='main';s.deck=null;s.manual=false;s.pause=false;s.digits='';rr()};
 const go=id=>previewTo('ui.remote.'+id);
 if(n.matches('.stopMirror,.mirroring63 .back')){
  const label=frame.uiText63;
  modal(label('停止接收镜像？'),E('p','',label(s.recordAt?'本段无声录像将结束并尝试保存至录制中心。':'停止后返回之前的页面。')),
    B(label('取消'),closeModal,'wide'),
    open(label('停止接收'),()=>{s.recordAt=0;s.big=false;s.last='';backPreview()}))
 }else if(n.matches('.mirrorShot')){
  s.last='镜像截图已保存';rr();say('仅模拟截图，不创建文件')
 }else if(n.matches('.mirrorRecord')){
  s.recordAt=s.recordAt?0:Date.now();
  s.last=s.recordAt?'录制中':'镜像录像已保存至录制中心';rr();say(frame.uiText63(s.last)+' · 预览')
 }else if(n.matches('.mirrorExpand')){
  s.big=!s.big;rr()
 }else if(n.matches('.localReceiver')){
  s.local=!s.local;if(!s.local){s.allow=false;s.code=false}paintPeer(s)
 }else if(n.matches('.allowMirror')){
  if(s.local){s.allow=!s.allow;paintPeer(s)}
 }else if(n.matches('.revealCode')){s.code=!s.code;paintPeer(s)}
 else if(n.matches('.pairQR'))modal('配对二维码',E('p','','示例设备不发放可用的配对凭据。可在另一端手动连接。'),open('查看手动连接',()=>{s.manual=true;rr()}),halt())
 else if(n.matches('.startPair,.scanPeer'))pair();
 else if(n.matches('.refreshPeer'))say('已刷新示例设备。');
 else if(n.matches('.peerName')){if(s.phase==='connected')say('已连接客厅电视');else pair()}
 else if(n.matches('.newPeer,.leavePeer')){
  if(s.phase==='connected')modal('断开与客厅电视的连接？',halt(),open('断开连接',leave));else leave()
 }else if(n.matches('.manualPeer,.collapsePeer')){s.manual=!s.manual;s.digits='';paintPeer(s);iframeDoc.querySelector('.manualForm')?.scrollIntoView({block:'nearest'})}
 else if(n.matches('.addressPeer,.peerDigits'))n.querySelector('.words').focus();
 else if(n.matches('.nextPeer')){
  if(!s.address?.trim()||s.digits?.length!==6)say('输入示例地址及六位示例配对码。');else pair()
 }else if(n.matches('.hintPeer'))go('capture-hint');
 else if(s.phase==='connected'&&n.matches('.pullData'))go('receive-preview');
 else if(s.phase==='connected'&&n.matches('.pushData'))go('send-parts');
 else if(s.phase==='connected'&&n.matches('.sendUrl'))go('push');
 else if(s.phase==='connected'&&n.matches('.castPeer'))go('screen');
 else if(s.phase==='connected'&&n.matches('.peerPause,.mediaRow')){s.pause=!s.pause;paintPeer(s)}
 else if(s.phase==='connected'&&n.matches('.peerMinus,.peerPlus')){
  s.level=Math.min(100,Math.max(0,s.level+(n.matches('.peerPlus')?5:-5)));paintPeer(s)
 }else if(n.matches('.peerKey'))say('模拟遥控 · '+(n.title||'确定'));
 else return false;
 return true
}
