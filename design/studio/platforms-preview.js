// Local preview, with no access to credentials, network or clipboard.
const plSessions=new Map();
const plBridge=';window.plGoto=i=>plServices63[i][1];';
function enterPl(){
 if(!present||!iframeDoc.querySelector('.pl63'))return;
 let state=plSessions.get(current.key);
 if(state)plRefresh(state);
 else{state=frame.plState63();plSessions.set(current.key,state);plBind(state)}
}
function plRefresh(s,reset=false){
 const app=iframeDoc.querySelector('#app'),top=app.querySelector('.plViewport')?.scrollTop||0;
 const fn=current.id==='route.SettingsAccount'?frame.accountShelf63:current.id==='route.Toolbox'?frame.linkWorkbench63:current.id.startsWith('route.BiliBili')?frame.plLogin63:frame.platformCard63;
 app.innerHTML=fn(s);plBind(s);app.querySelector('.plViewport').scrollTop=reset?0:top
}
function plBind(s){
 const d=iframeDoc;
 for(const el of d.querySelectorAll('.pl63 img[data-media]'))el.src=images(el.dataset.media);
 for(const el of demoTargets()){
  el.tabIndex=0;el.setAttribute('role','button');el.style.cursor='pointer';
  if(el.matches('.plFilter .opt,.plMode .opt'))el.setAttribute('aria-pressed',String(el.matches('.on')))
 }
 const field=d.querySelector('.plLink');
 if(!field)return;
 field.contentEditable='plaintext-only';field.setAttribute('role','textbox');field.setAttribute('aria-label','直播间地址或分享文字');
 const change=()=>{
  s.link=Array.from(field.textContent).slice(0,2048).join('');
  if(s.link!==field.textContent)field.textContent=s.link;
  s.choose=s.step='';s.copy=false;d.querySelector('.plReply')?.remove();
  const btn=d.querySelector('.plDirect'),active=!!s.link.trim();
  btn.classList.toggle('disabled',!active);btn.tabIndex=active?0:-1;btn.setAttribute('aria-disabled',String(!active));
  const action=d.querySelector('.plEntry .act'),clear=!!s.link;
  if(clear!==action.matches('.plErase')){
   const temp=d.createElement('div');temp.innerHTML=frame.linkWorkbench63(s);
   const target=temp.querySelector('.plEntry .act');target.setAttribute('role','button');target.tabIndex=0;action.replaceWith(target)
  }
 };
 field.oninput=e=>{if(!e.isComposing)change()};field.oncompositionend=change;
 field.onkeydown=e=>{
  if(e.isComposing)return;
  if(e.key==='Enter'&&!e.shiftKey){e.preventDefault();e.stopPropagation();change();d.querySelector('.plJump').click()}
  if(e.key==='Escape'&&field.textContent){e.preventDefault();e.stopPropagation();field.textContent='';change()}
 }
}
function plClick(n){
 if(!n.closest('.pl63'))return false;
 const s=plSessions.get(current.key);if(!s)return false;
 const index=()=>Array.from(n.parentNode.children).indexOf(n);
 let reset=false,focus='';
 if(n.matches('.back')){
  if(!s.local)return false;
  Object.assign(s,frame.plState63(),{section:s.section});reset=true;focus='[data-pl-site="15"]'
 }else if(n.matches('.plFilter .opt')){s.section=index();reset=true;focus='.plFilter .on'}
 else if(n.matches('.plRow')){
  const i=Number(n.dataset.plSite);
  if(i!==15){previewTo('route.'+frame.plGoto(i));return true}
  s.local=true;s.site=i;reset=true
 }else if(n.matches('.plMode .opt')){
  s.manual=index()===1;s.step='';s.guide=s.sample=s.err=s.scanned=false;reset=true;focus='.plMode .on'
 }else if(n.matches('.plRescan')){
  if(s.expired){s.expired=false;s.step='二维码区域已刷新 · 演示'}
  else{s.scanned=!s.scanned;s.step=s.scanned?'等待手机确认 · 演示':''}
  focus='.plRescan'
 }else if(n.matches('.plGuide')){s.guide=!s.guide;focus='.plGuide'}
 else if(n.matches('.plRenew')){s.opened=!s.opened;focus='.plRenew'}
 else if(n.matches('.plPaste,.plClear,.plSave')){
  s.sample=n.matches('.plPaste');s.err=false;s.step=s.sample?'已填入示例数据':n.matches('.plSave')?'演示完成，未保存登录信息。':'';focus=s.sample?'.plSave':'.plPaste'
 }else if(n.matches('.plExample,.plErase,.plCancel')){
  if(!n.matches('.plCancel'))s.link=n.matches('.plErase')?'':'https://live.bilibili.com/123';
  s.step=s.choose='';s.copy=false;focus='.plLink'
 }else if(n.matches('.plJump,.plDirect')){
  s.label=findRoomLink(s.link);s.copy=false;
  s.choose=!s.label?'error':n.matches('.plJump')?'open':'quality';
  s.step=!s.label?'请检查直播间链接后重试':s.choose==='open'?s.label:'选择画质';
  focus='.plReply .btn,.plPick .opt'
 }else if(n.matches('.plPick .opt')){
  if(s.choose==='quality'){s.quality=n.textContent;s.choose='line';s.step='选择线路 · '+s.quality;focus='.plPick .opt'}
  else{s.step=s.label+' · '+s.quality+' · '+n.textContent;s.choose='result';focus='.plCopy'}
 }else if(n.matches('.plCopy')){s.copy=true;s.step='演示结束，未写入剪贴板';focus='.plCancel'}
 else if(n.matches('.plOpen')){demoRoom.name=s.label;previewTo('route.LivePlay');return true}
 else if(n.matches('.plTool')){
  const route=['route.VideoCatalog','route.ReplayArchives','route.DouyuVod'][index()];
  if(route){previewTo(route);return true}
  s.step='直播间自动操作由客户端管理。';s.choose='tools';focus='.plCancel'
 }else return false;
 plRefresh(s,reset);
 const d=iframeDoc;
 if(s.scanned){const text=d.querySelector('.plRescan .contentText');if(text)text.textContent='取消扫码'}
 if(s.guide){const text=d.querySelector('.plHelp .plGuide .contentText');if(text)text.textContent='收起说明'}
 if(s.copy){const text=d.querySelector('.plCopy .contentText');if(text)text.textContent='模拟复制'}
 if(focus){const el=d.querySelector(focus);el?.focus({preventScroll:true});el?.scrollIntoView({block:'nearest'})}
 if(s.opened&&n.matches('.plRenew'))d.querySelector('.plRenewText')?.scrollIntoView({block:'nearest'});
 return true
}
