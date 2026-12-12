// Screen transitions in the offline live-room prototype. No host/player actions.
function goLiveStage(stage='main',remember=true){
 const target=selectSpec(getRecord('route.LivePlay'),current.profile,stage);
 if(target?.stage===stage&&target.profile===current.profile){
  if(target.key===current.key)return;
  if(remember)previewTo('route.LivePlay',stage);else go(target)
 }else if(stage==='lock'||stage==='clean'||stage==='paused')localPlayback(stage);
 else if(stage==='super')previewTo('ui.chat.super');
 else if(stage==='pip')previewTo('detail.floating');
 else previewTo('route.LivePlay',stage)
}
function localPlayback(change){
 const picture=iframeDoc.querySelector('.livePage .picture');if(!picture)return;
 const active=picture.querySelector('.temporaryLive');
 if(active){active.remove();for(const n of picture.querySelectorAll('[data-was-visible]')){delete n.dataset.wasVisible;n.style.removeProperty('display')}return}
 if(change==='lock'||change==='clean'){
  for(const n of qa('.transport,.vtop,.lockControl,.vertInfo',picture)){if(!n.hidden){n.style.setProperty('display','none','important');n.dataset.wasVisible='true'}}
 }
 const node=iframeDoc.createElement('div');
 node.className='temporaryLive '+(change==='lock'?'lockControl':change==='clean'?'showControls':'bigPlay resumeLive');
 node.innerHTML=change==='lock'?'<span title="解锁" class="act unlockNow">'+frame.ic('lock_2_fill')+'</span>':change==='paused'?frame.ic('play_fill',28):'';
 if(change==='clean')node.style.cssText='position:absolute;inset:0';
 node.tabIndex=0;node.setAttribute('role','button');picture.append(node)
}
function playerClick(node){
 if(current.id!=='route.LivePlay'||!node.closest('.livePage'))return false;
 const stage=current.stage,screen=iframeDoc.querySelector('.livePage .picture');
 function returnLive(to='main'){
  const prev=lookup(trail.at(-1)?.key);
  if(prev?.id==='route.LivePlay'&&trail.at(-1).to===current.key)backPreview();
  else{trail=[];goLiveStage(to,false)}
 }
 if(node.closest('.temporaryLive')||(node.matches('.run')&&screen?.querySelector('.temporaryLive')))localPlayback();
 else if(node.matches('.superOpen,[title="醒目留言"]'))previewTo('ui.chat.super');
 else if(node.matches('.retryChat')){
  node.closest('.chatRetry').remove();const chats=iframeDoc.querySelector('.chats');
  chats.insertAdjacentHTML('beforeend','<div class="chatStatus">已重新连接弹幕</div>');chats.scrollTop=chats.scrollHeight
 }
 else if(node.matches('.liveQuickSend')){
  const input=E('input');input.placeholder='发送本地弹幕，仅自己可见';input.maxLength=120;
  function send(){
   const message=input.value.trim();if(!message)return;
   const n=iframeDoc.createElement('span');n.className='fly';n.textContent=message;n.style.cssText='top:60%;left:12%;right:12%;white-space:nowrap;overflow:hidden;text-overflow:ellipsis';
   screen.append(n);closeModal();setTimeout(()=>n.remove(),4400)
  }
  input.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing){e.preventDefault();send()}};
  modal('发送本地弹幕',input,B('发送',send,'solid'));input.focus()
 }
 else if(node.matches('.lockNow'))localPlayback('lock');
 else if(node.matches('.unlockNow,.showControls'))returnLive('full');
 else if(node.matches('.resumeLive,.run')){
  if(stage==='paused')returnLive();
  else if(['full','vertical','super','lost'].includes(stage))localPlayback('paused');
  else goLiveStage('paused')
 }
 else if(node.matches('.screen'))stage==='full'||stage==='vertical'?returnLive():goLiveStage('full');
 else if(node.matches('.retryStream,.refresh')){
  goLiveStage('loading',false);
  const loading=current.key;setTimeout(()=>{if(present&&current.key===loading)goLiveStage('main',false)},520)
 }
 else if(node.matches('.pickStream'))previewTo('ui.room.merged-menu');
 else if(node.matches('.livePip'))goLiveStage('pip');
 else if(node.matches('.popBack'))returnLive();
 else if(node.matches('.popClose')){trail=[];go(selectSpec(getRecord('route.Favorite'),current.profile))}
 else if(node.matches('.miniPause')){
  node.dataset.paused=node.dataset.paused?'':'1';node.title=node.dataset.paused?'播放小窗':'暂停小窗';node.setAttribute('aria-label',node.title);node.innerHTML=frame.ic(node.dataset.paused?'play_fill':'pause_fill',24)
 }
 else if(node.matches('.chatHead .tab')){
  const messages=node.textContent.includes('醒目留言');
  if(messages&&stage!=='super')goLiveStage('super');
  if(!messages&&stage==='super')returnLive()
 }
 else if(node.matches('.liveExit,.back')&&screen?.classList.contains('full'))returnLive();
 else if(node.matches('[title="音量"]'))previewTo('ui.room.volume');
 else if(node.matches('.vertInfo .follow')){
  const text=node.querySelector('.contentText');text.textContent=text.textContent==='关注'?'已关注':'关注'
 }else return false;
 return true
}
