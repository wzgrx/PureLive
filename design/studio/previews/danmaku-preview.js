// Provide read-only lookups to Studio without copying the renderer defaults.
const dmPreviewBridge=';window.dmSpec63=k=>dmRanges63[k];window.siteCount63=()=>data.platforms.length;window.dmPick63=i=>{const [,area,opacity,speed,size,border]=dmPresets63[i];return {area,opacity,speed,size,border,stroke:true}};window.dmPresetIndex63=m=>dmPresets63.findIndex((_,i)=>Object.entries(window.dmPick63(i)).every(([k,v])=>m[k]===v));';
// Shared local state for the three settings pages. No changes to the user profile.
const dmSessions=new Map();
function beginDm(){
 if(!present||!iframeDoc.querySelector('.dm63'))return;
 let s=dmSessions.get(current.key);
 if(s){refreshDm(s);return}
 s=frame.dmState63();dmSessions.set(current.key,s);bindDm(s)
}
function refreshDm(s,focus='',reset=false){
 const root=iframeDoc.querySelector('#app'),top=root.querySelector('.pageInner')?.scrollTop||0;
 const html=current.id==='route.SettingsHotAreas'?frame.platformOrder63(s):current.id==='route.DanmakuSettings'?frame.danmuView63(s):frame.shieldView63(s);
 root.innerHTML=html;bindDm(s);root.querySelector('.pageInner').scrollTop=reset?0:top;
 if(focus)root.querySelector(focus)?.focus({preventScroll:!reset})
}
function dmOrderChange(s,source,index){
 const old=s.ordered.indexOf(source);
 if(old<0||index<0||index>=s.ordered.length||s.query)return;
 s.ordered.splice(index,0,s.ordered.splice(old,1)[0]);refreshDm(s,'[data-dm-site="'+source+'"] .dmHandle');
 iframeDoc.activeElement?.scrollIntoView({block:'nearest'})
}
function bindDm(s){
 const d=iframeDoc,q=sel=>d.querySelector(sel);
 // Live mode only. Offline boards remain still and readable when exported.
 const animateSample=()=>{
  const el=q('.dmMoving'),stack=q('.dmStack63');
  if(el||stack){
   // Interactive Studio only. The source rows, clock and prior backlog
   // are simulated locally and never enter a real room or transcript.
   const button=d.createElement('button');
   button.type='button';button.className='dmRecovery63';
   button.textContent=s.expiredBurst?'恢复普通示例':s.splitDelay?'模拟等待 7 秒':s.burst?'模拟分段等待':'模拟卡顿 4 秒';
   button.setAttribute('aria-pressed',String(!!s.burst));
   button.onkeydown=e=>{if([' ','Enter'].includes(e.key))e.stopPropagation()};
   button.onclick=e=>{
    e.stopPropagation();
    if(s.expiredBurst){s.burst=false;s.splitDelay=false;s.expiredBurst=false}
    else if(s.splitDelay)s.expiredBurst=true;
    else if(s.burst)s.splitDelay=true;
    else s.burst=true;
    q('.dmPreview').outerHTML=frame.dmSample63(s);
    animateSample();q('.dmRecovery63')?.focus({preventScroll:true})
   };
   const sample=q('.dmPreview');
   sample.append(button);
   if(s.burst){
    const info=d.createElement('div');
    info.className='dmBurstInfo63';info.setAttribute('role','status');
    const listWait=s.splitDelay?2500:4000;
    const frameWait=s.expiredBurst?4500:s.splitDelay?1500:0;
    const age=listWait+frameWait;
    info.textContent=(frameWait?'列表等待 2.5 秒，'+(stack?'下一帧':'排轨')+'又等了 '+frameWait/1000+' 秒。':'列表等待 4 秒。')+
      (age>6000?'普通和醒目留言均已超时，只在列表保留。':'普通留言超过 3 秒只留在列表，醒目留言最多等待 6 秒。');
    sample.append(info);
    const recent=sample.querySelector('.dmRecent span');
    if(recent)recent.textContent='较早的留言 · 仍在列表中';
    const visible=age<=3000?'较早的留言':age<=6000?'醒目留言':'画面恢复了';
    if(el)el.textContent=visible;
    if(stack)stack.querySelector('.dmStackRow63:last-child span').textContent=visible
   }
  }
  if(d.defaultView.matchMedia('(prefers-reduced-motion: reduce)').matches){
   if(el&&s.reverse){el.style.justifySelf='end';el.style.left='-10px'}
   return
  }
  if(stack){
   const newest=stack.lastElementChild;
   if(!newest||!stack.animate||stack.childElementCount<2)return;
   const shift=newest.getBoundingClientRect().height+4;
   // Move the labels inside the clipped viewport.
   for(const line of stack.children)line.animate([{transform:'translateY('+shift+'px)'},{transform:'translateY(0)'}],
    {duration:180,easing:'cubic-bezier(.215,.61,.355,1)'});
   return
  }
  // A stationary row expires independently of the scrolling copy. The
  // sample receives one local demonstration every four seconds.
  for(const fixed of d.querySelectorAll('.dmPinnedTop,.dmPinnedBottom')){
   if(!fixed.animate)continue;
   const cycle=Math.ceil(s.fixed/4)*4;
   if(cycle>s.fixed)fixed.animate([
    {visibility:'visible',offset:0},{visibility:'visible',offset:s.fixed/cycle},
    {visibility:'hidden',offset:s.fixed/cycle},{visibility:'hidden',offset:1}
   ],{duration:cycle*1000,iterations:Infinity})
  }
  if(!el||!el.animate)return;
  const area=el.parentElement,width=area.clientWidth;
  if(!width||!el.offsetWidth)return;
  // All samples use one logical clock and one linear speed. Include the
  // real width of every label, including the wrap from last to first.
  const gap=40,items=[el];
  if(s.burst||width>=el.offsetWidth+gap*2){
   for(const text of s.burst?(s.expiredBurst?['新消息']:['画面恢复了','新消息']):['弹幕预览']){
    const next=el.cloneNode(true);next.textContent=text;next.setAttribute('aria-hidden','true');
    area.append(next);items.push(next)
   }
  }
  for(const item of items){
   item.style.left='0px';item.style.gridArea=(s.top?'2':'1')+' / 1'
  }
  const widths=items.map(item=>Math.ceil(item.offsetWidth)+1);
  const path=Math.max(width+Math.max(...widths),widths.reduce((n,w)=>n+w+gap,0));
  const duration=1000*path/Math.max(20,s.speed);
  let start=0;
  const animations=items.map((item,i)=>{
   const ink=widths[i],a=s.reverse?-ink:width,b=s.reverse?width:-ink;
   const from={transform:'translateX('+a+'px)',offset:0};
   const to={transform:'translateX('+b+'px)',offset:(ink+width)/path};
   const frames=to.offset===1?[from,to]:[from,to,{...to,offset:1}];
   const animation=item.animate(frames,{duration,iterations:Infinity,easing:'linear'});
   animation.currentTime=duration*((width*.4-start+path)%path)/path;
   start+=ink+gap;
   return animation
  });
  const label='按住弹幕或长按空格暂停同轨预览，松开继续';
  area.setAttribute('aria-label',label);area.title=label;area.tabIndex=0;
  const hold=value=>{for(const item of animations)value?item.pause():item.play()};
  area.onpointerdown=e=>{
   if(e.button!==0||!e.isPrimary||!e.target.closest('.dmMoving'))return;
   area.setPointerCapture(e.pointerId);hold(true)
  };
  area.onlostpointercapture=area.onpointercancel=area.onblur=()=>hold(false);
  area.onkeydown=area.onkeyup=e=>{
   if(e.code!=='Space')return;
   e.preventDefault();e.stopPropagation();
   if(!e.repeat)hold(e.type==='keydown')
  };
 };
 animateSample();
 const text=(sel,attr,label,max,apply,enter)=>{
  const el=q(sel);if(!el)return;
  el.textContent=s[attr];el.contentEditable='plaintext-only';el.setAttribute('role','textbox');el.setAttribute('aria-label',label);
  const change=()=>{s[attr]=Array.from(el.textContent.replace(/\r?\n/g,'')).slice(0,max).join('');if(el.textContent!==s[attr])el.textContent=s[attr];apply()};
  el.oninput=e=>{if(!e.isComposing)change()};el.oncompositionend=change;
  el.onkeydown=e=>{if(e.isComposing)return;if(e.key==='Enter'){e.preventDefault();e.stopPropagation();change();enter()}else if(e.key==='Escape'&&s[attr]){e.preventDefault();e.stopPropagation();el.textContent='';change()}}
 };
 const rows=()=>{
  for(const pic of d.querySelectorAll('.orderItem img[data-media]'))pic.src=images(pic.dataset.media);
  for(const el of demoTargets()){
   el.tabIndex=0;el.style.cursor='pointer';
   if(el.matches('.dmVisible,.dmSwitch')){el.setAttribute('role','switch');el.setAttribute('aria-checked',String(!!el.querySelector('.checked')))}
   else el.setAttribute('role','button')
  }
  for(const grip of d.querySelectorAll('.dmHandle')){
   const from=Number(grip.parentNode.dataset.dmSite);
   grip.onkeydown=e=>{
    if(!['ArrowUp','ArrowDown'].includes(e.key))return;
    e.preventDefault();e.stopPropagation();dmOrderChange(s,from,s.ordered.indexOf(from)+(e.key==='ArrowUp'?-1:1))
   };
   grip.onpointerdown=e=>{
    if(e.button!==0)return;
    const list=q('.orderScroll');let to=null;
    grip.setPointerCapture(e.pointerId);
    grip.onpointermove=m=>{
     if(m.clientY<list.getBoundingClientRect().top+26)list.scrollTop-=15;
     if(m.clientY>list.getBoundingClientRect().bottom-30)list.scrollTop+=15;
     to?.classList.remove('destination');to=d.elementFromPoint(m.clientX,m.clientY)?.closest('.orderItem');to?.classList.add('destination')
    };
    const end=cancel=>{
     to?.classList.remove('destination');grip.onpointermove=grip.onpointerup=grip.onpointercancel=null;
     if(to&&!cancel)dmOrderChange(s,from,s.ordered.indexOf(Number(to.dataset.dmSite)))
    };
    grip.onpointerup=()=>end(false);grip.onpointercancel=()=>end(true)
   }
  }
 };
 rows();
 text('.dmDraft','draft','屏蔽词',40,()=>q('.dmLength').textContent=Array.from(s.draft).length+'/40',()=>q('.dmAdd').click());
 text('.orderQuery','query','搜索平台',64,()=>{q('.platformRows').innerHTML=frame.platformRows63(s);rows()},()=>q('.dmVisible')?.focus());
 for(const line of d.querySelectorAll('[data-dm-range]')){
  const key=line.dataset.dmRange,[title,min,max,step,unit]=frame.dmSpec63(key);
  const slide=line.querySelector('.slide');
  line.tabIndex=0;line.setAttribute('role','slider');line.setAttribute('aria-label',title);
  for(const [k,v]of Object.entries({min,max,now:s[key]}))line.setAttribute('aria-value'+k,v);
  line.style.touchAction='pan-y';
  const set=v=>{
   s[key]=Math.max(min,Math.min(max,Math.round(v/step)*step));
   const percent=(s[key]-min)/(max-min)*100;
   slide.firstElementChild.style.width=percent+'%';line.setAttribute('aria-valuenow',s[key]);
   line.querySelector('.dmValue').textContent=key==='textSize'&&s[key]===11?'自动':(key==='size'?s[key].toFixed(1):s[key])+unit;
   const sample=q('.dmPreview');if(sample){sample.outerHTML=frame.dmSample63(s);animateSample()}
   if(q('.dmPresets')){const active=frame.dmPresetIndex63(s);qa('.dmPresets .opt',d).forEach((v,i)=>v.classList.toggle('on',i===active))}
   if(key==='fps'){
     const hint=q('[data-dm-switch="auto"] .meta');
     if(hint)hint.textContent=frame.dmFrameGuide63(s)
    }
   if(key==='length')q('[data-dm-switch="long"] .meta').textContent='超过 '+s.length+' 字时屏蔽'
  };
  line.onkeydown=e=>{
   const change={ArrowRight:step,ArrowLeft:-step,ArrowUp:step,ArrowDown:-step,Home:min-s[key],End:max-s[key]}[e.key];
   if(change==null)return;e.preventDefault();e.stopPropagation();set(s[key]+change)
  };
  line.onpointerdown=e=>{
   if(e.button!==0)return;
   line.focus({preventScroll:true});const rect=slide.getBoundingClientRect();
   const read=m=>set(min+(m.clientX-rect.left)/rect.width*(max-min));
   line.setPointerCapture(e.pointerId);read(e);line.onpointermove=read;line.onpointerup=line.onpointercancel=()=>{line.onpointermove=null}
  }
 }
}
function dmClick(n){
 if(!n.closest('.dm63'))return false;
 const s=dmSessions.get(current.key);if(!s)return false;
 const flag=n.closest('[data-dm-switch]'),grip=n.closest('.dmHandle'),visible=n.closest('.dmVisible');
 if(grip)return true;
 if(visible){
  const i=Number(visible.closest('[data-dm-site]').dataset.dmSite),index=s.ordered.indexOf(i);
  if(index>=0&&s.ordered.length===1){say('至少保留一个平台。');return true}
  if(index<0)s.ordered.push(i);else s.ordered.splice(index,1);
  if(!s.ordered.includes(s.preferred))s.preferred=s.ordered[0];
  refreshDm(s,'[data-dm-site="'+i+'"] .dmVisible');return true
 }
 if(flag){
  const k=flag.dataset.dmSwitch;s[k]=!s[k];refreshDm(s,'[data-dm-switch="'+k+'"]');return true
 }
 if(n.matches('.orderSearch,.resetOrder')){
  s.find=n.matches('.resetOrder')||!s.find;s.query='';refreshDm(s,'.orderQuery',true);return true
 }
 if(n.matches('.dmDefault')){
  modal('恢复默认？',E('p','','重新显示所有可用平台并恢复默认顺序。'),B('取消',closeModal),B('恢复默认',()=>{closeModal();s.ordered=Array.from({length:frame.siteCount63()},(_,i)=>i);refreshDm(s,'',true)}));return true
 }
 if(n.matches('.dmAdd')){
  const raw=s.draft.trim();if(!raw||s.words.includes(raw)){say(raw?'已添加这个词。':'请输入关键词。');return true}
  if(raw.startsWith('/')&&raw.endsWith('/')&&raw.length>=2){
   try{if(raw==='//')throw new Error();new RegExp(raw.slice(1,-1),'i')}catch{say('表达式格式错误。');return true}
  }
  s.words.push(raw);s.draft='';refreshDm(s,'.dmDraft');say('已添加屏蔽词。');return true
 }
 if(n.matches('.dmManage')){
  const k=n.dataset.dmManage;
  const open=()=>modal(n.querySelector('.name').textContent,...(s[k].length?s[k].map((v,i)=>B('移除 '+v,()=>{s[k].splice(i,1);refreshDm(s);open()},'wide')):[E('p','','暂无记录')]),B('关闭',closeModal));
  open();return true
 }
 if(n.closest('.dmStep')){
  const k=n.closest('.dmStep').dataset.dmStep;s[k]=Math.max(0,Math.min(999,s[k]+(n.matches('.dmLess')?-1:1)));
  n.closest('.dmStep').querySelector('.dmCount').textContent=s[k];return true
 }
 if(n.closest('.dmStackChoice')){
  const key=current.key;
  const pick=stacked=>{
   closeModal();
   if(!present||current.key!==key||dmSessions.get(key)!==s)return;
   s.stacked=stacked;refreshDm(s,'.dmStackChoice')
  };
  modal('竖屏全屏弹幕布局',
   B('横向滚动',()=>pick(false),s.stacked?'wide':'wide solid'),
   B('左下向上滚动',()=>pick(true),s.stacked?'wide solid':'wide'),
   B('预览左下角堆叠',()=>{
    closeModal();
    if(current.key!==key)return;
    demoRoom.portraitArea63=s.area;
    previewTo('ui.chat.portrait')
   },'wide'),B('取消',closeModal,'wide'));
  return true
 }
 if(n.matches('.dmDestination')){previewTo(n.dataset.dmTo);return true}
 if(n.matches('.dmAdvance'))s.advanced=!s.advanced;
 else if(n.matches('.dmStyle .opt'))s.style=[...n.parentNode.children].indexOf(n);
 else if(n.matches('.dmPresets .opt'))Object.assign(s,frame.dmPick63([...n.parentNode.children].indexOf(n)));
 else if(n.matches('.dmSave')){s.custom=Object.fromEntries(['area','speed','size','opacity','border','stroke','auto','fps'].map(k=>[k,s[k]]));say('已保存当前外观。')}
 else if(n.matches('.dmUse')&&s.custom)Object.assign(s,s.custom);
 else return false;
 refreshDm(s);return true
}
