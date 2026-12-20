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
  if(s.marked){s.marked.clear();const summary=app.querySelector('.pastSelected .cut');if(summary)summary.textContent='已选 0 个'}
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
function pastBack63(){
 const s=pastSessions.get(current?.key);
 if(!s||!iframeDoc.querySelector('.past63'))return false;
 if(s.marked)s.marked=null;
 else if(current.id!=='route.History'&&s.query)s.query='';
 else if(s.roomOnly!=null)s.roomOnly=null;
 else if(s.days)s.days=null;
 else if(s.fixedRoom!=null){
  Object.assign(s,s.beforeRoom);delete s.fixedRoom;delete s.beforeRoom
 }else if(s.filter){s.filter=false;s.query=''}
 else return false;
 paintPast(s,true);return true
}
function pastAction(n){
 if(!n.closest('.past63'))return false;
 const s=pastSessions.get(current.key);if(!s)return false;
 const journal=current.id!=='route.History';
 const draw=(reset=false)=>paintPast(s,reset);
 const action=(label,fn)=>B(label,()=>{closeModal();fn()},'wide');
 const events=()=>frame.journalSample63(s);
 const picked=()=>events().filter(e=>!s.marked||s.marked.has(e.id));
 const wholeScope=()=>frame.journalSample63({...s,query:'',kind:0,period:5,roomOnly:null,days:null,oldest:false});
 const counts=(title,list)=>{
  const sites=new Map();
  for(const e of list)sites.set(e.site,(sites.get(e.site)||0)+1);
  const other=journal?' · '+new Set(list.map(e=>e.i)).size+' 个房间 · 开始 '+list.filter(e=>!e.end).length+' 条 · 停止 '+list.filter(e=>e.end).length+' 条':'';
  modal(title,E('p','',list.length+' 条 · '+sites.size+' 个来源'+other),...[...sites].sort((a,b)=>b[1]-a[1]).map(([name,num])=>E('p','',name+'　'+num+' 条　'+Math.round(num*100/list.length)+'%')),B('关闭',closeModal))
 };
 const exported=items=>{
  if(!items.length){say('没有可导出的事件');return}
  const fields=['主播名','最近保存的标题','房间号','公开抖音号'],keys=['name','title','number','handle'];
  const names=['name','title','roomId','douyinId'],keep=new Set();
  let plain=true;
  const show=()=>{
   const aliases=new Map();
   const data=items.map(e=>{
    if(!aliases.has(e.i))aliases.set(e.i,aliases.size+1);
    const projected=Object.fromEntries(keys.flatMap((k,j)=>keep.has(k)&&e[k]&&(!e.video||j===0)?[[names[j],e[k]]]:[]));
    if(!plain)return {at:new Date(e.local).toISOString(),kind:e.end?'stopped':'started',platform:e.source,
      ...(e.end?{reason:'closed'}:{}),...projected};
    return [e.local.replace('T',' '),e.site,'直播间 #'+aliases.get(e.i),e.end?'停止观看':'开始观看',
     ...(e.end?['离开或切换了观看画面']:[]),...names.flatMap((k,j)=>projected[k]?[fields[j]+' '+projected[k]]:[])].join(' · ')
   });
   const text=plain?data.join('\n'):JSON.stringify({version:1,events:data},null,2);
   modal('导出本地观看记录 · '+items.length,E('p','',keep.size?'已选择可识别房间的信息。示例仅预览，不写文件。':
      (plain?'房间序号仅在本文件内有效。':'仅包含时间、平台、事件及原因。')),
    ...[true,false].map(mode=>B(mode?'TXT':'JSON',()=>{plain=mode;closeModal();show()},mode===plain?'solid':'')),
    ...fields.flatMap((label,j)=>items.some(e=>e[keys[j]]&&(!e.video||j===0))?[B((keep.has(keys[j])?'☑ ':'☐ ')+label,()=>{
      if(keep.has(keys[j]))keep.delete(keys[j]);else keep.add(keys[j]);closeModal();show()
    },'wide')]:[]),E('pre','readRelease',text),B('关闭',closeModal))
  };
  show()
 };
 if(n.matches('.pastStats')){
  if(journal)counts(s.marked?.size?'已选事件统计':'本地观看统计',s.marked?.size?picked():events());
  else counts('观看历史统计',qa('.pastRoom',iframeDoc).map(x=>({site:x.querySelector('.pastSource').textContent})));
  return true
 }
 if(n.matches('.logSearch')){
  const input=E('input');input.value=s.query;input.placeholder='主播、标题、平台、房间号或时间';
  modal('查找本地事件',input,B('取消',closeModal),action('查找',()=>{s.query=input.value.trim().slice(0,128);s.marked?.clear();draw(true)}));
  input.focus();return true
 }
 if(n.matches('.logReset')){
  s.period=5;s.days=null;s.roomOnly=null;s.kind=0;s.query='';s.marked=null;draw(true);return true
 }
 if(n.matches('.logEveryRoom')){s.roomOnly=null;s.marked?.clear();draw(true);return true}
 if(n.matches('.logClear')){s.query='';s.marked?.clear();draw(true);return true}
 if(n.matches('.logExport')){exported(picked());return true}
 if(n.matches('.logAll,.logInvert')&&s.marked){
  const all=events().map(e=>e.id);
  if(n.matches('.logInvert'))s.marked=new Set(all.filter(id=>!s.marked.has(id)));
  else s.marked=s.marked.size===all.length?new Set():new Set(all);
  draw();return true
 }
 if(n.matches('.pastRemove,.logDelete')){
  if(!s.marked?.size){say('请先选择记录');return true}
  modal(journal?'删除选中事件？':'移除选中历史？',E('p','',s.marked.size+' 条 · '+(journal?'观看历史会保留。':'本地事件和关注会保留。')),B('取消',closeModal),action('确认移除',()=>{
   if(journal)for(const id of s.marked)s.removed.add(id);
   else s.entries=s.entries.filter(i=>!s.marked.has(i));
   s.marked=null;draw(true)
  }));return true
 }
 if(n.matches('.logEvent')){
  const event=events().find(e=>e.id===Number(n.dataset.log));if(!event)return true;
  if(s.marked){
   if(s.marked.has(event.id))s.marked.delete(event.id);else s.marked.add(event.id);
   draw();return true
  }
  if(event.video){
   modal(event.end?'本地停止观看':'本地开始观看',E('p','',event.stamp+' · '+event.site+' · '+event.name),
    E('p','',event.title),B('关闭',closeModal),
    action('仅看此视频',()=>{s.roomOnly=event.i;s.marked=null;draw(true)}),
    action('继续观看',()=>{
     s.videoMarks??={};
     const entry=s.videoMarks[event.i]??={video:true,multi:false,marks:{0:18},scene:0,
       name:event.title,seconds:90,shelf:event.site};
     pendingArchive={entry,site:event.video,cover:event.i};
     previewTo('route.ArchivePlayer')
    }));
   return true
  }
  modal(event.end?'本地停止观看':'本地开始观看',E('p','',event.stamp+' · '+event.site+' · '+event.name),
   E('p','',event.title+' · 房间号 '+event.number+(event.handle?' · 抖音号 '+event.handle:'')),
   B('关闭',closeModal),...(s.fixedRoom!=null?[]:[
    action('仅看此房间',()=>{s.roomOnly=event.i;s.marked=null;draw(true)}),
    action('本房间观看日志',()=>{
     const {query,kind,period,roomOnly,days,oldest}=s;
     s.beforeRoom={query,kind,period,roomOnly,days,oldest};
     Object.assign(s,{fixedRoom:event.i,query:'',kind:0,period:0,roomOnly:null,days:null,oldest:false,marked:null});
     draw(true)
    }),
    action('重新打开房间',()=>{demoRoom.name=event.name;previewTo('route.LivePlay')})
   ]),action('关注',()=>say('已模拟关注该房间')));
  return true
 }
 const clear=()=>modal(s.fixedRoom!=null?'清空「'+frame.show(s.fixedRoom)[2]+'」的本地事件？':journal?'清空本地观看记录？':'清空历史记录？',E('p','',journal?'最近看过的房间会保留。':'本地观看事件会保留。'),B('取消',closeModal),action('确定清空',()=>{
  if(journal){
   if(s.fixedRoom==null)s.wiped=true;
   else for(const event of wholeScope())s.removed.add(event.id);
   s.marked=null;s.roomOnly=null
  }
  else {s.entries=[];s.marked=null;s.filter=false;s.query=''}
  draw(true)
 }));
 if(n.matches('.back'))return pastBack63();
 if(n.matches('.pastNav .tab')){
  if(n.matches('.on'))return true;
  const to=journal?'route.History':'route.WatchJournal';
  s.marked=null;
  if(trail.length&&lookup(trail.at(-1).key)?.id===to)backPreview();else previewTo(to);
  return true
 }else if(n.matches('.pastRetry')){s.stage='main'}
 else if(n.matches('.pastDiscover')){previewTo('route.Popular');return true}
 else if(n.matches('.pastFilter,.pastReset')){
  if(n.matches('.pastFilter'))s.filter=!s.filter;
  s.marked?.clear();s.query='';draw(true);iframeDoc.querySelector('.pastQuery')?.focus();return true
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
   modal(s.fixedRoom==null?'本地观看记录':'本房间观看日志',action(s.fixedRoom==null?'导出全部本地记录':'导出全部记录',()=>exported(wholeScope())),...(wholeScope().length?[action('清空本地记录',clear)]:[]))
  }else modal('历史记录',action('刷新',()=>{if(['loading','error'].includes(s.stage))s.stage='main';draw(true)}),
   action('记录上限',()=>modal('记录上限',...[20,50,100,200].map(i=>action(i+' 条',()=>{s.limit=i;draw()})))),
   ...(s.stage==='main'&&s.entries.length?[action('清空历史记录',clear)]:[]));
  return true
 }else if(n.closest('.pastEnabled'))s.log=!s.log;
 else if(n.closest('.pastStarts'))s.start=!s.start;
 else if(n.closest('.pastStops'))s.stop=!s.stop;
 else if(n.matches('.journalDate .opt,.journalType .opt')){
  const index=[...n.parentNode.children].indexOf(n),date=!!n.closest('.journalDate');
  if(date&&index===6){
   const first=frame.journalDay63(366),last=frame.journalDay63(0);
   const fields=['开始日期','结束日期'].map((name,i)=>{
    const input=E('input');input.type='date';input.setAttribute('aria-label',name);
    input.min=first;input.max=last;input.value=s.days?.[i]||frame.journalDay63(i?0:6);return input
   });
   const hint=E('p','');
   modal('自定义日期范围',E('p','','开始日期'),fields[0],E('p','','结束日期'),fields[1],hint,
     B('取消',closeModal),B('确定',()=>{
      const [start,end]=fields.map(x=>x.value);
      if(!start||!end||start<first||end>last||start>end){hint.textContent='请检查起止日期';return}
      closeModal();s.days=[start,end];s.marked?.clear();draw(true)
     },'solid'));
   return true
  }
  s.marked?.clear();if(date)s.days=null;s[date?'period':'kind']=index
 }else return false;
 draw();return true
}

function collectionStatsPreview(n){
 if(!n.matches('.collectTotals'))return false;
 const onFollow=n.matches('.followTotals'),onSearch=n.matches('.findTotals');
 const state=onFollow?followSession:onSearch?findSessions.get(current.key):exploreStates.get(current.key);
 if(!state)return false;
 const stats=(scope='筛选结果')=>{
  const list=onFollow?frame.followCountRows(state,scope):onSearch?
     frame.findSamples(state).map(i=>frame.snapshotPlatform(frame.findPlatform(state,i))):
     qa('[data-show]',iframeDoc).map(()=>frame.snapshotPlatform(state.site));
  const groups=new Map();
  for(const x of list)groups.set(x,(groups.get(x)||0)+1);
  const unit=onSearch&&state.people?' 位':' 间';
  const details=[];
  if(!onFollow&&!onSearch){
   const explanation=frame.directoryNotice63(state.site,current.id==='route.AreaRooms',true);
   if(explanation)details.push(E('p','',explanation))
  }
  for(const [name,count] of [...groups.entries()].sort((a,b)=>b[1]-a[1])){
   const line=E('div',''),meter=E('progress');
   meter.max=list.length;meter.value=count;meter.style.width='100%';meter.setAttribute('aria-label',name+'占比');
   line.append(E('p','',name+'　'+count+unit+'　'+Math.round(count*100/list.length)+'%'),meter);
   details.push(line)
  }
  const actions=onFollow?['筛选结果','全部状态','全部关注'].map(x=>B(x,()=>{closeModal();stats(x)},x===scope?'solid':'')):[];
  modal(onFollow?'关注统计':onSearch?'搜索结果统计':'已加载的直播间',...actions,
   E('p','',list.length+unit+' · '+groups.size+' 个来源'),...details,B('关闭',closeModal))
 };
 stats();return true
}
