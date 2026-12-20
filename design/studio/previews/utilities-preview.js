// Board-specific transient state. No persistent storage, camera or cloud access.
const utilitySessions=new Map();
function previewOldClips63(){
 const clips=[['夏日海岸.mp4',680,true],['晚间电台.m4a',52,false]];
 const selected=new Set(),summary=E('p','wide');
 const submit=B('确认选择',()=>{
  if(!selected.size)return;
  closeModal();say('已选择 '+selected.size+' 份示例，未操作本机文件。')
 },'solid');
 const paint=()=>{
  submit.disabled=selected.size===0;
  const total=[...selected].reduce((sum,i)=>sum+clips[i][1],0);
  summary.textContent='共 '+selected.size+' 份 · '+total+' MB'
 };
 const buttons=clips.map(([name,mb,xml],i)=>{
  const button=B('',()=>{
   if(selected.has(i))selected.delete(i);else selected.add(i);
   update();paint()
  },'wide');
  function update(){
   const checked=selected.has(i);
   button.setAttribute('aria-pressed',String(checked));
   button.classList.toggle('solid',checked);
   button.textContent=(checked?'✓  ':'○  ')+name+'　'+mb+' MB'+(xml?' · XML':'')
  }
  update();return button
 });
 paint();
 modal('导入旧版录制',E('p','wide','仅演示文件选择和容量计算。来源文件会保留，同名 XML 一起复制。'),
   ...buttons,summary,B('取消',closeModal),submit);
 buttons[0].focus()
}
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
// Offline, deterministic rehearsal of the native receipt queue. The
// browser never looks at local files, clipboard contents or shared URLs.
function sharedDocumentDemo63(single=false){
 const key=current.key,items=single?
   [{name:'家庭节目单.xml.gz',guide:true}]:
   [{name:'HOME.m3u8',remote:true},{name:'无效节目单.xml',guide:true,error:true},{name:'家庭节目单.xml.gz',guide:true}];
 let turn=0,index=0;
 const totals={ok:0,skipped:0};
 const active=()=>present&&current.key===key;
 function finish(accepted){
  if(!active())return;
  turn++;closeModal();
  if(accepted)totals.ok++;else totals.skipped++;
  if(++index===items.length){
   say('本地演示 · 已导入 '+totals.ok+' 项，跳过 '+totals.skipped+' 项，原件保留');return
  }
  show()
 }
 function show(){
  if(!active())return;
  const item=items[index],ticket=++turn,title=item.guide?'导入节目单':'导入播放列表';
  const name=E('input','wide');name.value=item.name.split('.')[0];name.maxLength=120;
  name.setAttribute('aria-label',item.guide?'节目源名称':'播放列表名称');
  const file=E('p','wide',item.name+'  ·  '+(index+1)+' / '+items.length);
  const status=E('p','wide','Studio 示例 · 不读取或保存真实文件');
  status.setAttribute('role','status');
  const cancel=B('取消',()=>finish(false));
  const expire=B('模拟到期',()=>{
   if(!active()||ticket!==turn)return;
   ++turn;
   status.textContent='分享文件已过期，请重新分享';
   modal('分享文件',file,status,B('关闭',()=>finish(false),'solid'))
  });
  const work=()=>{
   if(!active()||ticket!==turn)return;
   const progress=E('progress','wide');progress.max=4;progress.value=0;
   progress.setAttribute('aria-label','读取文件');
   status.textContent='正在读取…';modal(title,file,progress,status,expire,cancel);
   function readChunk(){
    if(!active()||ticket!==turn||!progress.isConnected||!$('modal').open)return;
    if(progress.value<4){
     progress.value++;if(progress.value===4)status.textContent='正在处理…';
     setTimeout(readChunk,360);return
    }
    // Only a successfully parsed list can ask to replace a subscription.
    if(item.remote&&name.value.trim().toLowerCase()==='home'){
      modal('替换同名的播放列表？',E('p','wide','Home · 可导入 8 个频道。替换为本地文件后，将停止同步原订阅。'),
       B('取消',()=>finish(false)),B('确认替换',()=>{if(ticket===turn)finish(true)},'solid'));return
    }
    if(!item.error){finish(true);return}
    status.textContent='节目单更新失败，原数据已保留';
    modal(title,file,status,B('忽略',()=>finish(false)),B('重试',()=>{item.error=false;show()},'solid'))
   }
   setTimeout(readChunk,320)
  };
  const next=()=>{
   if(!name.value.trim()){status.textContent='名称需在 1 至 120 字内';name.focus();return}
   work()
  };
  name.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing){e.preventDefault();e.stopPropagation();next()}};
  modal(title,file,name,status,expire,cancel,B('导入',next,'solid'))
 }
 show()
}
function playbackLogSample63(index){
 const sample=frame.utilityFault63(index),body=E('p','wide','Studio · 日志示例\n\n'+sample.detail.split(' ').join('\n'));
 body.style.whiteSpace='pre-wrap';body.style.overflowWrap='anywhere';
 modal(sample.title,body,B('返回',closeModal,'solid'))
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
 if(id==='route.WebDavPage'&&a==='receiptDemo'){
  s.davReceipt=((s.davReceipt||0)+1)%3;
  refresh();return true
 }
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
 if(id==='route.WebSearch'&&a==='pasteRoom'){
  confirm('进入直播间','哔哩哔哩 · 30688 · Studio 使用示例链接，未读取剪贴板。',()=>previewTo('route.LivePlay'));
  return true
 }
 if(id==='route.Iptv'&&a==='fileGuide'){
  sharedDocumentDemo63(true);return true
 }
 if(current.id==='route.VersionPage'){
  const updateViews={source:'ui.system.download-source',release:'ui.system.release',history:'route.VersionHistory',
    package:'ui.system.download-source',updateFolder:'ui.system.download-dir'};
  if(updateViews[a]){previewTo(updateViews[a]);return true}
  if(a==='copy'||a==='external'){say('仅演示更新入口，保留本地剪贴板和浏览器。');return true}
 }
 const pages={settings:'route.RecordSettings',server:'ui.data.webdav-config',auto:'ui.data.auto',iptvMore:'ui.iptv.source-action',playlist:'ui.iptv.origin',guide:'ui.iptv.origin',selected:'ui.iptv.guide',popular:'ui.iptv.popular',headers:'ui.iptv.ua',location:'ui.record.directory',openDm:'ui.chat.look',style:'ui.chat.local-style',localHistory:'ui.chat.local-history',favorites:'route.Favorite',hot:'route.Popular',areas:'route.Areas',records:'route.RecordPage',expand:'route.LivePlay'};
 if(id==='route.RecordSettings'&&(a==='tasksMore'||a==='tasksLess')){
  const next=parseInt(v.tasks,10)+(a==='tasksMore'?1:-1);
  const selected=all.tasks.options.find(t=>parseInt(t,10)===next);
  if(selected){v.tasks=selected;refresh(next===10||next===1?'tasks':a)}
  return true
 }
 if(id==='route.RecordSettings'&&(a==='backoff'||a==='max')&&!v.poll&&!v.reconnect){
  refresh('reconnect');say('请先开启断线重连或开播检测');return true
 }
 let blocker=x?.needs,reason='';
 while(blocker){if(!v[blocker])reason=blocker;blocker=all[blocker]?.needs}
 if(reason){refresh(reason);say('先开启「'+all[reason].title+'」');return true}
 if(id==='route.Logs'&&(a==='fault0'||a==='fault1')){playbackLogSample63(i);return true}
 if(a==='oldClips'){previewOldClips63();return true}
 if(x?.kind==='toggle'){v[a]=!v[a];refresh()}
 else if(x?.kind==='pick'){
  const record=id==='route.RecordSettings';
  const options=record&&a!=='recQuality'?[...x.options].sort((u,w)=>(parseInt(u,10)||0)-(parseInt(w,10)||0)):x.options;
  menu(frame.uiText63(x.title),options.map(t=>[record?frame.recordValue63(a,t):t,
   ()=>{v[a]=t;refresh()},v[a]===t?'solid':'']))
 }
 else if(x?.kind==='edit')write(x.title,v[a]||x.detail,t=>{v[a]=t;refresh()});
 else if(a.startsWith('tab')||a.startsWith('filter')){s[a.startsWith('tab')?'tab':'filter']=i;refresh(a,true)}
 else if(a.startsWith('task-')){
  const status=s.done[i]??i%6;
  const detail=()=>info('任务详情',frame.show?frame.show(i)[2]+' · '+target.closest('.uJob').innerText:target.closest('.uJob').innerText);
  const redo=()=>{s.done[i]=1;refresh('filter'+s.filter);say('已在预览中重新开始录制')};
  const remove=()=>confirm('移出列表','不会删除已经保存的文件。',()=>{s.removed.add(i);refresh('tab'+s.tab)});
  if(a==='task-text3'||a==='task-text5'){
   const xml=a==='task-text3';
   info(xml?'导出弹幕 XML':'导出旧版弹幕 JSONL',
     (xml?'同一场录制的原片和 MP4 共用弹幕文件。':'保留旧版文件的原始内容。')+
     '文件含昵称和消息内容。此为本地示例，未访问录制目录。')
  }
  else if(a==='task-retry3'&&!s.exportStep&&(s.tab===1||s.done[3]==null)){
   if(s.exportClock){
    info('原片已保留','模拟 TS 的音轨与画面时间互不重叠。请在任务菜单恢复同步后再试。');return true
   }
   if(s.exportMissingAudio){
   info('原片已保留','模拟恢复的 MP4 只有画面。先在任务菜单中切换到双轨输出，再重试转封装。');
   return true
  }
  if(s.exportConflict){
    info('同名 MP4 已存在','原片和现有 MP4 都已保留。可在这张卡片的任务菜单中模拟移走同名文件，再重试转封装。');
    return true
   }
   // A local state transition only. Never start an encoder in Studio.
   const step=stage=>{
    if(utilitySessions.get(key)!==s)return;
    s.exportStep=stage;
    if(present&&current.key===key){
     const active=iframeDoc.activeElement?.closest?.('[data-utility]')?.dataset.utility;
     const changedGroup=!s.tab&&(s.filter===4||stage===3&&s.filter===5);
     const follow=active==='task-retry3'||active==='task-detail3'||active==='task-op3';
     if(changedGroup&&follow)s.filter=0;
     refresh(follow?(s.tab?'task-op3':'task-detail3'):active||'')
    }
    if(stage<3)setTimeout(()=>step(stage+1),750)
   };
   step(1)
  }
  else if(a.startsWith('task-more')){
   const entries=[['查看详情',detail]];
   if(a==='task-more3'&&!s.exportStep&&(s.tab===1||s.done[3]==null)){
    if(!s.tab)entries.push(['开始录制',redo]);
    entries.push([s.exportConflict?'模拟移走同名 MP4':'模拟同名 MP4 冲突',()=>{
     if(s.exportStep)return;
     s.exportConflict=!s.exportConflict;s.exportMissingAudio=false;s.exportClock=false;
     refresh('task-retry3')
    }],[s.exportMissingAudio?'模拟恢复双轨输出':'模拟重启后 MP4 缺少音轨',()=>{
    if(s.exportStep)return;
    s.exportMissingAudio=!s.exportMissingAudio;s.exportConflict=false;s.exportClock=false;
    refresh('task-retry3')
   }],[s.exportClock?'模拟恢复音画同步':'模拟 TS 音画时间不匹配',()=>{
    if(s.exportStep)return;
    s.exportClock=!s.exportClock;s.exportConflict=false;s.exportMissingAudio=false;
    refresh('task-retry3')
   }])
   }
   if(!s.tab&&!(i===3&&s.done[3]==null&&[1,2].includes(s.exportStep)))entries.push(['移出列表',remove]);
   menu('任务菜单',entries)
  }
  else if(a.startsWith('task-detail'))detail();
  else if(s.tab)previewTo('ui.record.player');
  else if(status===0||status===6)redo();
  else if([1,2].includes(status))confirm(status===1?'停止录制':'取消等待','只更改本次预览中的任务。',()=>{s.done[i]=status===1?3:6;
    if(status===2){s.filter=0;say('开播自动录制已关闭，任务保留')}
    refresh('filter'+s.filter)});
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
