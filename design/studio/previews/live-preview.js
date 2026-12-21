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
// The preview owns only an elapsed position in a fixed 100-second sample.
// A confirmed room or rendition change starts a separate sample timeline.
function bindLiveRuler63(root,owner){
 const player=root.querySelector('.plControls')?.closest('.picture'),area=player?.querySelector('.transport');
 const prefs=prefDraft();
 if(!area||!prefs['setting.live_play_rewind']||player.classList.contains('replay')||
    player.clientHeight<100||player.clientWidth<230||player.closest('.stTv'))return;
 const identity=[current.profile,owner.code||'',owner.name||'',owner.quality||'',owner.line||''].join('/');
 if(owner.rewindState?.identity!==identity)owner.rewindState={identity,cursor:100};
 const state=owner.rewindState;
 const controls=area.querySelector('.plControls');
 if(!controls)return;
 area.querySelector('.plWindow')?.remove();
 const row=iframeDoc.createElement('div');
 row.className='plWindow';
 row.innerHTML='<button class="plOffset" aria-label="查看直播回退详情"></button>'+
  '<input class="plSeek" type="range" min="0" max="100" step="1" aria-label="直播回退">'+
  '<button class="plLive" aria-label="返回直播" title="返回直播">'+frame.mediaGlyph('liveEdge',20)+'<span>返回直播</span></button>';
 area.insertBefore(row,controls);
 const slider=row.querySelector('.plSeek'),delay=row.querySelector('.plOffset');
 const home=row.querySelector('.plLive');
 const draw=pos=>{
  const distance=100-pos;
  const time=[Math.floor(distance/60),distance%60].map(n=>String(n).padStart(2,'0')).join(':');
  delay.textContent='−'+time;
  const tip='距直播 '+time+' · 缓存示例 01:40 · 72 MiB / '+(prefs['setting.live_play_rewind_storage']||'1 GiB');
  delay.title=tip;delay.setAttribute('aria-label','直播回退 · '+tip);
  slider.value=String(pos);slider.setAttribute('aria-valuetext','距直播 '+time);
  home.classList.toggle('plDelayed',distance>0);
 };
 const currentOwner=()=>owner.rewindState===state&&row.isConnected;
 delay.onclick=e=>{
  e.stopPropagation();
  if(!currentOwner())return;
  demoRoom.rulerPanel={state,origin:current.key};previewTo('ui.room.rewind')
 };
 slider.oninput=()=>draw(Number(slider.value));
 slider.onchange=()=>{if(currentOwner())state.cursor=Number(slider.value)};
 slider.onpointercancel=()=>draw(state.cursor);
 slider.onkeydown=e=>{
  if(['ArrowUp','ArrowDown','ArrowLeft','ArrowRight','PageUp','PageDown','Home','End'].includes(e.key))e.stopPropagation()
 };
 home.onclick=e=>{
  e.stopPropagation();
  if(!currentOwner())return;
  state.cursor=100;draw(100);
  if(owner.paused){owner.paused=false;stationDraw(owner,'.plLive')}
  else if(current.id==='route.LivePlay'&&current.stage==='paused')goLiveStage('main',false)
 };
 draw(state.cursor)
}
function activeRuler63(){
 const panel=demoRoom.rulerPanel,from=trail.at(-1);
 return current.id==='ui.room.rewind'&&panel&&from?.key===panel.origin&&from.to===current.key?panel.state:null
}
// All three players share the same IME and draft rules as the inline field.
function localText63(value){
 const raw=value.trim();
 if(!raw)return '';
 if(typeof Intl.Segmenter!=='function')return Array.from(raw).slice(0,120).join('');
 const parts=[];
 for(const x of new Intl.Segmenter(undefined,{granularity:'grapheme'}).segment(raw)){
  if(parts.length===120)break;
  parts.push(x.segment)
 }
 return parts.join('')
}
function quickMessage63(owner,publish){
 const board=current.key,doc=iframeDoc,field=E('input');
 field.placeholder='仅自己可见';field.setAttribute('aria-label','本地弹幕，仅自己可见');
 field.value=owner.draft||'';
 let composing=false;
 const valid=()=>present&&current.key===board&&doc===iframeDoc;
 const save=()=>{if(!composing&&valid())owner.draft=field.value};
 const send=()=>{
  if(composing||!valid())return;
  const text=localText63(field.value);
  if(!text){field.focus();return}
  if(publish(text)===false)return;
  owner.draft='';closeModal()
 };
 field.oninput=save;
 field.oncompositionstart=()=>{composing=true};
 field.oncompositionend=()=>{composing=false;save()};
 field.onkeydown=e=>{
  if(e.key==='Enter'&&!e.isComposing&&!composing){e.preventDefault();e.stopPropagation();send()}
 };
 modal('发送本地弹幕 · 仅自己可见',field,B('发送',send,'solid'));field.focus()
}
// Share the actual command handlers with the full-size toolbar. A
// visible line selector on a wide player never opens this overflow.
function compactCommands63(node){
 if(!node.matches('.plMerged'))return false;
 const bar=node.closest('.plControls');
 if(!bar)return false;
 const hidden=Array.from(bar.querySelectorAll(':scope > .refresh,:scope > .stRefresh,:scope > .chatSwitch'))
   .filter(item=>item.ownerDocument.defaultView.getComputedStyle(item).display==='none');
 if(!hidden.length)return false;
 const key=current.key;
 const choices=[bar.querySelector('.plQuality'),bar.querySelector('.plLine'),...hidden].filter(Boolean);
 modal('画质与线路',...choices.map(item=>B(item.title||item.getAttribute('aria-label'),()=>{
   closeModal();
   if(!present||key!==current.key||!bar.isConnected)return;
   demoClick({target:item})
 })));
 return true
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
  quickMessage63(demoRoom,message=>{
   const n=iframeDoc.createElement('span');n.className='fly';n.textContent=message;
   n.style.cssText='top:60%;left:12%;right:12%;white-space:nowrap;overflow:hidden;text-overflow:ellipsis';
   (screen||node.closest('.picture')).append(n);setTimeout(()=>n.remove(),4400)
  })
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
