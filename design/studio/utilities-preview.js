// Board-specific transient state. No persistent storage, camera or cloud access.
const utilitySessions=new Map();
function enterUtilities(){
 if(!present||!iframeDoc.querySelector('.ut63'))return;
 const key=current.key;
 if(!utilitySessions.has(key)){
  const s=frame.utilitySession63();s.counts=Object.fromEntries(s.tags.map((t,i)=>[t,18-i]));utilitySessions.set(key,s)
 }
 const s=utilitySessions.get(key);
 utilityDraw(s,'',s.changed)
}
function utilityDraw(s,focus='',again=true,top=false){
 const app=iframeDoc.querySelector('#app'),offset=app.querySelector('.uScroll')?.scrollTop||0;
 if(again){
  s.changed=true;
  app.innerHTML=frame.utilityPage63(s);
  for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
  const scroll=app.querySelector('.uScroll');if(scroll)scroll.scrollTop=top?0:offset
 }
 for(const n of demoTargets()){
  n.tabIndex=0;n.setAttribute('role','button');
  if(n.querySelector('.toggle')){n.setAttribute('role','switch');n.setAttribute('aria-checked',String(n.querySelector('.toggle').classList.contains('checked')))}
  if(n.matches('.uParts .opt'))n.setAttribute('aria-pressed',String(n.classList.contains('on')))
 }
 function move(i,j){
  if(i===j||j<0||j>=s.tags.length)return;
  s.tags.splice(j,0,...s.tags.splice(i,1));utilityDraw(s,'edit'+j)
 }
 let dragging=-1;
 for(const n of app.querySelectorAll('.uTag')){
  const i=Number(n.dataset.tagIndex);
  n.ondragstart=e=>{dragging=i;e.dataTransfer.setData('text/plain',n.querySelector('.name').textContent)};
  n.ondragover=e=>e.preventDefault();
  n.ondrop=e=>{e.preventDefault();if(dragging>=0)move(dragging,i);dragging=-1};
  n.onkeydown=e=>{
   if(!e.altKey||!['ArrowDown','ArrowUp'].includes(e.key))return;
   e.preventDefault();e.stopPropagation();move(i,i+(e.key==='ArrowUp'?-1:1))
  };
  n.querySelector('[data-utility^="edit"]').title='编辑 · Alt + 上下键调整顺序'
 }
 if(focus){
  const selected=app.querySelector('[data-utility="'+focus+'"]');if(selected)demoFocus(selected)
 }
}
function utilityAction(n){
 const s=utilitySessions.get(current.key);
 if(!s||!n.closest('.ut63'))return false;
 const target=n.closest('[data-utility]'),id=current.id,key=current.key;
 if(!target){
  if(n.matches('.back'))backPreview();
  else if(n.matches('.nav')&&id==='kit.nav'&&Array.from(n.parentElement.querySelectorAll('.nav')).indexOf(n)<4){
   s.filter=Array.from(n.parentElement.querySelectorAll('.nav')).indexOf(n);utilityDraw(s,'filter'+s.filter)
  }else return false;
  return true
 }
 const a=target.dataset.utility,v=s.v,i=Number(a.match(/\d+$/)?.[0]||0),jobs=['route.RecordPage','route.Recorder'].includes(id);
 const all=Object.fromEntries(s.spec.groups.flatMap(g=>g.rows).map(x=>[x.id,x])),x=all[a];
 const refresh=(focus=a,top=false)=>utilityDraw(s,focus,true,top);
 const accept=fn=>()=>{closeModal();if(present&&current.key===key)fn()};
 const menu=(title,entries)=>modal(title,...entries.map(([label,fn,kind])=>B(label,accept(fn),kind||'')));
 const confirm=(title,hint,fn)=>modal(title,E('p','',hint),B('取消',closeModal),B('确认',accept(fn),'solid'));
 const info=(title,detail)=>modal(title,E('p','',detail),B('返回',closeModal));
 const write=(title,value,fn,length=40)=>{
  const box=E('input');box.value=value;box.maxLength=length;box.placeholder=title;box.setAttribute('aria-label',title);
  const submit=()=>{const body=box.value.trim();if(!body){box.focus();return}accept(()=>fn(body))()};
  box.onkeydown=e=>{if(!e.isComposing&&e.key==='Enter'){e.stopPropagation();e.preventDefault();submit()}};
  modal(title,box,B('取消',closeModal),B('确定',submit,'solid'));box.focus()
 };
 const send=m=>{s.messages.push(m);s.draft='';s.tab=0;refresh('local');const area=iframeDoc.querySelector('.uScroll');area.scrollTop=area.scrollHeight};
 const pages={settings:'route.RecordSettings',server:'ui.data.webdav-config',auto:'ui.data.auto',playlist:'ui.iptv.origin',guide:'ui.iptv.origin',selected:'ui.iptv.guide',popular:'ui.iptv.popular',headers:'ui.iptv.ua',location:'ui.record.directory',openDm:'ui.chat.look',style:'ui.chat.local-style',localHistory:'ui.chat.local-history',favorites:'route.Favorite',hot:'route.Popular',areas:'route.Areas',records:'route.RecordPage',expand:'route.LivePlay'};
 let blocker=x?.needs,reason='';
 while(blocker){if(!v[blocker])reason=blocker;blocker=all[blocker]?.needs}
 if(reason){refresh(reason);say('先开启「'+all[reason].title+'」');return true}
 if(x?.kind==='toggle'){v[a]=!v[a];refresh()}
 else if(x?.kind==='pick')menu(x.title,x.options.map(t=>[t,()=>{v[a]=t;refresh()},v[a]===t?'solid':'']));
 else if(x?.kind==='edit')write(x.title,v[a]||x.detail,t=>{v[a]=t;refresh()});
 else if(a.startsWith('tab')||a.startsWith('filter')){s[a.startsWith('tab')?'tab':'filter']=i;refresh(a,true)}
 else if(a.startsWith('task-')){
  const status=s.done[i]??i%6;
  const detail=()=>info('任务详情',frame.show?frame.show(i)[2]+' · '+target.closest('.uJob').innerText:target.closest('.uJob').innerText);
  const redo=()=>{s.done[i]=1;refresh('filter'+s.filter);say('已在预览中重新开始录制')};
  const remove=()=>confirm('移出列表','不会删除已经保存的文件。',()=>{s.removed.add(i);refresh('tab'+s.tab)});
  if(a.startsWith('task-more'))menu('任务菜单',[['查看详情',detail],['移出列表',remove]]);
  else if(a.startsWith('task-detail'))detail();
  else if(s.tab)previewTo('ui.record.player');
  else if(status===0)redo();
  else if([1,2].includes(status))confirm(status===1?'停止录制':'取消等待','只更改本次预览中的任务。',()=>{if(status===1)s.done[i]=3;else s.removed.add(i);refresh('filter'+s.filter)});
  else if(status===4)previewTo('ui.record.directory');
  else info('已保存文件','文件夹由客户端打开。')
 }
 else if(a.startsWith('room'))previewTo(i===4?'route.ReplayArchives':'route.LivePlay');
 else if(a.startsWith('backup'))previewTo('ui.data.webdav-restore');
 else if(/^pin\d+$/.test(a)){s.pinned=s.pinned===s.tags[i]?'':s.tags[i];refresh()}
 else if(/^remove\d+$/.test(a))confirm('移除「'+s.tags[i]+'」','标签内的直播间将保留在关注列表。',()=>{
   if(s.pinned===s.tags[i])s.pinned='';delete s.counts[s.tags[i]];s.tags.splice(i,1);refresh('add')
 });
 else if(a==='add'||a.startsWith('edit')){
  const add=a==='add',old=add?'':s.tags[i];
  write(add?'添加标签':'编辑标签',old,t=>{
   if(t===old)return;
   if(s.tags.includes(t)){say('标签已存在');return}
   if(add){s.tags.push(t);s.counts[t]=0}else{
    s.tags[i]=t;s.counts[t]=s.counts[old];delete s.counts[old];if(s.pinned===old)s.pinned=t
   }
   refresh('edit'+(add?s.tags.length-1:i))
  })
 }
 else if(a in pages)previewTo(pages[a]);
 else switch(a){
  case 'manual':write('手动输入地址','',text=>{
   let url;try{url=new URL(text)}catch{}
   if(!url||!['https:','http:'].includes(url.protocol)||url.username||url.password){say('请核对网址');return}
   confirm('确认目标站点',url.host+' · '+url.pathname,()=>say('预览不访问外部网站。'))
  },2048);break;
  case 'camera':s.front=!s.front;s.torch=false;refresh();break;
  case 'torch':if(s.front)say('切回后置镜头后使用照明');else{s.torch=!s.torch;refresh()}break;
  case 'folder':if(jobs){s.tab=1;refresh('tab1',true)}else info('收藏备份','此目录含三份配置与关注备份。');break;
  case 'check':s.more=true;refresh();break;
  case 'visit':if(id==='kit.notice'&&s.tab){s.tab=0;refresh('tab0')}else previewTo('route.Popular');break;
  case 'reset':confirm('恢复录制默认值','保留现有任务与录制文件。',()=>{s.v=frame.utilitySession63().v;refresh()});break;
  case 'clear':confirm(id==='route.Logs'?'清空日志':'清空录制文件目录','只清空预览数据。',()=>{s.cleared=true;refresh();say('已清空预览数据')});break;
  case 'play':s.paused=!s.paused;refresh();break;
  case 'local':write('本地弹幕',s.draft,t=>{s.draft=t;refresh('send')},120);break;
  case 'send':if(s.draft)send(s.draft);else write('发送本地弹幕','',send,120);break;
  case 'save':modal('已保存偏好',B('撤销',accept(()=>{v.saved=false;say('已撤销')})),B('确定',accept(()=>v.saved=true)));break;
  case 'browser':info('外部浏览器','https://live.bilibili.com/ · 预览保留在本地。');break;
  default:info(x?.title||target.title||'客户端操作',(x?.detail||s.spec.title)+'。此操作需要客户端接入，预览仅保留示例。')
 }
 return true
}
