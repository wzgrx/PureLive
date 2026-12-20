// Keep the keyboard, query, origin and row identity while traversing results.
const lookupSessions=new Map();
let lookupTarget=null;
function openLookupTarget(x){
 if(!x)return;
 lookupTarget=x;previewTo(x.destination)
}
function focusLookupTarget(){
 const x=lookupTarget;if(!x||current.id!==x.destination)return;
 lookupTarget=null;
 const d=iframeDoc;
 let target=x.site?d.querySelector('img[data-media="mark_'+x.site+'.webp"]')?.closest('.item'):null;
 if(!target)target=[...d.querySelectorAll('.item,.choice,.opt')].find(row=>(row.querySelector('.name')||row).textContent.trim()===frame.uiText63(x.title,x.id));
 if(target){target.tabIndex=0;demoFocus(target)}
}
function liveLookup(q,root){
 const {hits}=frame.locatorRank63(q,'');
 const pane=root.querySelector('.pageInner');if(!pane)return;
 const count=root.querySelector('.tally');if(count)count.textContent=hits.length+' 项';
 if(!hits.length){
  pane.innerHTML=frame.empty('search','没有找到相关设置','试试“录制 画质”或“小窗 弹幕”。','修改搜索词');
  return
 }
 const old=new Map();
 for(const x of hits){
  if(!old.has(x.path))old.set(x.path,[]);
  old.get(x.path).push(x)
 }
 pane.innerHTML=[...old].map(([p,rows])=>frame.label(p,rows.length+' 项')+frame.list(rows.map(x=>frame.item('search',x.title,'',frame.ic('arrow_right_s',18),'settingHit').replace('<div ','<div data-setting="'+x.id+'" ')).join(''))).join('')
}
function enterLocator(){
 if(!present)return;
 focusLookupTarget();
 const root=iframeDoc.querySelector('.locator63');if(!root)return;
 const input=root.querySelector('.lookupText'),field=root.querySelector('.lookupBox'),result=root.querySelector('.lookupBody');
 let s=lookupSessions.get(current.key);
 if(!s){s={query:input.textContent,pin:current.id,focus:'',y:0};lookupSessions.set(current.key,s)}
 input.contentEditable='plaintext-only';input.setAttribute('role','searchbox');input.setAttribute('aria-label','搜索设置');
 function prepare(){
  for(const p of result.querySelectorAll('img[data-media]'))p.src=images(p.dataset.media);
  for(const btn of demoTargets()){
   btn.tabIndex=0;btn.setAttribute('role','button');btn.style.cursor='pointer'
  }
  for(const item of result.querySelectorAll('.lookupLink'))item.setAttribute('aria-label',item.querySelector('.name').textContent+'，'+item.querySelector('.meta').textContent);
  field.classList.toggle('blank',!s.query)
 }
 function update(){
  const next=input.textContent.replace(/[\r\n]+/g,' ').slice(0,100);
  if(input.textContent!==next)input.textContent=next;
  s.query=next;s.focus='';s.y=0;
  result.innerHTML=frame.locatorResults63(next,s.pin);prepare()
 }
 if(input.textContent!==s.query){const previous=s.focus;input.textContent=s.query;update();s.focus=previous}
 else prepare();
 input.oninput=e=>{if(!e.isComposing)update()};input.oncompositionend=update;
 input.onkeydown=e=>{
  if(e.isComposing)return;
  if(e.key==='Escape'&&s.query){e.preventDefault();e.stopPropagation();input.textContent='';update()}
  if(e.key==='Enter'||e.key==='ArrowDown'){
   e.preventDefault();e.stopPropagation();
   const found=result.querySelector('.lookupResults .lookupLink');
   if(found)e.key==='Enter'?found.click():demoFocus(found)
  }
 };
 if(s.focus)result.querySelector('[data-lookup="'+s.focus+'"]')?.focus({preventScroll:true})
}
function lookupAction(n){
 const s=lookupSessions.get(current.key);
 if(!s||!n.closest('.locator63'))return false;
 const d=iframeDoc,field=d.querySelector('.lookupText');
 if(n.matches('.lookupClear,.empty .btn')){
  field.textContent='';field.oninput({});field.focus()
 }else if(n.matches('.lookupBox'))field.focus();
 else if(n.matches('.lookupGroup'))previewTo('category.'+n.dataset.group);
 else if(n.matches('.lookupLink')){
  const id=n.dataset.lookup;
  s.focus=id;s.y=d.querySelector('.lookupResultsPane').scrollTop;
  openLookupTarget(frame.locatorRank63(n.querySelector('.name').textContent,id).hits.find(x=>x.id===id))
 }else if(n.matches('.back'))backPreview();
 else return false;
 return true
}
