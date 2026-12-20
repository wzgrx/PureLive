// Keep the query local to the canvas. Returning from a detail restores the originating search.
const optionSessions=new Map();
function enterOptions(){
 if(!present||current.id!=='route.Settings')return;
 let state=optionSessions.get(current.key);
 if(!state){state={q:current.stage==='results'?'弹幕':'',offset:0,theme:0,flags:new Map()};optionSessions.set(current.key,state)}
 else if(state.q!==(current.stage==='results'?'弹幕':''))iframeDoc.querySelector('#app').innerHTML=frame.optionsPage(state.q);
 const root=iframeDoc.querySelector('.options63');if(!root)return;
 function paint(q){
  const before=root.querySelector('.pageInner');
  if(!state.q&&q)state.offset=before.scrollTop;
  state.q=q;state.edited=true;
  const next=iframeDoc.createElement('div');next.innerHTML=frame.optionsPage(q);
  before.replaceChildren(...next.querySelector('.pageInner').childNodes);
  for(const select of ['.settingsMain>.titlebar','.optionsHeader>.titlebar']){
   const title=root.querySelector(select),fresh=next.querySelector(select);
   if(title&&fresh&&!title.querySelector('.prefSearch'))title.replaceChildren(...fresh.childNodes)
  }
  if(q)liveLookup(q,root);
  root.querySelector('.settingsSplit')?.classList.toggle('searching',!!q);
  const field=root.querySelector('.prefSearch');
  field.classList.toggle('active',!!q);
  const clear=field.querySelector('.prefClear');
  if(q&&!clear)field.append(next.querySelector('.prefClear'));
  if(!q)clear?.remove();
  for(const x of demoTargets()){x.tabIndex=0;x.style.cursor='pointer';x.setAttribute('role','button')}
  before.scrollTop=q?0:state.offset;
  apply()
 }
 function apply(){
  for(const item of root.querySelectorAll('.prefRow[data-setting]')){
   const id=item.dataset.setting;
   if(state.flags.has(id))item.querySelector('.toggle')?.classList.toggle('checked',state.flags.get(id))
  }
  root.querySelectorAll('.chooseMode .opt').forEach((x,i)=>x.classList.toggle('on',i===state.theme));
  if(root.querySelector('.settingsSplit')){
   iframeDoc.body.classList.toggle('dark',state.theme?state.theme===2:!!prof.dark);
   iframeDoc.body.classList.toggle('light',!iframeDoc.body.classList.contains('dark'))
  }
 }
 if(state.edited&&state.q)liveLookup(state.q,root);
 const el=root.querySelector('.optText');el.contentEditable='plaintext-only';
 el.setAttribute('role','searchbox');el.setAttribute('aria-label','搜索设置');
 el.classList.remove('muted');el.textContent=state.q;
 const filter=()=>{
  const q=el.textContent.trim().slice(0,96);
  if(el.textContent.length>96)el.textContent=q;
  if(q!==state.q)paint(q)
 };
 el.oninput=e=>{if(!e.isComposing)filter()};el.oncompositionend=filter;
 el.onkeydown=e=>{
  if(e.isComposing)return;
  if(e.key==='Enter'){e.preventDefault();e.stopPropagation();filter();root.querySelector('.settingHit')?.focus()}
  if(e.key==='Escape'&&state.q){e.preventDefault();e.stopPropagation();el.textContent='';filter()}
 };
 apply()
}
function optionClick(n){
 if(current.id!=='route.Settings'||!n.closest('.options63'))return false;
 const state=optionSessions.get(current.key);if(!state)return false;
 const el=iframeDoc.querySelector('.options63 .optText');
 if(n.matches('.prefClear')||n.matches('.back')&&state.q){el.textContent='';el.oninput({});el.focus();return true}
 if(n.matches('.prefSearch,.options63 .empty .btn')){
  el.focus();if(n.matches('.btn')){const r=iframeDoc.createRange();r.selectNodeContents(el);const sel=frame.getSelection();sel.removeAllRanges();sel.addRange(r)}
  return true
 }
 if(n.matches('.chooseMode .opt')){
  state.theme=qa('.opt',n.parentNode).indexOf(n);
  enterOptions();return true
 }
 const row=n.closest('[data-setting]');
 if(row){
  if(row.dataset.setting.startsWith('search.')){
   const x=frame.locatorRank63(state.q,'').hits.find(r=>r.id===row.dataset.setting);
   if(x){openLookupTarget(x);return true}
  }
  const toggle=row.querySelector('.toggle');
  if(toggle){
   toggle.classList.toggle('checked');state.flags.set(row.dataset.setting,toggle.classList.contains('checked'))
  }else if((current.profile.startsWith('ios')||current.profile==='ipad')&&
      ['setting.system_pip','setting.pause_on_pip_close'].includes(row.dataset.setting)){
   previewTo(row.dataset.setting==='setting.system_pip'?'setting.auto_pip':'subpage.backgroundPlay')
  }else previewTo(row.dataset.setting);
  return true
 }
 return false
}
