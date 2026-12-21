// Use the current board for transient interactions. Use the Studio trail for route changes.
const archiveDemo=new Map();
let pendingArchive=null,pendingReplaySite=null;
// The Studio can rebuild a list from local state. Its layer number is
// unstable after filtering, so restore by the same recording and shelf.
function arReturnPoint63(){
 const s=archiveDemo.get(current.key),list=iframeDoc.querySelector('.arMain');
 if(!list||!s||s.player||!pendingArchive)return null;
 return {s,entry:pendingArchive.entry,top:list.scrollTop}
}
function arRestorePoint63(point){
 const s=archiveDemo.get(current.key),list=iframeDoc.querySelector('.arMain');
 if(!list||s!==point.s)return false;
 list.scrollTop=point.top;
 const card=[...list.querySelectorAll('.arCard[data-ar-i]')].find(n=>
  frame.arRecord63(s,Number(n.dataset.arI))===point.entry);
 const target=card||list.querySelector('.arDuViews .on,.arKey,.arReset');
 if(target)demoFocus(target);
 return true
}
function arTvShelf63(parent,index,host){
 arReset63();arStopParts63();
 const s=Object.assign(frame.arData63(),{
  player:false,catalog:false,site:1,stage:'main',header:false,tvShelf:true,tvParent:parent,
  selectedHost:host,duView:3,returnIndex:index,full:false
 });
 archiveDemo.set(current.key,s);archiveRefresh(s,'.arCard')
}
function arTvReturn63(s){
 if(s.tvPlayer&&s.tvShelfState){
  arReset63();arStopParts63();clearTimeout(arTimer63);
  const shelf=s.tvShelfState;
  archiveDemo.set(current.key,shelf);
  archiveRefresh(shelf,'[data-ar-i="'+s.tvCard+'"].arCard');
  return true
 }
 if(!s.tvShelf)return false;
 arReset63();arStopParts63();clearTimeout(arTimer63);
 archiveDemo.delete(current.key);tvDrafts.set(current.key,s.tvParent);
 paintTv63(s.tvParent);return true
}
function arTvWatch63(s,n,entry){
 arReset63();arStopParts63();clearTimeout(arTimer63);
 s.listOffset=iframeDoc.querySelector('.arMain')?.scrollTop||0;
 const player=Object.assign(frame.arData63(),{
  site:1,player:true,tvPlayer:true,full:true,stage:'main',header:false,clean:false,paused:false,
  tvShelfState:s,tvCard:n.dataset.arI,entry,cover:Number(n.dataset.arCover),scene:entry.scene,
  marks:entry.marks,pos:entry.marks[entry.scene]??0
 });
 archiveDemo.set(current.key,player);
 archiveRefresh(player,'.arTap')
}
function previewReplayShelf63(site){
 const target=arReplayTarget63(site);
 if(!getRecord(target)){say('当前示例没有回放列表');return}
 pendingReplaySite=site;
 previewTo(target)
}
function arReplayTarget63(site){return site===2?'route.HuyaArchives':'route.ReplayArchives'}
function enterArchive(){
 arStopParts63();arReset63();
 if(!present||!iframeDoc.querySelector('.arWatch,.arShelf'))return;
 let s=archiveDemo.get(current.key);
 if(s?.player&&pendingArchive!==null)s=null;
 if(!s){s=frame.arData63();archiveDemo.set(current.key,s)}
 if(!s.player&&!s.catalog&&pendingReplaySite!==null){
  const target=pendingReplaySite;pendingReplaySite=null;
  if(target!==s.site){
   s=frame.arData63();s.site=target;s.stage='main';archiveDemo.set(current.key,s)
  }
  archiveRefresh(s,'.arSite.pale');return
 }
 if(s.player&&pendingArchive!==null){
  const {entry,site,cover}=pendingArchive;
  pendingArchive=null;
  delete s.dyWindow;
  s.entry=entry;s.site=site;s.cover=cover;
  if(entry.video){
   s.auto=false;
   if(frame.arVodSite63(site)==='youtube')s.quality='720p'
  }
  if(['huya','jdlive','soop'].includes(frame.arVodSite63(site)))s.quality='原画';
  if(frame.arVodSite63(site)==='chzzk')s.quality='144P';
  s.marks=entry.marks;s.scene=entry.scene;s.pos=entry.marks[s.scene]??0;
  archiveRefresh(s);return
 }
 if(s.dirty)archiveRefresh(s);else archiveBind(s)
}
function archiveRefresh(s,focus=''){
 if(arPartWait63?.s===s)arStopParts63();
 arReset63();
 const app=iframeDoc.querySelector('#app'),top=app.querySelector('.arMain,.arEpisodes')?.scrollTop||0;
 s.dirty=true;
 app.innerHTML=s.player?frame.archiveViewer63(s):frame.arShelf63(s);
 archiveBind(s);
 const list=app.querySelector('.arMain,.arEpisodes');
 if(list&&!s.menu)list.scrollTop=s.tvShelf&&s.listOffset!=null?s.listOffset:top;
 if(s.tvShelf)delete s.listOffset;
 if(s.menu==='scenes'){
  app.querySelector('.arPopup .arCurrent')?.scrollIntoView({block:'nearest'})
 }
 if(focus){
  const picked=app.querySelector(focus);
  picked?.focus({preventScroll:true});
  if(picked?.closest('.arShelf,.arTransport,.arSidebar'))picked.scrollIntoView({block:'nearest'})
 }
}
// Local pages only. Keep the active search input, caret and focus when a
// delayed result arrives, and ignore timers from boards that have been left.
function arPaintEntries63(s,d){
 const el=d.querySelector('.arResults');
 if(!el)return;
 const old=el.contains(d.activeElement)?d.activeElement:null;
 const identity=old?.dataset.arI,footer=old?.matches('.arScan');
 const index=old?[...el.querySelectorAll('.arCard,.arReset,.arScan')].indexOf(old):-1;
 el.innerHTML=frame.arCards63(s);
 for(const img of el.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 const items=[...el.querySelectorAll('.arCard,.arReset,.arScan')];
 for(const card of items){card.tabIndex=0;card.setAttribute('role','button');card.style.cursor='pointer'}
 if(index>=0){
  const keep=identity!=null?items.find(n=>n.dataset.arI===identity):footer?el.querySelector('.arScan'):null;
  (keep||items[Math.min(index,items.length-1)]||d.querySelector('.arKey'))?.focus({preventScroll:true})
 }
 arSyncMode63(s,d);
 arFill63(s,d)
}
function arSyncMode63(s,d){
 const mode=d.querySelector('.arScanMode');
 if(!mode)return;
 const more=d.querySelector('[data-ar-page]');
 mode.hidden=!more;mode.setAttribute('aria-pressed',String(!s.scanOff));
 mode.tabIndex=more?0:-1;mode.setAttribute('role','button')
}
let arTimer63;
function arFill63(s,d){
 clearTimeout(arTimer63);
 const list=d.querySelector('.arMain'),next=d.querySelector('[data-ar-page]');
 const allowed=()=>!document.hidden&&!d.hidden&&!s.scanOff&&!s.duAsk&&!s.lookup&&!s.seriesOpen&&!s.date&&!s.clearAsk;
 if(!list||!next||!allowed()||s.catalog&&!list.querySelector('.arCard'))return;
 const needs=()=>next.dataset.arPage==='scan'||list.scrollHeight-list.scrollTop-list.clientHeight<500;
 if(!needs())return;
 arTimer63=setTimeout(()=>{
  if(!present||iframeDoc!==d||archiveDemo.get(current?.key)!==s||!list.isConnected||
     !next.isConnected||!allowed()||!needs())return;
  s.pageSize+=12;s.dirty=true;arPaintEntries63(s,d)
 },1000)
}
function archiveBind(s){
 const d=iframeDoc;
 arSyncMode63(s,d);
 const field=d.querySelector('.arRateValue');
 if(field){
  const bar=d.querySelector('.arRateBar'),apply=d.querySelector('.arRateApply');
  const update=(draft,typed=false)=>{
   const raw=String(draft).trim(),v=Number(raw.replace(',','.')),steps=Math.round(v*20);
   const ok=/^(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(raw)&&v>=.25&&v<=4&&Math.abs(v*20-steps)<.000001;
   s.rateDraft=ok?steps/20:null;
   field.setAttribute('aria-invalid',String(!ok));apply.setAttribute('aria-disabled',String(!ok));
   if(ok){
    bar.value=String(s.rateDraft);bar.setAttribute('aria-valuetext',s.rateDraft+'×');
    if(!typed)field.value=s.rateDraft.toFixed(2)
   }
   for(const chip of d.querySelectorAll('.arOptions .opt')){
    const on=ok&&parseFloat(chip.textContent)===s.rateDraft;
    chip.classList.toggle('on',on);chip.setAttribute('aria-pressed',String(on))
   }
  };
  bar.oninput=()=>update(bar.value);
  field.oninput=()=>update(field.value,true);
  field.onkeydown=e=>{
   if(!e.isComposing&&['Enter','Select'].includes(e.key)){
    e.preventDefault();e.stopPropagation();if(!e.repeat&&s.rateDraft!=null)apply.click()
   }
  };
  update(s.rateDraft??s.speed)
 }
 for(const pic of d.querySelectorAll('#app img[data-media]'))pic.src=images(pic.dataset.media);
 for(const el of demoTargets()){
  if(el.getAttribute('aria-disabled')==='true'){el.tabIndex=-1;el.style.cursor='default';continue}
  el.tabIndex=0;el.setAttribute('role','button');el.style.cursor='pointer';
  if(el.matches('.arSite,.arWatch .opt,.arShelf .opt'))el.setAttribute('aria-pressed',String(el.matches('.on,.pale')));
  if(el.matches('.arAuto'))el.setAttribute('aria-pressed',String(s.auto));
  if(el.matches('.arBulletKey,.arBulletToggle'))el.setAttribute('aria-pressed',String(s.bullet));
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
    s.stage='main';arPaintEntries63(s,d);
   }
  };
  el.oninput=e=>{if(!e.isComposing)change()};el.oncompositionend=change;
  el.onkeydown=e=>{
   if(e.isComposing)return;
   if(e.key==='Enter'){e.stopPropagation();e.preventDefault();change();submit()}
   if(e.key==='Escape'&&el.textContent){e.stopPropagation();e.preventDefault();el.textContent='';change()}
  }
 };
 text('.arKey','keyword',s.catalog?'筛选标题或作者':'搜索标题或主播，空格分词',()=>(d.querySelector('.arCard')||d.querySelector('.arScan')||d.querySelector('.arReset'))?.focus());
 if(s.duAsk)text('.arDuInput','duDraft','关键词、16 位视频编号或斗鱼视频链接',()=>d.querySelector('.arDuSubmit')?.click());
 else text('.arHostInput','hostInput',arHostHint63(s.site),()=>d.querySelector('.arLookup')?.click());
 const list=d.querySelector('.arMain');
 if(list){
  list.onscroll=()=>arFill63(s,d);
  d.onvisibilitychange=()=>{if(iframeDoc===d&&archiveDemo.get(current?.key)===s)arFill63(s,d)};
  arFill63(s,d)
 }
 text('.arLocal','draft','本地弹幕，仅自己可见',()=>d.querySelector('.arPublish')?.click());
 archiveGesture63(s,d)
}

// Preview on the board only. Moving the cursor never changes a saved episode.
let arScrub63=null;
function arHostHint63(site){
 switch(frame.arVodSite63(site)){
  case 'jdlive':return '京东场次号、直播链接或主播 UID 123';
  case 'soop':return frame.uiText63('主播 ID 或主页链接');
  case 'chzzk':return frame.uiText63('32 位频道 ID 或频道主页');
  default:return site===2?'房间号、主页链接或 UID 123':'房间号或主播主页'
 }
}
function arRecordingUrl63(site,text){
 try{
  const u=new URL(/^https?:\/\//i.test(text)?text:'https://'+text);
  if(u.username||u.password||u.port)return false;
  if(site==='soop')return u.protocol==='https:'&&u.hostname==='vod.sooplive.com'&&
    /^\/(?:player|PLAYER\/STATION)\/[1-9]\d{0,18}\/?$/.test(u.pathname);
  return site==='chzzk'&&u.hostname==='chzzk.naver.com'&&/^\/video\/[1-9]\d{0,18}\/?$/.test(u.pathname)
 }catch{return false}
}
function arChannel63(site,text){
 const soop=site==='soop';
 const valid=id=>soop?/^[a-z0-9_-]{1,64}$/i.test(id)&&!/^(station|vod|live|main)$/i.test(id):/^[0-9a-f]{32}$/i.test(id);
 if(valid(text))return true;
 try{
  const url=new URL(/^https?:\/\//i.test(text)?text:'https://'+text);
  if(url.username||url.password||url.port)return false;
  const p=url.pathname.split('/').filter(Boolean).map(decodeURIComponent);
  if(soop){
   if(!['www.sooplive.com','www.sooplive.co.kr','play.sooplive.com','play.sooplive.co.kr','ch.sooplive.co.kr'].includes(url.hostname))return false;
   return p.length===3&&p[0]==='station'&&p[2]==='vod'?valid(p[1]):
    (p.length===1||p.length===2&&/^[1-9]\d{0,18}$/.test(p[1]))&&valid(p[0])
  }
  if(url.hostname!=='chzzk.naver.com')return false;
  return p.length===2&&p[0]==='live'?valid(p[1]):(p.length===1||p.length===2&&p[1]==='videos')&&valid(p[0])
 }catch{return false}
}
function arOwner63(s){
 return present&&s?.player&&archiveDemo.get(current?.key)===s&&!!iframeDoc.querySelector('.arWatch .arPlayer')
}
function arReset63(){
 clearTimeout(arScrub63?.expire);
 arScrub63=null
}
function arLimit63(s){return s.entry?.seconds??2700}
function arMemo63(s,value){
 delete s.dyWindow;
 s.pos=Math.max(0,Math.min(arLimit63(s),Math.round(value)));
 s.marks[s.scene]=s.pos>=arLimit63(s)-Math.min(8,arLimit63(s)*.1)?0:s.pos;
 s.dirty=true;
 if(s.pos===arLimit63(s)){
  const next=frame.arNextPart63(s.entry,s.scene);
  const canAdvance=!s.paused&&s.auto&&!s.draft&&!s.menu&&!s.readingParts;
  if(canAdvance&&!frame.arSingle63(s.site)&&next!=null){s.scene=next;s.pos=s.marks[s.scene]??0;s.lines=[]}
  else s.paused=true
 }
 if(s.entry)s.entry.scene=s.scene;
 s.stage='main'
}
// Only the active preview owns an unconfirmed target. Repeated jumps use
// this target, while the episode, captions and history retain the last frame.
function arSeekOrigin63(s){
 if(!arOwner63(s))return s.pos;
 const pending=iframeDoc.querySelector('.arPlayer')?.dataset.arTarget;
 return pending==null?s.pos:Number(pending)
}
function arCommit63(s,value,focus){
 const target=Math.max(0,Math.min(arLimit63(s),Math.round(value)));
 if(!s.paused||frame.arVodSite63(s.site)!=='huya'||s.reopened||target===s.pos||target===arLimit63(s)){
  arMemo63(s,target);archiveRefresh(s,focus);return
 }
 const {entry,scene,pos}=s;
 archiveRefresh(s,focus);
 const player=iframeDoc.querySelector('.arPlayer'),hint=iframeDoc.createElement('div');
 player.dataset.arTarget=String(target);
 const track=player.querySelector('.arTrack'),clock=player.querySelector('.arClock');
 if(track){track.value=String(target);track.setAttribute('aria-valuetext',frame.arClock63(target))}
 if(clock)clock.textContent=frame.arClock63(target);
 hint.className='arBubble arSeekPending';hint.setAttribute('role','status');
 hint.textContent='模拟定位到 '+frame.arClock63(target)+' · 保持暂停';
 player.appendChild(hint);
 setTimeout(()=>{
  hint.remove();
  if(!arOwner63(s)||!player.isConnected||player!==iframeDoc.querySelector('.arPlayer')||
     !s.paused||s.entry!==entry||s.scene!==scene||s.pos!==pos||arScrub63?.s===s)return;
  s.reopened=true;arMemo63(s,target);archiveRefresh(s,focus)
 },850)
}
function arSetPreview63(hint,s,seconds,label){
 const file=frame.arSampleSheet63(s,seconds);
 if(hint.dataset.sheet!==file){
  hint.dataset.sheet=file;
  hint.innerHTML=frame.arSeekContents63(s,seconds,label);
  const img=hint.querySelector('.arCell');
  if(img){
   img.onerror=()=>img.closest('.arShot')?.remove();
   const sample=frameBlobs[file]||project.images[file];
   if(sample)img.src=sample;
   else img.closest('.arShot')?.remove()
  }
 }else{
  hint.querySelector('.arSeekLabel').textContent=label;
  hint.querySelector('.arSeekTime').textContent=frame.arClock63(seconds)
 }
}
function arPreview63(s,mode,n,step=0){
 if(!arOwner63(s)||s.menu||['loading','error'].includes(s.stage))return;
 const draft=arScrub63;
 if(draft&&(draft.s!==s||draft.mode!==mode))return;
 const d=iframeDoc,stage=d.querySelector('.arPlayer');
 const origin=draft?.origin??arSeekOrigin63(s);
 const v=(arScrub63??={s,mode,entry:s.entry,scene:s.scene,origin,count:0,sign:0,pos:origin,
  fromTrack:mode==='key'&&d.activeElement?.matches?.('.arTrack')});
 v.pos=Math.max(0,Math.min(arLimit63(s),Math.round(n)));
 stage.querySelector('.arHover')?.remove();
 let hint=stage.querySelector('.arScrub');
 if(!hint){
  hint=d.createElement('output');hint.className='arSeekDisplay arScrub';
  hint.setAttribute('aria-label','回放定位预览');stage.appendChild(hint)
 }
 stage.classList.add('arPreviewing');
 const delta=v.pos-v.origin;
 const label=['定位至 '+frame.arClock63(v.pos)];
 if(delta)label.push((delta>0?'+':'−')+frame.arClock63(Math.abs(delta)));
 if(step)label.push('每次 '+step+' 秒');
 if(mode==='picture')label.push('上滑取消');
 arSetPreview63(hint,s,v.pos,label.join(' · '));
 const track=stage.querySelector('.arTrack');
 if(track){track.value=String(v.pos);track.setAttribute('aria-valuetext',frame.arClock63(v.pos))}
 const clock=stage.querySelector('.arClock');if(clock)clock.textContent=frame.arClock63(v.pos)
}
function arFinish63(commit,focus='.arTap'){
 const draft=arScrub63;if(!draft)return false;
 arReset63();
 const s=draft.s;
 if(!arOwner63(s))return false;
 s.clean=false;
 const restore=draft.fromTrack?'.arTrack':focus;
 if(commit&&draft.entry===s.entry&&draft.scene===s.scene&&draft.pos!==draft.origin)arCommit63(s,draft.pos,restore);
 else if(draft.entry===s.entry&&draft.scene===s.scene&&arSeekOrigin63(s)!==s.pos)
  arCommit63(s,arSeekOrigin63(s),restore);
 else archiveRefresh(s,restore);
 return true
}
function archiveGesture63(s,d){
 const tap=d.querySelector('.arTap'),track=d.querySelector('.arTrack');
 if(!tap||s.menu||['loading','error'].includes(s.stage))return;
 let down=null;
 const player=tap.closest('.arPlayer');
 player.addEventListener('pointerdown',e=>{
  if(e.isPrimary||e.pointerType!=='touch')return;
  down=null;
  if(arScrub63?.s===s&&arScrub63.mode!=='key'){
   e.preventDefault();
   arFinish63(false);
  }
 },true);
 if(track){
  // Hover only changes the hint. Leave the played fraction and the
  // screen-reader value untouched until a real gesture starts.
  let hover=null;
  const leave=()=>{hover?.remove();hover=null};
  track.onpointerleave=track.onpointerdown=track.onblur=leave;
  track.onpointermove=e=>{
   if(e.pointerType!=='mouse'||e.buttons||arScrub63||!arOwner63(s))return;
   const bounds=track.getBoundingClientRect();
   if(bounds.width<=16)return;
   const ratio=Math.min(1,Math.max(0,(e.clientX-bounds.left-8)/(bounds.width-16)));
   const at=Math.round((frame.getComputedStyle(track).direction==='rtl'?1-ratio:ratio)*Number(track.max));
   if(!hover?.isConnected){
    hover=d.createElement('output');hover.className='arSeekDisplay arScrub arHover';
    hover.setAttribute('aria-hidden','true');player.appendChild(hover)
   }
   arSetPreview63(hover,s,at,'定位至 '+frame.arClock63(at))
  };
  track.setAttribute('aria-valuetext',frame.arClock63(s.pos));
  track.oninput=()=>{if(track.isConnected)arPreview63(s,'slider',Number(track.value))};
  track.onchange=()=>{if(arScrub63?.mode==='slider')arFinish63(true,'.arTrack')};
  track.onpointercancel=()=>{if(arScrub63?.mode==='slider')arFinish63(false,'.arTrack')};
  track.onpointerup=()=>queueMicrotask(()=>{
   if(track.isConnected&&arScrub63?.mode==='slider')arFinish63(true,'.arTrack')
  })
 }
 tap.onpointerdown=e=>{
  if(e.button!==0||!e.isPrimary||arScrub63)return;
  const rect=tap.getBoundingClientRect();
  if(e.pointerType==='touch'&&(e.clientX<24||e.clientX>d.documentElement.clientWidth-24))return;
  down={id:e.pointerId,x:e.clientX,y:e.clientY,width:Math.max(1,rect.width),
   cancel:Math.max(36,Math.min(76,rect.height*.16))};
  tap.setPointerCapture(e.pointerId)
 };
 tap.onpointermove=e=>{
  if(!down||down.id!==e.pointerId)return;
  const dx=e.clientX-down.x,dy=e.clientY-down.y;
  if(!arScrub63){
   if(Math.abs(dy)>Math.abs(dx)&&Math.abs(dy)>8){down=null;return}
   if(Math.abs(dx)<8)return
  }
  if(!tap.isConnected)return;
  if(dy<=-down.cancel){
   down=null;
   if(arScrub63?.mode==='picture'&&arFinish63(false))say('已取消定位');
   return
  }
  arPreview63(s,'picture',(arScrub63?.origin??arSeekOrigin63(s))+Math.min(1,Math.max(-1,dx/down.width))*120)
 };
 const end=(e,commit)=>{
  if(!down||down.id!==e.pointerId)return;
  down=null;
  if(arScrub63?.mode==='picture')arFinish63(commit)
 };
 tap.onpointerup=e=>end(e,true);
 tap.onlostpointercapture=tap.onpointercancel=e=>end(e,false)
}
let arPartWait63=null;
function arStopParts63(){
 const wait=arPartWait63;if(!wait)return;
 clearTimeout(wait.timer);wait.s.readingParts=false;arPartWait63=null
}
function arOpenParts63(s,origin){
 if(s.entry?.video){
  s.clean=false;archiveRefresh(s,origin==='.arTap'?'.arTrack':'.arTransport .arPlay');return true
 }
 if(s.tvPlayer&&!s.full){
  const active=iframeDoc.querySelector('.arRoom .arSidebar .arCurrent,.arRoom .arSidebar .arCreatorShelf');
  if(active){active.focus();active.scrollIntoView({block:'nearest'});return true}
 }
 if(s.readingParts){arStopParts63();archiveRefresh(s,origin);return true}
 arReset63();s.clean=false;s.menuSource=origin;
 if(frame.arSingle63(s.site)||s.entry?.multi===false){
  if(s.tvPlayer&&s.tvShelfState)return arTvReturn63(s);
  s.dirty=true;previewReplayShelf63(s.site);return true
 }
 const open=()=>{s.partsReady=true;s.menu='scenes';archiveRefresh(s,'.arPopup .arCurrent')};
 if(s.site!==1||s.partsReady){open();return true}
 arStopParts63();s.readingParts=true;archiveRefresh(s,origin);
 const wait={s,view:iframeDoc.querySelector('.arPlayer'),timer:0};
 arPartWait63=wait;
 wait.timer=setTimeout(()=>{
  if(arPartWait63!==wait)return;
  arStopParts63();
  if(arOwner63(s)&&!s.menu&&wait.view===iframeDoc.querySelector('.arPlayer'))open()
 },900);
 return true
}
function arTvStep63(s,e,active){
 const k=e.key,back=['Escape','BrowserBack','GoBack'].includes(k);
 const pick=iframeDoc.activeElement;
 if(!s?.tvPlayer&&!s?.tvShelf)return false;
 if(!iframeDoc.querySelector('.arWatch,.arShelf')||!present||e.isComposing||e.altKey||e.ctrlKey||e.metaKey)return false;
 if(back){
  if(e.repeat)return true;
  if(active?.s===s)return arFinish63(false);
  if(s.readingParts||s.menu||s.date||s.lookup||s.ordering||s.seriesOpen||s.clearAsk||s.duAsk){
   if(s.ordering){s.ordering=false;archiveRefresh(s,'.arSort');return true}
   return archiveEsc()
  }
  if(s.tvPlayer&&pick?.closest?.('.arSidebar')){
   iframeDoc.querySelector('.arTap')?.focus();return true
  }
  if(s.tvPlayer&&pick?.closest?.('.arBottom')){
   s.clean=true;archiveRefresh(s,'.arTap');return true
  }
  return arTvReturn63(s)
 }
 if(pick?.isContentEditable||active)return false;
 if(k==='Select'&&pick?.matches?.('.arCard,.arEpisode,.arPopup .opt,.arRateButtons .btn,.arTransport .act,.arTransport .btn,.arAuto,.arCreatorShelf,.arSidebar .arFull')){
  if(!e.repeat)pick.click();return true
 }
 if(!s.tvPlayer)return false;
 if(!s.menu&&pick?.closest?.('.arRoom .arSidebar')){
  const panel=pick.closest('.arSidebar');
  if(k==='ArrowLeft'){iframeDoc.querySelector('.arTap')?.focus();return true}
  if(k==='ArrowUp'&&pick.matches('.arEpisode:first-child')){panel.querySelector('.arAuto')?.focus();return true}
  if(pick.matches('.arCreatorShelf')&&k.startsWith('Arrow')){
   if(k==='ArrowUp')panel.querySelector('.arFull')?.focus();
   return true
  }
  if(pick.matches('.arFull,.arAuto')&&k.startsWith('Arrow')){
   if(k==='ArrowUp')panel.querySelector('.arFull')?.focus();
   if(k==='ArrowDown'){
    const next=panel.querySelector(pick.matches('.arFull')?'.arAuto,.arCreatorShelf':'.arCurrent');
    next?.focus();next?.scrollIntoView({block:'nearest'})
   }
   return true
  }
 }
 if(pick?.matches?.('.arEpisode')&&['ArrowDown','ArrowUp','ArrowRight','ArrowLeft','PageUp','PageDown'].includes(k)){
  if(!s.menu&&k==='ArrowLeft'){iframeDoc.querySelector('.arTap')?.focus();return true}
  const list=[...pick.closest('.arEpisodes').querySelectorAll('.arEpisode')];
  const delta=k==='ArrowDown'?1:k==='ArrowUp'?-1:k==='PageDown'||k==='ArrowRight'?5:-5;
  const next=list[Math.max(0,Math.min(list.length-1,list.indexOf(pick)+delta))];
  if(next){next.focus();next.scrollIntoView({block:'nearest'})}
  return true
 }
 if(s.menu)return false;
 if(pick?.closest?.('.arTransport')){
  const buttons=[...iframeDoc.querySelectorAll('.arTransport .act,.arTransport .btn')].filter(n=>n.getClientRects().length&&n.offsetWidth);
  const index=buttons.indexOf(pick);
  if(k==='ArrowUp'){
   if(!e.repeat){s.trackReturn=index;iframeDoc.querySelector('.arTrack')?.focus()}
   return true
  }
  if(k==='ArrowLeft'||k==='ArrowRight'){
   const target=buttons[index+(k==='ArrowLeft'?-1:1)];
   if(target){target.focus();target.scrollIntoView({block:'nearest',inline:'nearest'})}
   return true
  }
  if(k==='ArrowDown')return true
 }
 if(pick?.matches?.('.arTrack')&&['ArrowDown','Enter','Select',' '].includes(k)){
  const actions=[...iframeDoc.querySelectorAll('.arTransport .act,.arTransport .btn')].filter(n=>n.getClientRects().length&&n.offsetWidth);
  if(!e.repeat)(actions[s.trackReturn]||iframeDoc.querySelector('.arTransport .arPlay'))?.focus();
  s.trackReturn=null;return true
 }
 if(['MediaPlayPause','MediaPlay','MediaPause'].includes(k)){
  if(!e.repeat){
   s.paused=k==='MediaPause'||k==='MediaPlayPause'&&!s.paused;
   s.clean=false;archiveRefresh(s,'.arTap')
  }
  return true
 }
 return false
}
function archiveKey63(e){
 const s=archiveDemo.get(current?.key);
 if(arTvStep63(s,e,arScrub63))return true;
 if(s&&!s.player&&s.date&&['BrowserBack','GoBack','Escape'].includes(e.key)){
  if(e.repeat)return true;
  return archiveEsc()
 }
 if(!arOwner63(s)||e.target?.isContentEditable||e.isComposing||e.ctrlKey||e.metaKey||e.altKey||e.shiftKey)return false;
 const k=e.key,a=iframeDoc.activeElement,active=arScrub63;
 if(['loading','error'].includes(s.stage))return false;
 if(active&&active.s!==s){arReset63();return false}
 if(['Escape','BrowserBack','GoBack'].includes(k)&&active)return arFinish63(false);
 if(s.menu)return false;
 if(active&&['Enter','Select',' '].includes(k))return e.repeat||arFinish63(true);
 if(!active&&a?.matches?.('.arTrack')&&['ArrowUp','ArrowDown','Select','Enter',' '].includes(k)){
  if(!e.repeat)iframeDoc.querySelector(k==='ArrowUp'?'.arTap':'.arTransport .arPlay')?.focus({preventScroll:true});
  return true
 }
 if(k==='ArrowUp'&&a?.closest?.('.arTransport')&&!active){
  if(!e.repeat)iframeDoc.querySelector('.arTap')?.focus({preventScroll:true});
  return true
 }
 if((k==='Enter'||k==='Select')&&!active&&(a===iframeDoc.body||a?.matches?.('.arTap,.arPlayer'))){
  if(!e.repeat){s.clean=false;archiveRefresh(s,'.arTransport .arPlay')}
  return true
 }
 if(k==='ContextMenu'||k==='m'||k==='M'){
  if(e.repeat)return true;
  return arOpenParts63(s,'.arTap')
 }
 if(a!==iframeDoc.body&&!a?.matches?.('.arTap,.arTrack,.arPlayer')&&!active&&!['MediaRewind','MediaFastForward'].includes(k))return false;
 if(k==='ArrowUp'||k==='ArrowDown'){
  arReset63();s.clean=false;
  if(e.repeat)return true;
  if(k==='ArrowUp')return arOpenParts63(s,'.arTap');
  archiveRefresh(s,'.arTransport .arPlay');return true
 }
 if(!['ArrowLeft','ArrowRight','MediaRewind','MediaFastForward'].includes(k))return false;
 if(active&&active.mode!=='key'||e.repeat&&(!active||active.code!==e.code||active.button!==k))return true;
 if(s.clean){s.clean=false;archiveRefresh(s,'.arTap')}
 const sign=k==='ArrowLeft'||k==='MediaRewind'?-1:1;
 const count=active?.sign===sign?active.count+1:1;
 const step=[10,20,30,60][Math.min(3,Math.floor((count-1)/4))];
 arPreview63(s,'key',(active?.pos??arSeekOrigin63(s))+sign*step,step);
 const draft=arScrub63;if(!draft)return true;
 draft.sign=sign;draft.code=e.code;draft.button=k;draft.count=count;clearTimeout(draft.expire);
 draft.expire=setTimeout(()=>{if(arScrub63===draft)arFinish63(document.hasFocus())},1000);
 return true
}
function arRelease63(e){
 const v=arScrub63;
 if(v?.mode==='key'&&(!v.code||e.code===v.code)&&e.key===v.button)arFinish63(true)
}
function archiveEsc(){
 const s=archiveDemo.get(current?.key);if(!s)return false;
 if(arScrub63?.s===s)return arFinish63(false);
 if(s.custom&&s.date){
  s.custom=false;archiveRefresh(s,'.arSubmenu .arPeriods .on');return true
 }
 if(s.readingParts){arStopParts63();archiveRefresh(s,s.menuSource||'.arTap');return true}
 if(s.menu){delete s.rateDraft;s.menu='';archiveRefresh(s,s.menuSource||'.arTap');return true}
 else if(s.clean)s.clean=false;
 else if(s.full&&!['land','iosland'].includes(current.profile))s.full=false;
 else if(s.clearAsk||s.seriesOpen||s.duAsk)s.clearAsk=s.seriesOpen=s.duAsk=false;
 else if(s.lookup||s.date||s.moreSites)s.lookup=s.date=s.moreSites=false;
 else return false;
 archiveRefresh(s);return true
}
function arChangeDay63(s,n){
 const {side,field,min,max,parts}=frame.arCalendarBounds63(s);
 const value=Number(n.dataset.arValue);
 if(!Number.isInteger(value)||value<min||value>max)return true;
 parts[field]=value;
 parts[2]=Math.min(parts[2],new Date(parts[0],parts[1],0).getDate());
 const iso=parts.map(v=>String(v).padStart(2,'0')).join('-');
 const last=frame.arIso63(0);
 s.dateDraft[side]=iso>last?last:iso;
 if(s.dateDraft[1]<s.dateDraft[0])s.dateDraft[1]=s.dateDraft[0];
 if(++s.calendarStep<6){
  archiveRefresh(s,'.arCalChoice.pale')
 }else{
  [s.from,s.to]=s.dateDraft;s.range=10;s.date=s.custom=false;s.stage='main';
  archiveRefresh(s,'.arRange')
 }
 return true
}
function archiveAction(n){
 if(!n.closest('.arShelf,.arWatch'))return false;
 const s=archiveDemo.get(current.key);if(!s)return false;
 if(n.closest('[aria-disabled="true"]'))return true;
 if(n.matches('.arVideoBack')){backPreview();return true}
 if(s.tvShelf&&n.matches('.back'))return arTvReturn63(s);
 if(s.tvPlayer&&n.matches('.arExit,.arCreatorShelf'))return arTvReturn63(s);
 if(s.readingParts&&!n.matches('.arScenes'))arStopParts63();
 const index=[...n.parentNode.children].indexOf(n);
 let focus='';
 if(n.matches('.arCard')){
  const entry=frame.arRecord63(s,Number(n.dataset.arI));
  if(entry.multi&&frame.arVodSite63(s.site)==='bilibili'&&Number(n.dataset.arI)===0){
   if(entry.visited)entry.reordered=true;
   entry.visited=true
  }
  if(s.tvShelf){arTvWatch63(s,n,entry);return true}
  pendingArchive={entry,site:s.site,cover:Number(n.dataset.arCover)};
  s.dirty=true;
  previewTo('route.ArchivePlayer');return true
 }
 const restart=()=>{s.pageSize=12;s.clearAsk=s.seriesOpen=s.duAsk=s.lookup=s.date=s.custom=false;s.stage='main'};
 // Switching a remote list clears local filters just like _openView.
 // Repeating the same search refreshes in place.
 const openDouyu=(view,uploads=false,term='')=>{
  restart();
  if(view!==s.duView||uploads!==s.duUploads||s.remoteTerm!==term){
   s.keyword=s.from=s.to='';s.range=0;s.sort=false
  }
  s.duView=view;s.duUploads=uploads;s.remoteTerm=term
 };
 if(n.matches('.arScanMode')){
  s.scanOff=!s.scanOff;focus='.arScanMode'
 }
 else if(n.matches('.arScan')){
  if(!iframeDoc.querySelector('[data-ar-page]'))return true;
  const oldSize=s.pageSize;
  s.pageSize+=12;s.dirty=true;
  archiveRefresh(s);
  const buttons=[...iframeDoc.querySelectorAll('.arCard')];
  const next=buttons.find(item=>Number(item.dataset.arI)>=oldSize)||iframeDoc.querySelector('.arScan')||
    buttons.at(-1)||iframeDoc.querySelector('.arReset')||iframeDoc.querySelector('.arKey');
  if(next){next.focus({preventScroll:true});next.scrollIntoView({block:'nearest'})}
  return true
 }
 else if(n.matches('.arSeries')){s.seriesOpen=!s.seriesOpen;s.date=s.lookup=false;focus=s.seriesOpen?'.arGroupOptions .on':'.arSeries'}
 else if(n.matches('.arGroupOptions .opt')){
  if(s.series!==index){restart();s.series=index;s.keyword='';s.range=0}
  s.seriesOpen=false;focus='.arSeries'
 }
 else if(n.matches('.arAuthor')){
  const uploads=s.duView===2&&s.duUploads;
  s.selectedHost=n.dataset.author;s.creatorKey='sample:'+s.selectedHost;
  openDouyu(uploads?4:3,uploads);focus='.arDuViews .on'
 }
 else if(n.matches('.arDuViews .opt')){
  if(index===2){s.duAsk=!s.duAsk;s.lookup=s.date=s.clearAsk=false;s.duDraft=s.remoteTerm||s.lastDuTerm||'';focus='.arDuInput'}
  else if(index!==s.duView){openDouyu(index,index===4);focus='.arDuViews .on'}else return true
 }
 else if(n.matches('.arDuTypes .opt')){if(s.duUploads===(index===1))return true;openDouyu(2,index===1,s.remoteTerm);focus='.arDuTypes .on'}
 else if(n.matches('.arDuSubmit')){
  const term=(s.duDraft||'').trim();if(!term){say('请输入关键词');return true}
  s.lastDuTerm=term;
  const hash=/^[A-Za-z0-9]{16}$/.test(term)?term:
    /^(?:https?:\/\/)?v\.douyu\.com\/show\/([A-Za-z0-9]{8,64})\/?(?:[?#].*)?$/i.exec(term)?.[1];
  if(hash){
   restart();s.remoteTerm=hash;s.duView=2;s.duUploads=false;s.dirty=true;
   pendingArchive={entry:frame.arRecord63(s,0),site:1,cover:0};
   previewTo('route.ArchivePlayer');return true
  }
  if(term.length>120||term.includes('://')||/^(?:\/\/|(?:[\w-]+\.)+[a-z]{2,}(?:[\/?#:]|$)|purelive:)/i.test(term)){
   say('请输入关键词或斗鱼视频链接');return true
  }
  openDouyu(2,s.duUploads,term);focus='.arDuViews .on'
 }
 else if(n.matches('.arClearHistory')){s.clearAsk=!s.clearAsk;s.lookup=s.duAsk=s.date=false;focus='.arKeepVisits'}
 else if(n.matches('.arKeepVisits,.arDropVisits')){
  if(n.matches('.arDropVisits')){
   s.cleared=true;
   for(const k of Object.keys(s.journal||{}))if(JSON.parse(k)[0]===1)delete s.journal[k]
  }
  s.clearAsk=false;focus='.arClearHistory'
 }
 else if(n.matches('.arMoreSites'))s.moreSites=!s.moreSites;
 else if(n.matches('.arSite')){if(s.site===Number(n.dataset.source))return true;restart();s.sort=false;s.series=1;s.duView=0;s.remoteTerm='';s.duUploads=false;s.selectedHost=s.creatorKey='';s.site=Number(n.dataset.source);s.hostInput='';s.ordering=s.custom=s.moreSites=s.date=s.lookup=false;s.stage='main';s.range=s.seed=s.batch=0;s.keyword=''}
 else if(n.matches('.arReload,.arReset')){
  const failed=s.stage==='error';
  if(s.catalog&&n.matches('.arReset')&&!failed&&s.keyword){
   s.keyword='';s.stage='main';archiveRefresh(s,'.arKey');return true
  }
  if(s.catalog)s.batch=0;
  if(n.matches('.arReset')&&!failed&&!s.catalog&&!(s.site===1&&s.duView===1&&s.cleared)){
   s.range=0;s.keyword='';s.stage='main';
   archiveRefresh(s,'.arKey');return true
  }
  restart();
  if(n.matches('.arReset')&&!failed){
   if(!s.catalog)s.range=0;
   if(s.site===1&&s.duView===1&&s.cleared)s.duView=0;
   if(s.site===1&&s.duView===2)s.remoteTerm='';
   s.keyword=''
  }
  s.stage='main';s.ordering=s.custom=s.lookup=s.date=false
 }else if(n.matches('.arErase')){s.keyword='';s.stage='main';focus='.arKey'}
 else if(n.matches('.arCategories .opt')){
  if(s.seed!==index){s.seed=index;s.keyword='';s.batch=0;s.pageSize=12;s.stage='main'}
  focus='.arCategories .on'
 }
 else if(n.matches('.arRange')){s.date=!s.date;s.lookup=s.custom=s.duAsk=s.seriesOpen=s.clearAsk=false;focus=s.date?'.arSubmenu .arPeriods .on':'.arRange'}
 else if(n.matches('.arOrders .opt')){s.order=index;s.ordering=false}
 else if(n.matches('.arPeriods .opt')){
  if(index===10){
   s.custom=true;s.calendarStep=0;s.dateDraft=[s.from||frame.arIso63(0),s.to||frame.arIso63(0)];
   focus='.arCalChoice.pale,.arCalendar input'
  }
  else{s.range=index;s.date=s.custom=false;s.stage='main';focus='.arRange'}
 }
 else if(n.matches('.arDateClose')){s.custom=false;focus='.arSubmenu .arPeriods .on'}
 else if(n.matches('.arCalChoice')){return arChangeDay63(s,n)}
 else if(n.matches('.arDateApply')){
  const [a,b]=iframeDoc.querySelectorAll('.arCalendar input');
  if(!a.value||!b.value||!a.validity.valid||!b.validity.valid||a.value>b.value){say('请选择有效的起止日期，结束日期应在开始日期之后或同一天。');return true}
  s.from=a.value;s.to=b.value;s.range=10;s.date=s.custom=false;s.stage='main';focus='.arRange'
 }
 else if(n.matches('.arSort')){if(s.catalog)s.ordering=!s.ordering;else s.sort=!s.sort;focus='.arSort'}
 else if(n.matches('.arShuffle')){
  if(frame.arVodSite63(s.site)==='youtube'&&s.seed===2||!s.batch&&s.pageSize>=36)say('没有更多视频，已保留当前列表');
  else {s.batch=(s.batch+Math.ceil(s.pageSize/12))%3;s.pageSize=12}
  s.stage='main';focus='.arShuffle'
 }
 else if(n.matches('.arSwitch')){s.lookup=!s.lookup;s.date=s.duAsk=s.seriesOpen=s.clearAsk=false;focus='.arHostInput'}
 else if(n.matches('.arLookup')){
  const input=(s.hostInput||'').trim();
  const platform=frame.arVodSite63(s.site);
  if(platform==='soop'||platform==='chzzk'){
   if(arRecordingUrl63(platform,input)){
    // Only a local demonstration, with no storage of the submitted URL.
    pendingArchive={entry:{scene:0,multi:platform==='soop',marks:{}},site:s.site,cover:0};
    s.lookup=false;s.hostInput='';s.dirty=true;previewTo('route.ArchivePlayer');return true
   }
   if(!arChannel63(platform,input)){say(arHostHint63(s.site));return true}
  }
  const jd=platform==='jdlive',supportsUid=s.site===2||jd;
  const uid=supportsUid&&/^uid(?:\s+|\s*[:：=]\s*)[1-9][0-9]{0,18}$/i.test(input);
  if(supportsUid&&/^uid[\s:：=]/i.test(input)&&!uid){say('请输入有效的主播 UID，例如 UID 123');return true}
  if(jd&&!uid&&!/^[1-9]\d{4,17}$/.test(input)&&!/^https?:\/\/lives\.jd\.com\/?#\/?[1-9]\d{4,17}(?:\/(?:live|notice|closed|replay))?(?:\?.*)?$/i.test(input)){
   say('请输入京东场次号、直播链接或主播 UID 123');return true
  }
  const changed=s.creatorKey&&s.creatorKey!==input;
  restart();
  if(s.site===1){
   s.duView=s.duUploads||s.duView===4?4:3;
   s.duUploads=s.duView===4;s.remoteTerm=''
  }
  if(changed){s.range=0;s.keyword=''}
  s.selectedHost='';s.creatorKey=input;s.lookup=false;s.stage='main';s.batch=0;s.hostInput='';
  say(uid?'按主播 UID 展示本地示例。':s.site===2&&/^[0-9]+$/.test(input)?
    '按房间号展示本地示例，实际使用时会先核对主播。':'展示本地示例，未查询真实房间。')
 }
 else if(n.matches('.arFollow'))s.follow=!s.follow;
 else if(n.matches('.arPlay')){if(s.pos>=arLimit63(s))arMemo63(s,0);s.paused=!s.paused;s.stage='main';focus='.arTransport .arPlay'}
 else if(n.matches('.arTap')){if(s.menu)s.menu='';else if(s.stage!=='error'&&s.stage!=='loading')s.clean=!s.clean}
 else if(n.matches('.arExit,.arFull')){
  if(['land','iosland'].includes(current.profile)){backPreview();return true}
  s.full=!s.full;if(s.tvPlayer){s.clean=false;focus='.arTransport .arFull'}
 }else if(n.matches('.arRetry')){s.stage='main';s.paused=false}
 else if(n.matches('.arNext,.arPrev')){
  const prev=n.matches('.arPrev');arCommit63(s,arSeekOrigin63(s)+(prev?-10:10),prev?'.arPrev':'.arNext');return true
 }
 else if(n.matches('.arCreatorShelf,.arScenes'))return arOpenParts63(s,'.arScenes');
 else if(n.matches('.arAuto')){s.auto=!s.auto;focus=s.menu?'.arPopup .arAuto':'.arRoom .arAuto'}
 else if(n.matches('.arCaptionKey')){s.menuSource='.arCaptionKey';s.menu='annotation';focus=s.site===0?'.arLang':'.arBulletToggle'}
 else if(n.matches('.arOverlap')&&s.site===1){
  const sample=s.dyWindow;
  if(!sample){
   if(arLimit63(s)<=54){say('请打开超过 54 秒的回放');return true}
   s.dyWindow={origin:34,prior:{pos:s.pos,paused:s.paused,comments:s.comments,bullet:s.bullet}};
   s.pos=54;s.bullet=true;s.comments=true;s.paused=true;
   say('从 00:34 播放到 00:54，保留下一页 53.980 秒的留言')
  }else if(sample.origin===34){
   sample.origin=54;s.pos=54;
   say('直接定位到 00:54，定位前的留言不再出现')
  }else{
   Object.assign(s,sample.prior);delete s.dyWindow
  }
  s.menu='';focus='.arCaptionKey'
 }
 else if(n.matches('.arLang')){s.cue=index;s.menu='';focus='.arCaptionKey'}
 else if(n.matches('.arBulletKey,.arBulletToggle')){s.bullet=!s.bullet;focus=s.menu?'.arBulletToggle':'.arBulletKey'}
 else if(n.matches('.arRate,.arQuality')){
  const rate=n.matches('.arRate');
  s.menuSource=rate?'.arRate':'.arQuality';
  if(rate)s.rateDraft=s.speed;
  s.menu=rate?'speed':'quality';focus=rate?'.arOptions .on,.arRateValue':'.arOptions .on'
 }
 else if(s.menu==='speed'&&n.matches('.arOptions .opt,.arRateLess,.arRateMore,.arRateDefault')){
  const bar=iframeDoc.querySelector('.arRateBar');
  const step=Math.round((s.rateDraft??s.speed)*20)+(n.matches('.arRateMore')?1:-1);
  bar.value=String(n.matches('.opt')?parseFloat(n.textContent):n.matches('.arRateDefault')?1:Math.max(5,Math.min(80,step))/20);
  bar.oninput();return true
 }
 else if(s.menu==='speed'&&n.matches('.arRateApply')){
  if(s.rateDraft==null)return true;
  s.speed=s.rateDraft;delete s.rateDraft;focus='.arRate';s.menu=''
 }
 else if(n.matches('.arOptions .opt')){
  s.quality=n.dataset.quality||n.textContent;
  focus=s.menuSource||'.arTap';s.menu=''
 }else if(n.matches('.arDismiss')){delete s.rateDraft;s.menu='';focus=s.menuSource||'.arTap'}
 else if(n.matches('.arEpisode')){
  const scene=Number(n.dataset.arChoice);
  if(!frame.arPartOrder63(s.entry).includes(scene)){say('请重新选择分集');return true}
  arReset63();
  if(s.tvPlayer&&!s.menu&&scene===s.scene)s.full=true;
  focus=scene===s.scene&&s.menu?(s.menuSource||'.arTap'):'.arTap';
  if(scene!==s.scene){
   if(s.dyWindow){Object.assign(s,s.dyWindow.prior);delete s.dyWindow}
   s.marks[s.scene]=s.pos>=arLimit63(s)-Math.min(8,arLimit63(s)*.1)?0:s.pos;
   s.scene=scene;if(s.entry)s.entry.scene=scene;s.pos=s.marks[scene]??0;s.stage='main';s.lines=[];s.draft=''
  }
  s.menu=''
 }
 else if(n.matches('.arSettings')){previewTo('route.DanmakuSettings');return true}
 else if(n.matches('.arMini')){previewTo('detail.floating');return true}
 else if(n.matches('.arSidebar .tab'))s.comments=index===1;
 else if(n.matches('.arQuick')){
  const scene=s.scene;
  quickMessage63(s,value=>{
   if(!arOwner63(s)||s.scene!==scene)return false;
   s.lines.unshift(value);s.dirty=true;
   say('本地弹幕 · '+value)
  });
  return true
 }
 else if(n.matches('.arPublish')){
  const value=localText63(s.draft||'');if(value){s.lines.unshift(value);s.draft=''}focus='.arLocal'
 }else return false;
 archiveRefresh(s,focus);
 if(n.matches('.arEpisode'))iframeDoc.querySelector('.arCurrent')?.scrollIntoView({block:'nearest'});
 return true
}
