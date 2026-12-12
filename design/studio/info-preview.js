const archiveSessions=new Map();
function enterInfo(){
 if(!present||!['route.About','route.VersionHistory'].includes(current.id))return;
 let s=archiveSessions.get(current.key);
 if(!s){s={query:'',active:0,automatic:true};archiveSessions.set(current.key,s)}
 if(current.id==='route.About'){
  iframeDoc.querySelector('.updateSwitch .toggle')?.classList.toggle('checked',s.automatic);return
 }
 const el=iframeDoc.querySelector('.archiveQuery');if(!el)return;
 el.contentEditable='plaintext-only';el.setAttribute('role','searchbox');el.setAttribute('aria-label','查找版本');el.classList.remove('muted');
 el.textContent=s.query;
 const apply=()=>{
  const query=el.textContent.slice(0,128);
  if(el.textContent!==query)el.textContent=query;
  if(s.query===query)return;
  s.query=query;s.active=-1;paintArchive(s,true)
 };
 el.oninput=e=>{if(!e.isComposing)apply()};
 el.oncompositionend=apply;
 el.onkeydown=e=>{
  if(e.isComposing)return;
  if(e.key==='Escape'&&s.query){e.preventDefault();e.stopPropagation();el.textContent='';apply()}
  if(e.key==='Enter'){e.preventDefault();e.stopPropagation();apply();iframeDoc.querySelector('.versionChoice')?.click()}
 };
 if(s.query||s.active!==0)paintArchive(s,true)
}
function paintArchive(s,reset){
 const d=iframeDoc,tmp=d.createElement('div'),list=d.querySelector('.archiveRows');
 const y=list.scrollTop;tmp.innerHTML=frame.archiveScreen(s.query,s.active);
 for(const part of ['.archiveRows','.releaseCount','.archiveNote']){
  const node=d.querySelector(part),fresh=tmp.querySelector(part);
  if(node&&fresh)node.replaceChildren(...fresh.childNodes)
 }
 const clear=d.querySelector('.cutArchive');clear.classList.toggle('disabled',!s.query);
 clear.tabIndex=s.query?0:-1;
 list.scrollTop=reset?0:y;
 const detail=d.querySelector('.archiveNote');if(detail)detail.scrollTop=0;
 for(const node of demoTargets()){node.tabIndex=0;node.setAttribute('role','button');node.style.cursor='pointer'}
 s.active=Number(list.querySelector('.versionChoice.on,.versionChoice:only-child')?.dataset.release??s.active)
}
function releaseDetail(r){
 const box=E('div','readRelease');
 box.append(E('h3','',r.date+(r.build?' · 构建 '+r.build:'')),E('p','',r.notes||'暂无更新说明'));
 if(r.files.length)box.append(E('h3','','发布文件'));
 for(const file of r.files)box.append(B((file.name||'附件')+' · '+file.size,()=>packageDetail(file,r,true),'wide'));
 bigModal('v'+r.version+' · 归档说明',box)
}
function packageDetail(file,r,back){
 modal('发布文件',E('p','readRelease',file.name+' · '+file.size),E('p','','仅展示归档记录，不下载文件。'),B('返回',()=>back?releaseDetail(r):closeModal()))
}
function infoClick(n){
 const s=archiveSessions.get(current.key);if(!s||!n.closest('.archive63,.info63'))return false;
 const input=iframeDoc.querySelector('.archiveQuery');
 if(n.matches('.updateSwitch')){s.automatic=!s.automatic;n.querySelector('.toggle').classList.toggle('checked',s.automatic)}
 else if(n.matches('.copyBuild')){
  const text='纯粹直播 · Astra 6.3 · 设计预览';
  navigator.clipboard?.writeText(text).then(()=>say('已复制版本信息。')).catch(()=>modal('版本信息',E('p','',text)));
  if(!navigator.clipboard)modal('版本信息',E('p','',text))
 }
 else if(n.matches('.openArchive'))previewTo('route.VersionHistory');
 else if(n.matches('.checkLicenses'))previewTo('ui.system.licenses');
 else if(n.matches('.checkBuild'))previewTo('route.VersionPage');
 else if(n.matches('.openProject'))modal('项目主页',E('p','','github.com/wzgrx/PureLive'),B('返回',closeModal));
 else if(n.matches('.readNotice'))modal('项目声明',E('p','','PureLive 是本地直播客户端，画面来源于相应平台。此处为离线设计预览，素材仅用于布局演示。'),B('返回',closeModal));
 else if(n.matches('.archiveBox'))input.focus();
 else if(n.matches('.cutArchive,.archiveRows .empty .btn')){s.query='';input.textContent='';s.active=0;paintArchive(s,true);input.focus()}
 else if(n.matches('.versionChoice')){
  s.active=Number(n.dataset.release);
  if(!iframeDoc.querySelector('.splitArchive'))releaseDetail(frame.archiveMatches('')[s.active]);
  else{paintArchive(s,false);iframeDoc.querySelector('.versionChoice.on')?.focus({preventScroll:true})}
 }
 else if(n.matches('.packageName')){const r=frame.archiveMatches('')[s.active];packageDetail(r.files[Number(n.dataset.package)],r,false)}
 else if(n.matches('.releaseOrigin'))modal('发布来源',E('p','','Neon 6.0 仓库快照 · assets/releases.json · v'+frame.archiveMatches('')[s.active].version),B('返回',closeModal))
 else if(n.matches('.reloadHistory')){paintArchive(s,false);say('已重新读取离线归档。')}
 else return false;
 return true
}
