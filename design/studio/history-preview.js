const pastSessions=new Map();
function pastEnter(){
 if(!present||!iframeDoc.querySelector('.past63'))return;
 const s=pastSessions.get(current.key);
 if(s)paintPast(s);
 else pastSessions.set(current.key,frame.pastState63(current.stage))
}
function paintPast(s,reset=false){
 const app=iframeDoc.querySelector('#app'),pos=app.querySelector('.pastBody')?.scrollTop||0;
 app.innerHTML=frame.pastScreen63(s);
 const attach=()=>{
  for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
  for(const x of demoTargets()){x.tabIndex=0;x.setAttribute('role','button');x.style.cursor='pointer'}
 };
 attach();
 const feed=app.querySelector('.pastBody');feed.scrollTop=reset?0:pos;
 const field=app.querySelector('.pastQuery');
 if(!field)return;
 field.contentEditable='plaintext-only';field.setAttribute('role','searchbox');field.setAttribute('aria-label','筛选观看记录');
 const apply=()=>{
  s.query=field.textContent.slice(0,128);if(s.query!==field.textContent)field.textContent=s.query;
  feed.innerHTML=frame.pastContent63(s);feed.scrollTop=0;attach()
 };
 field.oninput=e=>{if(!e.isComposing)apply()};
 field.oncompositionend=apply;
 field.onkeydown=e=>{
  if(e.isComposing)return;
  if(e.key==='Escape'){e.preventDefault();e.stopPropagation();s.filter=false;s.query='';paintPast(s)}
  if(e.key==='Enter'){e.preventDefault();e.stopPropagation();feed.querySelector('.pastRoom')?.focus()}
 }
}
function pastAction(n){
 if(!n.closest('.past63'))return false;
 const s=pastSessions.get(current.key);if(!s)return false;
 const journal=current.id==='route.WatchJournal';
 const draw=(reset=false)=>paintPast(s,reset);
 const action=(label,fn)=>B(label,()=>{closeModal();fn()},'wide');
 const clear=()=>modal(journal?'清空本地观看记录？':'清空历史记录？',E('p','',journal?'最近看过的房间会保留。':'本地观看事件会保留。'),B('取消',closeModal),action('确定清空',()=>{
  if(journal)s.wiped=true;
  else {s.entries=[];s.marked=null;s.filter=false;s.query=''}
  draw(true)
 }));
 if(n.matches('.back')&&(s.filter||s.marked)){
  if(s.marked)s.marked=null;
  else {s.filter=false;s.query=''}
 }else if(n.matches('.pastNav .tab')){
  if(n.matches('.on'))return true;
  const to=journal?'route.History':'route.WatchJournal';
  s.marked=null;
  if(trail.length&&lookup(trail.at(-1).key)?.id===to)backPreview();else previewTo(to);
  return true
 }else if(n.matches('.pastRetry')){s.stage='main'}
 else if(n.matches('.pastDiscover')){previewTo('route.Popular');return true}
 else if(n.matches('.pastFilter,.pastReset')){
  if(n.matches('.pastFilter'))s.filter=!s.filter;
  s.query='';draw(true);iframeDoc.querySelector('.pastQuery')?.focus();return true
 }else if(n.matches('.pastOrder')){s.oldest=!s.oldest;draw(true);return true}
 else if(n.matches('.pastBatch'))s.marked=s.marked?null:new Set();
 else if(n.matches('.pastConfirm')){
  if(!s.marked?.size){say('先选择要关注的主播。');return true}
  say('已模拟关注 '+s.marked.size+' 位主播。');s.marked=null
 }else if(n.matches('.pastRoom')){
  const i=Number(n.dataset.room);
  if(!s.marked){demoRoom.name=frame.show(i)[1];previewTo('route.LivePlay');return true}
  if(s.marked.has(i))s.marked.delete(i);else s.marked.add(i)
 }else if(n.matches('.pastMenu')){
  if(journal){
   const rows=qa('.logEvent',iframeDoc).map(x=>x.innerText.trim()).join('\n\n');
   modal('本地观看记录',action('预览导出',()=>modal('当前筛选的记录',E('pre','readRelease',rows||'没有事件'),B('返回',closeModal))),...(s.wiped?[]:[action('清空本地记录',clear)]))
  }else modal('历史记录',action('刷新',()=>{if(['loading','error'].includes(s.stage))s.stage='main';draw(true)}),
   action('记录上限',()=>modal('记录上限',...[20,50,100,200].map(i=>action(i+' 条',()=>{s.limit=i;draw()})))),
   ...(s.stage==='main'&&s.entries.length?[action('清空历史记录',clear)]:[]));
  return true
 }else if(n.closest('.pastEnabled'))s.log=!s.log;
 else if(n.closest('.pastStarts'))s.start=!s.start;
 else if(n.closest('.pastStops'))s.stop=!s.stop;
 else if(n.matches('.journalDate .opt,.journalType .opt')){
  s[n.closest('.journalDate')?'period':'kind']=[...n.parentNode.children].indexOf(n)
 }else return false;
 draw();return true
}
