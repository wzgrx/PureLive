// Local interaction data. No automatic clipboard reads or external navigation.
const findSessions=new Map();
function enterFind(){
 if(!present||current.id!=='route.Search')return;
 let s=findSessions.get(current.key);
 if(s)paintFind(s);else{
  s=frame.searchModel(current.stage);findSessions.set(current.key,s);bindQuery(s)
 }
}
function bindQuery(s){
 const el=iframeDoc.querySelector('.queryText');if(!el)return;
 el.contentEditable='plaintext-only';el.setAttribute('role','textbox');el.setAttribute('aria-label','输入搜索内容');
 el.dataset.hint=prof.w<355?'主播、房间或链接':'主播、直播间或粘贴链接';
 el.textContent=s.query;el.classList.remove('muted');
 el.oninput=()=>{
  const hadText=!!s.query;
  s.query=el.textContent.slice(0,2048);
  if(s.query!==el.textContent)el.textContent=s.query;
  if(hadText===!!s.query)return;
  const box=iframeDoc.createElement('div');box.innerHTML=frame.findBar(s);
  const next=box.querySelector('.queryField .act');
  next.tabIndex=0;next.setAttribute('role','button');
  el.closest('.queryField').querySelector('.act').replaceWith(next)
 };
 el.onkeydown=e=>{
  if(e.key==='Enter'&&!e.isComposing){e.preventDefault();e.stopPropagation();if(s.phase==='loading'){s.phase='main';paintFind(s,true)}else findSubmit(s)}
  else if(e.key==='Escape'){e.stopPropagation();el.blur()}
 };
 el.onpaste=event=>{
  const text=event.clipboardData?.getData('text/plain');if(!text)return;
  event.preventDefault();el.textContent=text.trim().slice(0,2048);el.oninput();
  if(/https?:\/\//i.test(s.query))findSubmit(s)
 }
}
function paintFind(s,focus=false){
 const app=iframeDoc.querySelector('#app'),offset=app.querySelector('.searchResults')?.scrollTop||0;
 app.innerHTML=frame.searchPage(s);
 for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 for(const node of demoTargets()){node.tabIndex=0;node.style.cursor='pointer';node.setAttribute('role','button')}
 bindQuery(s);
 if(focus){const el=app.querySelector('.queryText');el.focus();const range=iframeDoc.createRange();range.selectNodeContents(el);const selection=frame.getSelection();selection.removeAllRanges();selection.addRange(range)}
 else if(s.keep){app.querySelector('.searchResults').scrollTop=offset;s.keep=false}
}
function findRoomLink(raw){
 const match=raw.match(/https?:\/\/[^\s\u3000<>，。！？]+/i);if(!match)return null;
 try{
  const u=new URL(match[0]),sites={'live.bilibili.com':0,'www.douyu.com':1,'douyu.com':1,'www.huya.com':2,'huya.com':2,'live.douyin.com':3,'live.kuaishou.com':4};
  if(!Object.hasOwn(sites,u.hostname)||u.username||u.password||u.port)return false;
  const pattern=u.hostname==='live.kuaishou.com'?/^\/u\/([\w-]+)\/?$/:/^\/([\w-]+)\/?$/;
  const id=u.pathname.match(pattern)?.[1];if(!id||id.length>64)return false;
  if(u.hostname==='live.bilibili.com'&&!/^\d+$/.test(id))return false;
  return lib.inventory.platforms[sites[u.hostname]].name+' · '+id
 }catch{return false}
}
function findSubmit(s){
 s.query=s.query.trim();
 if(!s.query){s.phase='main';paintFind(s,true);return}
 const link=findRoomLink(s.query);
 if(link!==null){s.phase=link?'link':'badLink';s.link=link||''}
 else{
  s.recents=[s.query,...s.recents.filter(t=>t!==s.query)].slice(0,8);
  s.phase='results'
 }
 paintFind(s)
}
function searchClick(n){
 const s=findSessions.get(current.key);
 if(!s||current.id!=='route.Search'||!n.closest('.search63'))return false;
 if(n.matches('.pasteQuery,.queryField')){
  const el=iframeDoc.querySelector('.queryText');el.focus();
  if(n.matches('.pasteQuery'))say('请在输入框粘贴分享文字。只在预览中识别，未读取系统剪贴板。')
 }
 else if(n.matches('.clearWord')){s.phase='main';s.query='';paintFind(s,true)}
 else if(n.matches('.submitQuery')){
  if(s.phase==='loading'){s.phase='main';paintFind(s,true)}
  else findSubmit(s)
 }
 else if(n.matches('.findKind .opt')){s.people=qa('.opt',n.parentNode).indexOf(n)===1;if(s.query)findSubmit(s);else paintFind(s)}
 else if(n.matches('.findScope')){
  const names=['全部平台',...lib.inventory.platforms.map(p=>p.name)];
  modal('搜索范围',...names.map((t,i)=>B(t,()=>{closeModal();s.site=i-1;if(s.query)findSubmit(s);else paintFind(s)},s.site===i-1?'solid wide':'wide')))
 }
 else if(n.matches('.findFilter')){
  const opt=(title,which)=>B(title,()=>{closeModal();if(which)s.sort=1-s.sort;else s.offline=!s.offline;if(s.query)findSubmit(s);else paintFind(s)},'wide');
  modal('筛选与排序',opt(s.offline?'仅看直播':'包含未开播',0),opt(s.sort?'按综合排序':'按最新排序',1))
 }
 else if(n.matches('.clearRecents')){
  modal('清除最近搜索？',B('取消',closeModal),B('清除搜索记录',()=>{s.recents=[];closeModal();paintFind(s)}))
 }
 else if(n.matches('.queryWords .opt')){s.query=n.textContent;findSubmit(s)}
 else if(n.matches('.findHistory'))previewTo('route.History');
 else if(n.matches('.personFollow')){
  const id=Number(n.closest('.found').dataset.result);if(!s.followed.delete(id))s.followed.add(id);s.keep=true;paintFind(s)
 }
 else if(n.matches('.found,.recentGrid .mediaRow')){
  if(n.dataset.result==='8'){previewTo('ui.room.details');return true}
  demoRoom.name=n.querySelector('.name')?.textContent;previewTo('route.LivePlay')
 }
 else if(n.matches('.empty .btn')){
  if(s.phase==='main'){s.phase='recent';paintFind(s)}
  else if(s.phase==='error')findSubmit(s);
  else if(s.phase==='link'){demoRoom.name=s.link;previewTo('route.LivePlay')}
  else paintFind(s,true)
 }else return false;
 return true
}
