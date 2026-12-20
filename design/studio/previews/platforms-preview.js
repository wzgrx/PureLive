// Local preview, with no access to credentials, network or clipboard.
const plSessions=new Map();
const plBridge=';window.plGoto=i=>plServices63[i][1];window.plDomain=i=>plServices63[i][2];';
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
  if(el.matches('.plTimed')){el.setAttribute('role','switch');el.setAttribute('aria-checked',String(!!s.renew))}
  if(el.matches('.plFilter .opt,.plMode .opt'))el.setAttribute('aria-pressed',String(el.matches('.on')))
 }
 const status=d.querySelector('.plStatus');
 if(status){
  status.tabIndex=0;status.setAttribute('role','button');
  status.title=s.readFailed?'Studio · 恢复正常读取':'Studio · 模拟单个平台暂时读取失败';
  const toggle=()=>{
   s.readFailed=!s.readFailed;s.section=0;s.query='';
   plRefresh(s,true);iframeDoc.querySelector('.plStatus')?.focus();
   say(s.readFailed?'哔哩哔哩 · 选中后演示重试':'恢复本地示例')
  };
  status.onclick=toggle;
  status.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();e.stopPropagation();toggle()}}
 }
 const search=d.querySelector('.plSiteQuery');
 if(search){
  const clear=d.querySelector('.plAllSites');
  const filter=()=>{
   s.query=search.value;const query=s.query.trim().toLowerCase();let total=0;
   for(const group of d.querySelectorAll('.plDomestic,.plOverseas')){
    let count=0;
    for(const row of group.querySelectorAll('[data-pl-site]')){
     const id=+row.dataset.plSite;
     const text=[row.querySelector('.name')?.textContent||row.textContent,frame.plDomain(id),id===0?'B站 哔站':''].join(' ').toLowerCase();
     row.hidden=s.section===1||s.section===2&&s.readFailed&&id===0||!text.includes(query);if(!row.hidden)count++;
    }
    const title=group.querySelector('.label');
    if(title)title.textContent=(group.matches('.plDomestic')?'国内平台':'海外平台')+' · '+count;
    group.hidden=count===0;total+=count;
   }
   d.querySelector('.plNoSite').hidden=total!==0;
  };
  search.value=s.query||'';filter();search.oninput=filter;
  clear.tabIndex=0;clear.setAttribute('role','button');
  clear.onclick=()=>{s.section=0;s.query='';plRefresh(s,true);iframeDoc.querySelector('.plSiteQuery')?.focus()};
  clear.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();clear.click()}};
 }
 const field=d.querySelector('.plLink');
 if(!field)return;
 field.contentEditable='plaintext-only';field.setAttribute('role','textbox');field.setAttribute('aria-label','直播间地址或分享文字');
 const change=()=>{
  s.link=field.textContent.slice(0,16385);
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
 if(n.matches('.plChatAccess,.plTwAction')||n.matches('.back')&&s.twStep){
  const states={plChatAccess:s.twPaired?'paired':'guest',plTwStart:'waiting',plTwExpire:'expired',
   plTwApprove:'paired',plTwLost:'lost',plTwConfirm:'remove',plTwKeep:'paired',plTwRemove:'guest',
   plTwManual:'manual',plTwCancel:'guest',plTwGuest:'guest',plTwBack:''};
  const k=Object.keys(states).find(key=>n.classList.contains(key))||'plTwBack';
  s.twStep=k==='plTwBack'&&s.twStep==='remove'?'paired':states[k];
  if(k==='plTwRemove'||k==='plTwLost')s.twPaired=false;
  if(k==='plTwApprove')s.twPaired=true;
  reset=true;focus=s.twStep?'.plTwDetails .btn':'.plChatAccess'
 }else if(n.matches('.back')){
  if(!s.local)return false;
  Object.assign(s,frame.plState63(),{section:s.section,query:s.query});reset=true;focus='[data-pl-site="15"]'
 }else if(n.matches('.plFilter .opt')){s.section=index();reset=true;focus='.plFilter .on'}
 else if(n.matches('.plRow')){
  const i=Number(n.dataset.plSite);
  if(i===0&&s.readFailed){
   const key=current.key;
   modal('暂时读不到本机登录资料',E('p','','已有记录仍在。请检查设备的密钥服务后重试。'),
    B('重新读取',()=>{
     closeModal();
     if(current.key!==key||plSessions.get(key)!==s)return;
     s.readFailed=false;plRefresh(s,false);
     iframeDoc.querySelector('[data-pl-site="0"]')?.focus();say('Studio · 本地示例已恢复')
    },'solid'),B('返回',closeModal));return true
  }
  if(i!==15){previewTo('route.'+frame.plGoto(i));return true}
  s.local=true;s.site=i;reset=true
 }else if(n.matches('.plMode .opt')){
  s.manual=index()===1;s.step='';s.guide=s.sample=s.err=s.scanned=false;reset=true;focus='.plMode .on'
 }else if(n.matches('.plRescan')){
  if(s.expired){s.expired=false;s.step='二维码区域已刷新 · 演示'}
  else{s.scanned=!s.scanned;s.step=s.scanned?'等待手机确认 · 演示':''}
  focus='.plRescan'
 }else if(n.matches('.plGuide')){s.guide=!s.guide;focus='.plGuide'}
 else if(n.matches('.plTimed')){s.renew=!s.renew;focus='.plTimed'}
 else if(n.matches('.plRenew')){s.opened=!s.opened;focus='.plRenew'}
 else if(n.matches('.plPaste,.plClear,.plSave')){
  s.sample=n.matches('.plPaste');s.err=false;s.step=s.sample?'已填入示例数据':n.matches('.plSave')?'演示完成，未保存登录信息。':'';focus=s.sample?'.plSave':'.plPaste'
 }else if(n.matches('.plExample,.plErase,.plCancel')){
  if(!n.matches('.plCancel'))s.link=n.matches('.plErase')?'':'https://live.bilibili.com/123';
  s.step=s.choose='';s.copy=false;focus='.plLink'
 }else if(n.matches('.plJump,.plDirect')){
  const original=s.link;
  if(n.matches('.plJump')&&studioAddresses63(original,()=>original===s.link&&plSessions.get(current.key)===s,
      label=>{s.label=s.step=label;s.copy=false;s.choose='open';plRefresh(s)}))return true;
  const links=findRoomLinks(studioUnwrap63(original))||[];
  const select=label=>{
   s.label=label;s.copy=false;
   s.choose=!s.label?'error':n.matches('.plJump')?'open':'quality';
   s.step=!s.label?'请检查直播间链接后重试':s.choose==='open'?s.label:'选择画质';
   focus='.plReply .btn,.plPick .opt'
  };
  if(links.length>1){
   modal('选择直播间',...links.map(label=>B(label,()=>{
    closeModal();if(original!==s.link||plSessions.get(current.key)!==s)return;
    select(label);plRefresh(s);iframeDoc.querySelector(focus)?.focus()
   },'wide')),B('取消',closeModal,'wide'));
   return true
  }
  select(links[0]||'')
 }else if(n.matches('.plPick .opt')){
  if(s.choose==='quality'){s.quality=n.textContent;s.choose='line';s.step='选择线路 · '+s.quality;focus='.plPick .opt'}
  else{s.step=s.label+' · '+s.quality+' · '+n.textContent;s.choose='result';focus='.plCopy'}
 }else if(n.matches('.plCopy')){s.copy=true;s.step='演示结束，未写入剪贴板';focus='.plCancel'}
 else if(n.matches('.plOpen')){demoRoom.name=s.label;previewTo('route.LivePlay');return true}
 else if(n.matches('.plTool')){
  const route=['route.Search',null,'route.ReplayArchives','route.VideoCatalog'][index()];
  if(route){previewTo(route);return true}
  s.step='在客户端中选择本地视频。离线预览不会读取个人文件。';s.choose='tools';focus='.plCancel'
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
