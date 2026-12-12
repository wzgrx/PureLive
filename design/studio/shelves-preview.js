// State is scoped to the current Studio walkthrough. Native features are host intents.
const sceneSessions=new Map();
function enterScene63(){
 if(!present||!iframeDoc.querySelector('.studio63'))return;
 const prior=sceneSessions.get(current.key);
 let s=prior||frame.sessionFor63();
 if(!s)return;
 if(!prior){
  sceneSessions.set(current.key,s);
  if(s.kind==='shelves'){
   s.fast=!!demoRoom.shelfDuration;
   if(s.p.seq===23){s.flags['显示已播时长']=s.fast;s.fields.scroll=demoRoom.shelfScroll||'不滚动'}
   if(s.p.seq===108&&demoRoom.clipSkipped)s.banner=false;
   if([97,98,106,108].includes(s.p.seq)&&demoRoom.shelfQuery)s.fields['搜索']=demoRoom.shelfQuery;
  }
 }
 if(prior||s.fast||s.fields.scroll||!s.banner||s.fields['搜索'])paintScene63(s);
 bindScene63(s)
}
function paintScene63(s,focus){
 const app=iframeDoc.querySelector('#app');
 const remember=[...app.querySelectorAll('.s63flow,.s63tabs')].map(x=>[x.scrollLeft,x.scrollTop]);
 app.innerHTML=frame[s.kind+'63'](s);
 for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 [...app.querySelectorAll('.s63flow,.s63tabs')].forEach((x,j)=>{if(remember[j])x.scrollTo(...remember[j])});
 bindScene63(s);
 if(focus)iframeDoc.querySelector('[data-sc="'+focus+'"]')?.focus({preventScroll:true})
}
function bindScene63(s){
 const el=iframeDoc.querySelector('.studio63');
 if(!el||el.dataset.bound)return;
 el.dataset.bound='yes';
 if(s.kind==='theater')return bindTheater63(el,s);
 if(s.kind==='tools')bindTools63(el,s);
 el.addEventListener('input',event=>{
  const n=event.target,a=n.dataset.sfield;if(!a)return;
  s.fields[a]=n.value;
  if(['筛选房间','筛选记录','查找平台','自定义数量'].includes(a)){
   const pos=n.selectionStart;paintScene63(s);
   const next=iframeDoc.querySelector('[data-sfield="'+a+'"]');
   next?.focus({preventScroll:true});if(next)next.setSelectionRange(pos,pos)
  }else if(n.parentElement.nextElementSibling?.classList.contains('s63meter')){
   const q=n.parentElement.nextElementSibling;q.textContent=n.value.length+' / '+q.textContent.split('/ ').at(-1)
  }
 });
 for(const f of el.querySelectorAll('[data-sfield]')){
  if(f.dataset.sfield.startsWith('标签名'))f.maxLength=15;
  if(f.dataset.sfield.startsWith('备注'))f.maxLength=f.dataset.sfield==='备注内容'?2048:40;
  f.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing&&f.dataset.sfield==='搜索'){e.preventDefault();el.querySelector('[data-sc="search"]').click()}}
 }
}
function sceneAction63(n){
 const b=n.closest('[data-sc]'),s=sceneSessions.get(current.key);if(!b||!s)return false;
 const a=b.dataset.sc,j=Number(a.match(/\d+$/)?.[0]||0),act=a.replace(/\d+$/,''),word=b.getAttribute('aria-label');
 const {seq:i,options:v,layout:l}=s.p,go=(x,stage='main')=>previewTo(x,stage),close=()=>{sceneSessions.delete(current.key);backPreview()},paint=()=>paintScene63(s,a);
 const toggle=(set,n)=>set.has(n)?set.delete(n):set.add(n);
 const pending=(title,body,callback)=>modal(title,E('p',body),B('取消',closeModal),B('确认',()=>{closeModal();callback()},'solid'));
 const edit=(title,initial,valid,done)=>{
  const field=E('input'),err=E('p','');field.value=initial||'';field.setAttribute('aria-label',title);
  const apply=()=>{let x=field.value.trim();if(!valid(x)){err.textContent='请检查输入范围。';field.focus();return}closeModal();done(x);paint()};
  field.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing)apply()};modal(title,field,err,B('取消',closeModal),B('确定',apply,'solid'));field.focus();field.select()
 };
 if(a==='back'){close();return true}
 if(typeof toolsAction63==='function'&&s.kind==='tools'&&toolsAction63({s,a,j,act,word,n,go,close,paint,toggle,pending,edit}))return true;
 if(typeof theaterAction63==='function'&&s.kind==='theater'&&theaterAction63({s,a,j,act,word,n,go,close,paint,toggle,pending,edit}))return true;
 const moveTo=x=>{if(s.kind==='shelves'&&x.startsWith('ui.search.'))demoRoom.shelfQuery=s.fields['搜索']||demoRoom.shelfQuery;go(x)};
 const open=()=>{
  const dest=s.kind==='shelves'?frame.shelfDest63(word):null;
  if(dest){moveTo(dest);return}
  if(word==='新建标签'){go('ui.home.tag-editor');return}
  if(word==='清空选择')s.picked.clear();
  else if(word==='清空备注')s.fields['备注内容']='';
  else if(word==='文字滚动'){
   const all=['不滚动','仅主播名','仅时长'];s.fields.scroll=all[(all.indexOf(s.fields.scroll||all[0])+1)%3]
  }else if(word==='关闭'||word==='本次不再显示'){s.banner=false;if(i===108)demoRoom.clipSkipped=true}
  else if(word==='取消关注分区'){pending('取消关注分区？','保留本地名称和其他分区。',close);return}
  else if(word.includes('重试失败')||word==='仅重试失败项'){s.banner=false;say('已重试未返回的来源，保留当前列表。')}
  else if(l==='choice'||l==='platforms'){close();say('已选择 '+word);return}
  else{say(word+' · 预览使用本地样例');return}
  paint()
 };
 switch(act){
  case 'nav':go(['route.Favorite','route.Popular','route.Areas','route.RecordPage','route.History','route.Settings'][j]);break;
  case 'open':go('route.LivePlay');break;
  case 'area':go('route.AreaRooms');break;
  case 'scope':go('ui.search.scope');break;
  case 'tab':s.tab=j;paint();break;
  case 'more':go('ui.home.actions');break;
  case 'size':s.index=j+(iframeDoc.documentElement.clientWidth<600?2:0);paint();break;
  case 'mode':moveTo(j?'ui.search.anchors':'ui.search.rooms');break;
  case 'search':{
   const input=iframeDoc.querySelector('[data-sfield="搜索"]');
   if(!input){go('route.Search');break}
   const q=input.value.trim();if(!q){input.focus();break}
   demoRoom.shelfQuery=q;go(/https?:\/\//.test(q)?'ui.search.link':'ui.search.rooms');break
  }
  case 'scopeFilter':case 'platform':go(i===90?'ui.discover.area-platforms':'ui.home.platforms');break;
  case 'group':go('ui.home.refresh');break;
  case 'refresh':s.tick++;s.done=true;paint();break;
  case 'sort':go(i>=92&&i!==107?'ui.search.sort':'ui.home.list-order');break;
  case 'jump':{const f=iframeDoc.querySelector('.s63content');f.scrollTop=j?f.scrollHeight:0;break}
  case 'reload':s.reloaded=true;paint();break;
  case 'flag':s.flags[word]=b.querySelector('[role=switch]').getAttribute('aria-checked')!=='true';paint();break;
  case 'check':
   if(s.kind==='shelves'&&i===92&&j===0)s.picked=s.picked.size===v.length?new Set():new Set(v.map((_,ix)=>ix));
   else{toggle(s.picked,j);if(s.kind==='shelves'&&i===92)s.picked.delete(0)}paint();break;
  case 'one':s.index=j;if(l==='platforms'&&i===60)go('ui.home.fallback-area');else if(l==='order'||l==='limit')paint();else open();break;
  case 'up':case 'down':{
   const k=j+(act==='up'?-1:1);if(k>=0&&k<s.order.length){s.order.splice(k,0,...s.order.splice(j,1));paint()}break
  }
  case 'all':case 'invert':{
   for(const q of iframeDoc.querySelectorAll('.s63panel [data-sc^=check]')){
    const k=+q.dataset.sc.slice(5);if(act==='all')s.picked.add(k);else toggle(s.picked,k)
   }paint();break
  }
  case 'date':s.day=j;paint();break;
  case 'prev':case 'next':{let d=new Date(s.year,s.month-1+(act==='next'?1:-1),1);s.day=1;s.year=d.getFullYear();s.month=d.getMonth()+1;paint();break}
  case 'clock':{
   let u=j?'分':'时';edit('设置'+u,s.fields[u]??v[j],x=>/^\d{1,2}$/.test(x)&&+x<(j?60:24),x=>s.fields[u]=x.padStart(2,'0'));break
  }
  case 'expand':s.off=!s.off;paint();break;
  case 'follow':toggle(s.follow,j);paint();break;
  case 'edit':go('ui.home.tag-editor');break;
  case 'clear':pending('清空最近搜索？','只清理本次预览中的关键词。',()=>{s.hidden=new Set(v.map((_,ix)=>ix));paint()});break;
  case 'keyword':demoRoom.shelfQuery=v[j];go('ui.search.rooms');break;
  case 'del':s.hidden.add(j);paint();break;
  case 'fix':if(j===5)edit('修正房间号','',x=>/^\d+$/.test(x),x=>{s.fields.fix=x;s.picked.add(5)});else say('已跳过重复关注');break;
  case 'save':{
   if(Object.entries(s.fields).some(([k,z])=>(k.includes('名称')||k==='标签名')&&!z.trim())){say('请先填写名称');break}
   if(['import','export'].includes(l)&&!s.picked.size){say('请选择一个房间');break}
   if(l==='limit'&&s.index===4&&(!/^\d+$/.test(s.fields['自定义数量']??120)||Number(s.fields['自定义数量']??120)<1)){say('请输入正整数');break}
   if(l==='order'){demoRoom.shelfDuration=!!s.flags['显示已播时长'];demoRoom.shelfScroll=s.fields.scroll;for(const entry of sceneSessions.values())if(entry.kind==='shelves')entry.fast=demoRoom.shelfDuration}
   if(s.kind==='shelves'&&i===86){go('ui.discover.custom-follow');break}
   if(s.kind==='shelves'&&i===66){go('detail.undoDelete');break}
   close();say(word+' · 本地预览');break
  }
  default:open()
 }
 return true
}
