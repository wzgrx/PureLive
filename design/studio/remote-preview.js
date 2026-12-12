// Standalone local demonstration. No discovery packets, credentials or real QR tokens.
const peerSessions=new Map();
function peerSetup(){
 if(!present||!iframeDoc.querySelector('.remote63'))return;
 let s=peerSessions.get(current.key);
 if(!s){
  s=frame.remoteState63(current.stage);peerSessions.set(current.key,s);
 }else paintPeer(s)
 bindPeerForm(s)
}
function bindPeerForm(s){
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
 app.innerHTML=frame.remotePage63(s);
 for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 for(const x of demoTargets()){x.tabIndex=0;x.setAttribute('role','button');x.style.cursor='pointer'}
 const feed=app.querySelector('.peerBody');if(feed)feed.scrollTop=reset?0:pos;
 bindPeerForm(s)
}
function peerClick(n){
 if(!n.closest('.remote63'))return false;
 const s=peerSessions.get(current.key);if(!s)return false;
 const rr=()=>paintPeer(s,true);
 const open=(t,action)=>B(t,()=>{closeModal();action()},'wide');
 const halt=()=>B('取消',closeModal,'wide');
 const pair=()=>modal('与客厅电视配对',E('p','','本地预览仅模拟配对结果，不接入设备。'),
  open('确认连接',()=>{s.phase='connected';s.pause=false;s.manual=false;s.digits='';rr()}),
  open('模拟连接中断',()=>{s.phase='error';s.manual=false;s.digits='';rr()}),halt());
 const leave=()=>{s.phase='main';s.manual=false;s.pause=false;s.digits='';rr()};
 const go=id=>previewTo('ui.remote.'+id);
 if(n.matches('.stopMirror,.mirroring63 .back')){
  modal('停止接收镜像？',E('p','','停止后返回之前的页面。'),halt(),open('停止接收',backPreview))
 }else if(n.matches('.mirrorExpand')){
  const app=iframeDoc.querySelector('.mirroring63'),foot=app.querySelector('.mirrorBottom');
  foot.querySelector('.col').hidden=!foot.querySelector('.col').hidden;
  foot.querySelector('.col').style.visibility=foot.querySelector('.col').hidden?'hidden':'';
  const key=foot.querySelector('.mirrorExpand');key.title=foot.querySelector('.col').hidden?'还原画面':'放大画面';key.setAttribute('aria-label',key.title);
  foot.style.minHeight=foot.querySelector('.col').hidden?'44px':'';
  say('停止接收一直保留在顶部。')
 }else if(n.matches('.localReceiver')){
  s.local=!s.local;if(!s.local){s.allow=false;s.code=false}paintPeer(s)
 }else if(n.matches('.shareLogin')){
  if(s.cookies){s.cookies=false;paintPeer(s)}
  else modal('包含平台登录状态？',E('p','','仅在受信任的设备之间同步。预览中不会读取账号。'),halt(),open('本次包含',()=>{s.cookies=true;paintPeer(s)}))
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
