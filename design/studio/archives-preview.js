// Use the current board for transient interactions. Use the Studio trail for route changes.
const archiveDemo=new Map();
let pendingArchive=null;
function enterArchive(){
 if(!present||!iframeDoc.querySelector('.arWatch,.arShelf'))return;
 let s=archiveDemo.get(current.key);
 if(s?.player&&pendingArchive!==null)s=null;
 if(!s){s=frame.arData63();archiveDemo.set(current.key,s)}
 if(s.player&&pendingArchive!==null){s.scene=pendingArchive;pendingArchive=null;s.pos=s.scene?0:1112;archiveRefresh(s);return}
 if(s.dirty)archiveRefresh(s);else archiveBind(s)
}
function archiveRefresh(s,focus=''){
 const app=iframeDoc.querySelector('#app'),top=app.querySelector('.arMain,.arEpisodes')?.scrollTop||0;
 s.dirty=true;
 app.innerHTML=s.player?frame.archiveViewer63(s):frame.arShelf63(s);
 archiveBind(s);
 const list=app.querySelector('.arMain,.arEpisodes');if(list&&!s.menu)list.scrollTop=top;
 if(focus)app.querySelector(focus)?.focus({preventScroll:true})
}
function archiveBind(s){
 const d=iframeDoc;
 for(const pic of d.querySelectorAll('#app img[data-media]'))pic.src=images(pic.dataset.media);
 for(const el of demoTargets()){
  el.tabIndex=0;el.setAttribute('role','button');el.style.cursor='pointer';
  if(el.matches('.arSite,.arWatch .opt,.arShelf .opt'))el.setAttribute('aria-pressed',String(el.matches('.on,.pale')));
  if(el.matches('.arTap'))el.setAttribute('aria-label',s.clean?'显示播放控件':'隐藏播放控件')
 }
 const text=(selector,prop,name,submit)=>{
  const el=d.querySelector(selector);if(!el)return;
  el.contentEditable='plaintext-only';el.setAttribute('aria-label',name);el.setAttribute('role','textbox');
  if(s[prop])el.textContent=s[prop];
  const change=()=>{
   const next=[...el.textContent.replace(/\s+/g,' ')].slice(0,120).join('');
   if(next!==el.textContent)el.textContent=next;
   s[prop]=next;s.dirty=true;
   if(prop==='keyword'){
    s.stage='main';d.querySelector('.arResults').innerHTML=frame.arCards63(s);
    for(const img of d.querySelectorAll('.arResults img[data-media]'))img.src=images(img.dataset.media);
    for(const card of d.querySelectorAll('.arCard,.arReset')){card.tabIndex=0;card.setAttribute('role','button');card.style.cursor='pointer'}
   }
  };
  el.oninput=e=>{if(!e.isComposing)change()};el.oncompositionend=change;
  el.onkeydown=e=>{
   if(e.isComposing)return;
   if(e.key==='Enter'){e.stopPropagation();e.preventDefault();change();submit()}
   if(e.key==='Escape'&&el.textContent){e.stopPropagation();e.preventDefault();el.textContent='';change()}
  }
 };
 text('.arKey','keyword','筛选标题',()=>d.querySelector('.arCard,.arReset')?.focus());
 text('.arHostInput','hostInput','房间号或主播主页',()=>d.querySelector('.arLookup')?.click());
 text('.arLocal','draft','本地弹幕',()=>d.querySelector('.arPublish')?.click());
 const progress=d.querySelector('.arTrack');
 if(progress){
  progress.oninput=()=>{
   s.pos=Number(progress.value);s.dirty=true;
   d.querySelector('.arClock').textContent=frame.arClock63(s.pos);
   let float=d.querySelector('.arBubble');
   if(!float){float=d.createElement('span');float.className='arBubble';Object.assign(float.style,{position:'absolute',top:'40%',left:'50%',transform:'translate(-50%,-50%)',pointerEvents:'none'});d.querySelector('.arPlayer').appendChild(float)}
   float.textContent=frame.arClock63(s.pos)+' / 45:00'
  };
  progress.onchange=()=>{s.stage='main';archiveRefresh(s,'.arTrack')}
 }
}
function archiveEsc(){
 const s=archiveDemo.get(current?.key);if(!s)return false;
 if(s.menu)s.menu='';
 else if(s.clean)s.clean=false;
 else if(s.full&&!['land','iosland'].includes(current.profile))s.full=false;
 else if(s.lookup||s.date||s.moreSites)s.lookup=s.date=s.moreSites=false;
 else return false;
 archiveRefresh(s);return true
}
function archiveAction(n){
 if(!n.closest('.arShelf,.arWatch'))return false;
 const s=archiveDemo.get(current.key);if(!s)return false;
 const index=[...n.parentNode.children].indexOf(n);
 let focus='';
 if(n.matches('.arCard')){pendingArchive=Number(n.dataset.arI);previewTo('route.ArchivePlayer');return true}
 if(n.matches('.arMoreSites'))s.moreSites=!s.moreSites;
 else if(n.matches('.arSite')){s.site=Number(n.dataset.source);s.moreSites=s.date=s.lookup=false;s.stage='main';s.range=s.seed=s.batch=0;s.keyword=''}
 else if(n.matches('.arReload,.arReset')){
  if(s.stage==='empty'||n.matches('.arReset')&&s.stage!=='error'){s.range=s.seed=s.batch=0;s.keyword=''}
  s.stage='main';s.lookup=s.date=false
 }else if(n.matches('.arErase')){s.keyword='';s.stage='main';focus='.arKey'}
 else if(n.matches('.arCategories .opt')){s.seed=index;s.stage='main'}
 else if(n.matches('.arRange')){s.date=!s.date;s.lookup=false}
 else if(n.matches('.arPeriods .opt')){s.range=index;s.date=false;s.stage='main'}
 else if(n.matches('.arSort'))s.sort=!s.sort;
 else if(n.matches('.arShuffle')){s.batch++;s.stage='main'}
 else if(n.matches('.arSwitch')){s.lookup=!s.lookup;s.date=false;focus='.arHostInput'}
 else if(n.matches('.arLookup')){s.lookup=false;s.stage='main';s.range=0;s.keyword='';s.batch=0;s.hostInput='';say('展示本地示例，未查询真实房间。')}
 else if(n.matches('.arFollow'))s.follow=!s.follow;
 else if(n.matches('.arPlay')){s.paused=!s.paused;s.stage='main';focus='.arTransport .arPlay'}
 else if(n.matches('.arTap')){if(s.menu)s.menu='';else if(s.stage!=='error'&&s.stage!=='loading')s.clean=!s.clean}
 else if(n.matches('.arExit,.arFull')){
  if(['land','iosland'].includes(current.profile)){backPreview();return true}
  s.full=!s.full
 }else if(n.matches('.arRetry')){s.stage='main';s.paused=false}
 else if(n.matches('.arNext,.arPrev')){s.pos=Math.min(2700,Math.max(0,s.pos+(n.matches('.arPrev')?-10:10)));s.stage='main';focus=n.matches('.arPrev')?'.arPrev':'.arNext'}
 else if(n.matches('.arScenes'))s.menu='scenes';
 else if(n.matches('.arRate'))s.menu='speed';
 else if(n.matches('.arQuality'))s.menu='quality';
 else if(n.matches('.arOptions .opt')){
  if(s.menu==='speed')s.speed=parseFloat(n.textContent);else s.quality=n.textContent;
  s.menu=''
 }else if(n.matches('.arDismiss'))s.menu='';
 else if(n.matches('.arEpisode')){s.scene=Number(n.dataset.arChoice);s.pos=s.scene?0:1112;s.menu='';s.paused=false;s.stage='main';s.lines=[];s.draft=''}
 else if(n.matches('.arSettings')){previewTo('route.DanmakuSettings');return true}
 else if(n.matches('.arMini')){previewTo('detail.floating');return true}
 else if(n.matches('.arSidebar .tab'))s.comments=index===1;
 else if(n.matches('.arPublish')){
  const value=s.draft?.trim();if(value){s.lines.unshift(value);s.draft=''}focus='.arLocal'
 }else return false;
 archiveRefresh(s,focus);
 if(n.matches('.arEpisode'))iframeDoc.querySelector('.arCurrent')?.scrollIntoView({block:'nearest'});
 return true
}
