// State is scoped to the current Studio walkthrough. Native features are host intents.
// In-memory sample plans only. Never register an alarm or open a real room.
function scheduleDemo63(tv=false){
 const key=tv?'tvPlans':'samplePlans';
 if(demoRoom[key])return demoRoom[key];
 const items=[
  {name:'山野阿澈',clock:'19:30',enabled:true},
  {name:'耳朵电台',clock:'21:00',enabled:true}
 ];
 return demoRoom[key]={items,current:items[0],editing:false,countdown:false,serial:0}
}
function clockCaption63(item){
 return item.minutes?'倒计时 '+item.minutes+' 分钟':'每天 '+item.clock
}
function saveSample63(model,raw,delay){
 const old=model.editing?model.current:null;
 if(old&&!model.items.includes(old)){say('该示例计划已删除。');return false}
 const name=model.current?.name||'山野阿澈';
 let clock='',minutes=0;
 if(delay){
  if(!/^\d+$/.test(raw)||+raw<1||+raw>525600){say('请输入 1 至 525600 分钟');return false}
  minutes=Number(raw)
 }else{
  const match=/^([01]?\d|2[0-3]):?([0-5]\d)$/.exec(raw.replace(/[：∶]/g,':'));
  if(!match){say('时间应在 00:00 至 23:59 之间');return false}
  clock=match[1].padStart(2,'0')+':'+match[2]
 }
 const same=!delay&&model.items.find(x=>x!==old&&x.clock===clock&&x.name===name);
 if(same&&old){say('同一房间已有这个时间的计划，请选择其他时间。');return false}
 const plan=old||same||{name,enabled:true};
 if(!old&&!same)model.items.push(plan);
 if(same)same.enabled=true;
 Object.assign(plan,{clock,minutes});
 model.current=plan;model.editing=false;model.serial++;
 return true
}
function enterAppointment63(s){
 const i=s.p.seq;
 if(s.kind!=='shelves'||![47,62,63,64,65].includes(i))return;
 const model=scheduleDemo63(),item=model.current;
 if(i===47)s.planRows=model.items.map(row=>[row.name,clockCaption63(row),row.enabled]);
 if(i===64&&s.planVersion!==model.serial){
  const timed=model.editing&&item;
  s.tab=model.countdown?1:0;
  const hm=(timed&&item.clock||'20:00').split(':');
  Object.assign(s.fields,{'时':hm[0],'分':hm[1],'倒计时（分钟）':String(timed&&item.minutes||s.p.options[2])});
  s.planVersion=model.serial
 }
 if(i===65){
  s.p={...s.p,title:item?clockCaption63(item)+(item.enabled?' · 运行中':' · 已暂停'):'已取消定时',
   options:item?['修改时间',item.enabled?'暂停任务':'启用任务','取消定时']:['添加直播间'],
   note:item?item.name:'仅取消了选中的示例计划。'}
 }
 if(i===62&&item)s.p={...s.p,title:'取消'+clockCaption63(item)+'的定时打开？',note:item.name+' · 只取消当前计划，其他时段保留。'}
 if(i===63)s.index=model.countdown?1:0;
 s.planReady=true
}
function appointmentAction63(s,act,j,word,go,paint){
 const i=s.p.seq;
 if(s.kind!=='shelves'||![47,62,63,64,65].includes(i))return false;
 const model=scheduleDemo63(),item=model.current;
 if(i===47&&act==='scheduleRow'){
  model.current=model.items[j];go('ui.home.appointment');return true
 }
 if((i===47&&!s.tab||i===65)&&word==='添加直播间'){
  model.editing=false;model.countdown=false;model.serial++;
  go('ui.home.appointment-type');return true
 }
 if(i===63&&act==='one'){
  model.countdown=j===1;model.serial++;go('ui.home.appointment-time');return true
 }
 if(i===64&&act==='save'){
  const raw=s.tab?String(s.fields['倒计时（分钟）']??'').trim():(s.fields['时']+':'+s.fields['分']);
  if(saveSample63(model,raw,!!s.tab)){
   go('ui.home.appointment');say('已保存本次预览的计划，不会触发实际播放。')
  }
  return true
 }
 if(i===65&&item){
  if(word==='修改时间'){
   model.editing=true;model.countdown=!!item.minutes;model.serial++;
   go('ui.home.appointment-type');return true
  }
  if(word==='暂停任务'||word==='启用任务'){
   item.enabled=!item.enabled;enterAppointment63(s);paint();return true
  }
  if(word==='取消定时'){go('ui.home.appointment-remove');return true}
 }
 if(i===62&&act==='save'){
  model.items=model.items.filter(row=>row!==item);model.current=null;
  model.editing=false;go('ui.home.presets');say('已取消选中的示例计划。');return true
 }
 return false
}

const sceneSessions=new Map();
function refreshModel63(s,prior){
 if(s.kind!=='shelves'||s.p.seq<5||s.p.seq>14)return;
 const model=demoRoom.refreshModel??={current:1,serial:1,
  items:[{key:1,name:'晚间刷新',scope:'按标签',count:8,status:'上次刷新中断',mode:2,value:'30',date:'2026-12-16',time:'19:30'}]};
 s.refreshModel=model;
 if(!model.views){
  model.viewKey=1;model.viewSerial=2;
  model.views=[{key:1,name:'户外旅行',query:'旅行',enabled:true},{key:2,name:'音乐',query:'音乐',enabled:true}]
 }
 if(s.p.seq===11&&(!prior||model.nextView)){
  s.fields={};s.viewDraft=model.nextView??{...model.views.find(o=>o.key===model.viewKey)};
  if(!s.viewDraft.name)s.viewDraft={key:0,name:'',query:'',enabled:true};
  model.nextView=null
 }
 if(s.p.seq===12){
  if(!prior||model.edit){
   s.refreshDraft=model.edit??{...model.items.find(o=>o.key===model.current)};
   if(!s.refreshDraft.name)s.refreshDraft=refreshDraft63();
   s.fields={};model.edit=null
  }
  model.detail=s.refreshDraft
 }
 if(model.picking&&model.detail){
  const draft=model.detail;
  if(s.p.seq===13)[s.year,s.month,s.day]=draft.date.split('-').map(Number);
  if(s.p.seq===14)[s.fields['时'],s.fields['分']]=draft.time.split(':')
 }
}
function refreshDraft63(){
 const now=new Date();now.setDate(now.getDate()+1);
 const date=[now.getFullYear(),now.getMonth()+1,now.getDate()].map(k=>String(k).padStart(2,'0')).join('-');
 return {key:0,name:'新建刷新计划',scope:'当前页',count:6,mode:2,value:'30',date,time:'19:30'}
}
function refreshAction63(s,act,j,word,go,close,paint,edit,pending){
 const model=s.refreshModel;if(!model)return false;
 const idx=s.p.seq,selected=model.items.find(x=>x.key===model.current);
 const tx=frame.uiText63, draft=model.detail;
 const open=()=>go('ui.home.refresh-job-editor');
 const move=where=>{model.picking=true;go('ui.home.refresh-'+where)};
 if(act==='back'){
  if(idx===12){model.picking=false;model.detail=null}
  if([9,13,14].includes(idx))model.picking=false;
  return false
 }
 if(model.picking&&draft){
  if(idx===9&&act==='one'){
   if(j===4){go('ui.home.refresh-tag');return true}
   draft.scope=s.p.options[j].split('=')[0];draft.count=[6,12,24,4,8,8][j];
   model.picking=false;close();return true
  }
  if(idx===10&&act==='save'){
   if(!s.picked.size){say('请选择至少一个标签');return true}
   draft.scope=[...s.picked].map(k=>s.p.options[k].split('=')[0]).join(' · ');
   draft.count=Math.min(24,[...s.picked].reduce((sum,k)=>sum+[8,6,5,4,3][k],0));
   model.picking=false;close();return true
  }
  if([13,14].includes(idx)&&act==='save'){
   if(idx===13)draft.date=[s.year,s.month,s.day].map(n=>String(n).padStart(2,'0')).join('-');
   else draft.time=(s.fields['时']??'19')+':'+(s.fields['分']??'30');
   model.picking=false;close();return true
  }
 }
 if(act.startsWith('view')){
  const view=model.views.find(o=>o.key===model.viewKey);
  if(act==='viewOpen'){
   model.viewKey=j;go('ui.home.refresh-view')
  }else if(act==='viewAdd'||act==='viewEdit'){
   model.nextView=act==='viewEdit'&&view?{...view}:{key:0,name:'',query:'',enabled:true};
   go('ui.home.refresh-view-editor')
  }else if(act==='viewSave'&&s.viewDraft){
   const name=(s.fields['分类名称']??s.viewDraft.name).trim();
   const query=(s.fields['匹配关键词']??s.viewDraft.query).trim();
   if(!name||!query||Array.from(name).length>60||model.views.some(o=>o.name===name&&o.key!==s.viewDraft.key)){
    say('请填写关键词和不重复的分类名称');return true
   }
   const saved={...s.viewDraft,name,query,key:s.viewDraft.key||++model.viewSerial};
   if(s.viewDraft.key)model.views=model.views.map(o=>o.key===saved.key?saved:o);
   else model.views.push(saved);
   model.viewKey=saved.key;close();say(tx('已保存'))
  }else if(view&&act==='viewOnce')say(tx('已刷新')+' · '+view.query+' · 本地示例');
  else if(view&&act==='viewToggle'){view.enabled=!view.enabled;paint()}
  else if(view&&act==='viewSchedule'){
   model.edit={...refreshDraft63(),name:view.name,scope:view.query};
   go('ui.home.refresh-job-editor')
  }else if(view&&act==='viewDelete'){
   pending('删除此分类页？','已建计划保留原范围。',()=>{
    model.views=model.views.filter(o=>o.key!==view.key);close()
   })
  }
  return true
 }
 if(act==='jobOpen'){model.current=j;go('ui.home.refresh-job');return true}
 if(act==='jobAdd'){model.edit=refreshDraft63();open();return true}
 if(idx===7&&selected){
  if(act==='jobOnce'){
   selected.last=tx('已更新 {count} 个房间').replace('{count}',selected.count);paint();
   say(selected.last+' · 本地示例');return true
  }
  if(act==='jobEdit'||act==='jobTime'){model.edit={...selected};open();return true}
  if(act==='jobToggle'){
   if(selected.status!=='已启用'&&selected.mode===1&&Date.parse(selected.date+'T'+selected.time)<=Date.now()){
    model.edit={...selected};open();say(tx('请选择将来的时间'));return true
   }
   selected.status=selected.status==='已启用'?'已暂停':'已启用';paint();return true
  }
  if(act==='jobDelete'){go('ui.home.refresh-delete');return true}
 }
 if(idx===8&&act==='jobSave'){
  model.items=model.items.filter(x=>x.key!==model.current);close();say(tx('已保存'));return true
 }
 if(idx!==12||!draft)return false;
 if(act==='jobScope'){move('range');return true}
 if(act==='jobDate'){move('date');return true}
 if(act==='jobClock'){move('time');return true}
 if(act==='jobMode'){
  draft.mode=j;if(j===2&&(+draft.value<5||+draft.value>10080))draft.value='30';paint();return true
 }
 if(act==='jobDelay'){
  const min=draft.mode===2?5:1,max=draft.mode===2?10080:604800;
  edit(word+' · '+min+' – '+max,draft.value,x=>/^\d+$/.test(x)&&+x>=min&&+x<=max,x=>draft.value=x);return true
 }
 if(act==='jobSave'){
  const name=(s.fields[tx('刷新计划名称')]??draft.name).trim();
  if(!name||Array.from(name).length>60){say('名称为 1 至 60 个字符');return true}
  if(draft.mode===1&&!(Date.parse(draft.date+'T'+draft.time)>Date.now())){say(tx('请选择将来的时间'));return true}
  const updated={...draft,name,key:draft.key||++model.serial,status:'已启用',last:''};
  if(draft.key)model.items=model.items.map(x=>x.key===draft.key?updated:x);
  else model.items.push(updated);
  model.current=updated.key;model.detail=null;model.picking=false;
  close();say(tx('已保存')+' · 本地示例');return true
 }
 return false
}
function enterScene63(){
 if(!present||!iframeDoc.querySelector('.studio63'))return;
 const prior=sceneSessions.get(current.key);
 let s=prior||frame.sessionFor63();
 if(!s)return;
 if(s.kind==='tools'&&s.p.seq===119){
  // This screen can also be opened directly. Never reuse a different
  // walkthrough's selected sections when the confirmation is revisited.
  const priorStep=trail.at(-1);
  const source=priorStep?.to===current.key?sceneSessions.get(priorStep.key):null;
  s.restoreSummary=source?.kind==='tools'&&source.p.seq===134&&source.tab===1&&!source.onlyTv
   ?[...source.picked].sort((a,b)=>a-b).map(i=>source.p.options[i].split('=')[0]):null
 }
 if(s.kind==='tools'&&s.p.seq===45&&Number.isInteger(demoRoom.desktopChoice)){
  s.index=demoRoom.desktopChoice;s.closePreferences=true
 }
 if(s.kind==='shelves'&&s.p.seq===84&&demoRoom.areaSource){
  s.areaSource=demoRoom.areaSource;
  s.exampleAreas=frame.tvState63('ui.tv.areas@main').page.areaPanel.examples[s.areaSource];
  s.areaHeading=true
 }
 if(s.kind==='shelves'&&s.p.seq===61){
  const ref=trail.findLast(x=>sceneSessions.get(x.key)?.p?.layout==='fallbackOrder');
  const platform=ref&&sceneSessions.get(ref.key).sourceSite;
  if(platform){
   const entries=frame.tvState63('ui.tv.areas@main').page.areaPanel.examples[platform];
   s.p={...s.p,title:platform+' · 选择分区',options:entries||s.p.options};s.areaHeading=true
  }
 }
 if(s.kind==='shelves'&&s.p.seq===88&&demoRoom.areaDraft){
  const {name,code}=demoRoom.areaDraft;
  s.p={...s.p,title:'关注「'+name+'」分区？',note:'抖音 · '+code+'。确认后添加到本次预览的关注分区。'};
  s.areaHeading=true
 }
 if(!prior){
  sceneSessions.set(current.key,s);
  if(s.kind==='shelves'){
   s.fast=!!demoRoom.shelfDuration;
   if(s.p.seq===56&&demoRoom.livePolicy){
    const policy=demoRoom.livePolicy;
    s.policyReverse=policy.reverse;s.policyTag=policy.tag;
    s.fields['优先关键词']=policy.keyword;s.fields['连续打开间隔（秒）']=policy.seconds;
   }
   if(s.p.seq===57){s.steps=[...(demoRoom.fallbackSteps??s.p.steps)]}
   if(s.p.seq===53)s.picked=new Set([0,1]);
   if(s.p.seq===23){s.flags['显示已播时长']=s.fast;s.fields.scroll=demoRoom.shelfScroll||'不滚动'}
   if(s.p.seq===108&&demoRoom.clipSkipped)s.banner=false;
   if([97,98,106,108].includes(s.p.seq)&&demoRoom.shelfQuery)s.fields['搜索']=demoRoom.shelfQuery;
  }
 }
 if(demoRoom.recordingVisit){
  const source=demoRoom.recordingVisit;
  if(s.kind==='tools'&&s.p.seq===200&&trail.at(-1)?.key===source.from){
   s.recordChoices=source.files;s.recordStarts=source.starts;s.page=source.position-1;s.off=false;s.clipOptions=false;s.recordVisit=true
  }
  delete demoRoom.recordingVisit
 }
 if(demoRoom.biliMetrics){
  if(s.kind==='theater'&&s.p.seq===32&&trail.at(-1)?.key===demoRoom.biliMetrics.key){
   s.biliMetrics=demoRoom.biliMetrics;s.decoderSample='bilibili';s.metricEvents=false
  }
  delete demoRoom.biliMetrics
 }
 if(demoRoom.ccMetrics){
  if(s.kind==='theater'&&s.p.seq===32&&trail.at(-1)?.key===demoRoom.ccMetrics.key){
   s.ccMetrics=demoRoom.ccMetrics;s.decoderSample='cc';s.metricEvents=false
  }
  delete demoRoom.ccMetrics
 }
 if(demoRoom.redMetrics){
  if(s.kind==='theater'&&s.p.seq===32&&trail.at(-1)?.key===demoRoom.redMetrics){
   s.decoderSample='lost';s.metricEvents=false
  }
  delete demoRoom.redMetrics
 }
 if(s.kind==='shelves')s.noticeRule=demoRoom.noticeRule||'all';
 enterAppointment63(s);
 refreshModel63(s,prior);
 if(prior||s.restoreSummary||s.recordVisit||s.closePreferences||s.refreshModel||s.decoderSample||s.p.seq===56||s.noticeRule==='one'||s.p.seq===36||s.planReady||s.areaHeading||s.steps||s.p.seq===53||s.fast||s.fields.scroll||!s.banner||s.fields['搜索'])paintScene63(s);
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
// Simulate an app restart with an already watched channel. All events
// belong to this preview only. Nothing opens a room or sets a real timer.
function bindLiveScheduleSample63(el,s){
 const doc=el.ownerDocument,box=doc.createElement('details'),caption=doc.createElement('summary');
 box.className='t63RecorderSample';box.open=!!s.watchSampleOpen;
 box.ontoggle=()=>{if(box.isConnected)s.watchSampleOpen=box.open};
 caption.textContent='Studio · 预演开播顺序';box.append(caption);
 const state=doc.createElement('div'),order=doc.createElement('div');
 state.setAttribute('role','status');box.append(state,order);
 const scenarios=[
  ['replay','正在回放','山野阿澈正在回放，保留监控，不插播。'],
  ['offline','确认下播后重启','只恢复下播记录。尚无新的开播确认，暂不打开。'],
  ['brief','短时重连','30 秒后恢复，沿用上次观看记录。'],
  ['same','同一场次','原场次编号已打开过，不重复插播。'],
  ['fresh','确认重新开播','下播超过两分钟，重新确认已开播。三间同批等待。']
 ];
 function render(){
  const mode=s.watchExample||'replay';
  const tag=s.policyTag??'户外旅行';
  const field=k=>el.querySelector('[data-sfield="'+k+'"]')?.value??s.fields[k]??'';
  const keyword=field('优先关键词').trim().toLowerCase();
  const hold=field('连续打开间隔（秒）').trim();
  const rooms=[['星海','音乐','深夜弹唱'],['小北','户外旅行','山间散步']];
  if(mode==='fresh')rooms.push(['山野阿澈','户外旅行','海边日落']);
  const score=item=>(tag&&item[1]===tag?2:0)+(keyword&&(item[0]+' '+item[2]).toLowerCase().includes(keyword)?1:0);
  if(s.policyReverse)rooms.reverse();
  rooms.sort((x,y)=>score(y)-score(x));
  state.textContent=scenarios.find(([id])=>id===mode)[2];
  order.textContent='可插播顺序 · '+rooms.map(r=>r[0]+'（'+r[2]+'）').join(' → ')+
   (/^[0-9]+$/.test(hold)&&+hold<=3600?' · 间隔 '+Number(hold)+' 秒':'');
  for(const button of box.querySelectorAll('button'))button.setAttribute('aria-pressed',String(button.dataset.sample===mode))
 }
 for(const [id,title] of scenarios){
  const button=doc.createElement('button');button.type='button';button.className='s63btn';
  button.dataset.sample=id;button.textContent=title;
  button.onclick=e=>{e.stopPropagation();s.watchExample=id;render()};box.append(button)
 }
 box.onclick=e=>e.stopPropagation();
 el.append(box);el.addEventListener('input',render);render()
}
function bindScene63(s){
 const el=iframeDoc.querySelector('.studio63');
 if(!el||el.dataset.bound)return;
 el.dataset.bound='yes';
 if(s.kind==='theater')return bindTheater63(el,s);
 if(s.kind==='tools')bindTools63(el,s);
 if(s.kind==='shelves'&&s.p.seq===56)bindLiveScheduleSample63(el,s);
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
  if(s.kind==='shelves'&&s.p.seq===56){
   if(f.dataset.sfield==='优先关键词')f.maxLength=100;
   if(f.dataset.sfield==='连续打开间隔（秒）')f.inputMode='numeric'
  }
  if(f.dataset.sfield.startsWith('标签名'))f.maxLength=15;
  if(f.dataset.sfield.startsWith('备注'))f.maxLength=f.dataset.sfield==='备注内容'?2048:40;
  f.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing&&f.dataset.sfield==='搜索'){e.preventDefault();el.querySelector('[data-sc="search"]').click()}}
 }
}
function previewGroupRotation63(television){
 const source=current.key;
 const text=key=>frame.uiText63(key);
 const draft=demoRoom.relatedRotation??{seconds:60,random:false};
 const order=E('div'),duration=E('input'),presets=E('div'),error=E('p');
 const labels=['按列表顺序','随机顺序'].map(text);
 let random=!!draft.random;
 const buttons=labels.map((caption,i)=>B(caption,()=>choose(i===1)));
 function choose(value){
  random=value;
  buttons.forEach((button,i)=>{
   button.classList.toggle('solid',(i===1)===random);
   button.setAttribute('aria-pressed',String((i===1)===random))
  })
 }
 order.append(...buttons);choose(random);
 duration.type='text';duration.inputMode='numeric';duration.value=String(draft.seconds);
 duration.setAttribute('aria-label',text('每间播放时长'));
 error.setAttribute('role','alert');
 const seconds=n=>text('{seconds} 秒').replace('{seconds}',n);
 for(const n of [15,30,60,120])presets.append(B(seconds(n),()=>{
  duration.value=String(n);error.textContent=''
 }));
 function begin(){
  const raw=duration.value.trim(),n=Number(raw);
  if(!/^\d+$/.test(raw)||n<5||n>86400){
   error.textContent=text('每间播放 5 至 86400 秒');duration.focus();return
  }
  closeModal();
  if(!present||current.key!==source)return;
  demoRoom.relatedRotation={seconds:n,random};
  if(television)tvTo63('tv.route.LivePlay@main');else previewTo('route.LivePlay');
  say('轮播预览 · '+labels[random?1:0]+' · '+seconds(n))
 }
 duration.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing){e.preventDefault();begin()}};
 const start=B(text('开始轮播'),begin,'solid');
 modal(text('关联房间轮播'),E('p','',text('共 {count} 间，从当前房间开始。仅本次生效，保留原轮播列表。').replace('{count}','2')),
   order,E('p','',text('每间播放 5 至 86400 秒')),duration,presets,error,B(text('取消'),closeModal),start);
 (television?start:buttons[random?1:0]).focus()
}
function sceneAction63(n){
 const b=n.closest('[data-sc]'),s=sceneSessions.get(current.key);if(!b||!s)return false;
 const a=b.dataset.sc,j=Number(a.match(/\d+$/)?.[0]||0),act=a.replace(/\d+$/,''),word=b.getAttribute('aria-label');
 const {seq:i,options:v,layout:l}=s.p,go=(x,stage='main')=>previewTo(x,stage),close=()=>{sceneSessions.delete(current.key);backPreview()},paint=()=>paintScene63(s,a);
 const toggle=(set,n)=>set.has(n)?set.delete(n):set.add(n);
 const pending=(title,body,callback)=>modal(title,E('p','',body),B('取消',closeModal),B('确认',()=>{closeModal();callback()},'solid'));
 const edit=(title,initial,valid,done)=>{
  const field=E('input'),err=E('p','');field.value=initial||'';field.setAttribute('aria-label',title);
  const apply=()=>{let x=field.value.trim();if(!valid(x)){err.textContent='请检查输入范围。';field.focus();return}closeModal();done(x);paint()};
  field.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing)apply()};modal(title,field,err,B('取消',closeModal),B('确定',apply,'solid'));field.focus();field.select()
 };
 if(s.kind==='shelves'&&refreshAction63(s,act,j,word,go,close,paint,edit,pending))return true;
 if(a==='back'){if(s.kind==='shelves'&&i===88)delete demoRoom.areaDraft;close();return true}
 if(s.kind==='shelves'&&i===41&&word==='关联房间轮播'){previewGroupRotation63(false);return true}
 if(s.kind==='shelves'&&i===56){
  if(a==='policyOrder'){s.policyReverse=!s.policyReverse;paint();return true}
  if(act==='policyLabel'){s.policyTag=['','户外旅行','音乐'][j];paint();return true}
  if(a==='save'){
   const seconds=(s.fields['连续打开间隔（秒）']??v[3].split('=').at(-1)).trim();
   const keyword=(s.fields['优先关键词']??v[1].split('=').slice(1).join('=')).trim();
   if(!/^\d+$/.test(seconds)||+seconds>3600){say('请输入 0 至 3600 的整数');return true}
   if(Array.from(keyword).length>100){say('关键词最多 100 字');return true}
   demoRoom.livePolicy={seconds:String(+seconds),keyword,tag:s.policyTag??'户外旅行',reverse:!!s.policyReverse};
   close();say('已在本次预览中保存插播设置');return true
  }
 }
 if(s.kind==='shelves'&&i===36&&a==='roomAlert'){
  const apply=mode=>{
   closeModal();s.noticeRule=demoRoom.noticeRule=mode;paint()
  };
  const label=x=>frame.uiText63(x);
  const message=(x,count)=>label(x).replace('{count}',String(count));
  if(s.noticeRule==='one'){
   modal(label('移除最后一个单独提醒？'),E('p','wide',message('选择全部关注后，将提醒 {count} 位主播。',12)),
     B(label('取消'),closeModal),B(label('暂停提醒'),()=>apply('paused')),
     B(label('全部关注'),()=>apply('all')))
  }else if(s.noticeRule==='paused'){
   s.noticeRule=demoRoom.noticeRule='one';paint()
  }else{
   modal(label('只提醒这位主播？'),E('p','wide',message('其他 {count} 位主播将不再提醒。',11)),
     B(label('取消'),closeModal),B(label('仅此主播'),()=>apply('one'),'solid'))
  }
  return true
 }
 if(appointmentAction63(s,act,j,word,go,paint))return true;
 if(s.kind==='shelves'&&i===57){
  if(a==='sourceAdd'){
   const choose=k=>{
    closeModal();
    if(k<2){
     if(s.steps.includes(v[k])){say('该来源已在检查顺序中');return}
     s.steps.push(v[k]);paint();return
    }
    s.areaMode=k===3;s.sourceSite='';
    go(s.areaMode?'ui.home.fallback-scope':'ui.home.fallback-platform')
   };
   modal('添加备用来源',...v.map((x,k)=>B(x,()=>choose(k))),B('取消',closeModal));return true
  }
  if(act==='sourceUp'||act==='sourceDown'){
   const dest=j+(act==='sourceUp'?-1:1);
   if(dest>=0&&dest<s.steps.length){s.steps.splice(dest,0,...s.steps.splice(j,1));paint()}
   return true
  }
  if(act==='sourceDrop'){s.steps.splice(j,1);paint();return true}
  if(a==='sourceClear'){pending('清空备用来源？','保留观看历史、轮播列表和分区关注。',()=>{s.steps=[];paint()});return true}
  if(a==='save'){demoRoom.fallbackSteps=[...s.steps];close();say('已在本次预览中保存备用来源顺序');return true}
 }
 if(s.kind==='shelves'&&[58,59,60,61].includes(i)&&['one','act'].includes(act)){
  const start=trail.findLastIndex(x=>sceneSessions.get(x.key)?.p?.layout==='fallbackOrder');
  if(start>=0){
   const order=sceneSessions.get(trail[start].key);
   if(i===58){go(j?'ui.home.fallback-platform':'ui.home.fallback-followed');return true}
   if(i===60&&order.areaMode){order.sourceSite=word;go('ui.home.fallback-area');return true}
   const label=i===59?v[j].split('=').reverse().join(' · '):i===60?word+' · 热门':order.sourceSite+' · '+word;
   const repeated=order.steps.includes(label);
   if(!repeated)order.steps.push(label);
   trail.splice(start+1);backPreview();
   say(repeated?'该来源已在检查顺序中':'已添加 '+label);return true
  }
 }
 if(typeof toolsAction63==='function'&&s.kind==='tools'&&toolsAction63({s,a,j,act,word,n,go,close,paint,toggle,pending,edit}))return true;
 if(typeof theaterAction63==='function'&&s.kind==='theater'&&theaterAction63({s,a,j,act,word,n,go,close,paint,toggle,pending,edit}))return true;
 const moveTo=x=>{if(s.kind==='shelves'&&x.startsWith('ui.search.'))demoRoom.shelfQuery=s.fields['搜索']||demoRoom.shelfQuery;go(x)};
 const open=()=>{
  if(s.kind==='shelves'&&i===106&&(word==='继续加载'||word==='搜索全部平台')){
   moveTo('ui.search.rooms');return
  }
  const dest=s.kind==='shelves'?frame.shelfDest63(word):null;
  if(dest){moveTo(dest);return}
  if(word==='新建标签'){go('ui.home.tag-editor');return}
  if(word==='清空选择')s.picked.clear();
  else if(word==='清空备注')s.fields['备注内容']='';
  else if(word==='文字滚动'){
   const all=['不滚动','仅主播名','仅已播时长'];s.fields.scroll=all[(all.indexOf(s.fields.scroll||all[0])+1)%3]
  }else if(i===70&&(word==='关闭'||word==='不再显示')){
   s.banner=false;
   say(word==='关闭'?'已收起，刷新或重新切到移动数据时提醒。':'移动数据提醒已关闭，可在设置中重新开启。')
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
  case 'tab':
   if(s.kind==='shelves'&&i===86&&s.tab!==j)s.fields={};
   s.tab=j;paint();break;
  case 'more':go('ui.home.actions');break;
  case 'size':s.index=j+(iframeDoc.documentElement.clientWidth<600?2:0);paint();break;
  case 'mode':moveTo(j?'ui.search.anchors':'ui.search.rooms');break;
  case 'search':{
   const input=iframeDoc.querySelector('[data-sfield="搜索"]');
   if(!input){go('route.Search');break}
   const q=input.value.trim();if(!q){input.focus();break}
   demoRoom.shelfQuery=q;go(/https?:\/\//.test(q)?'ui.search.link':'ui.search.rooms');break
  }
  case 'scopeFilter':case 'platform':go([84,90].includes(i)?'ui.discover.area-platforms':'ui.home.platforms');break;
  case 'group':go('ui.home.refresh');break;
  case 'refresh':
   if(l==='progress'){
    s.batchStep=((s.batchStep||0)+1)%3;s.done=s.batchStep!==0;
    if(s.batchStep)say(s.batchStep===1?'斗鱼与 Twitch 有缺项，保留原卡片并单独查询':'补查完成，重播和未开播分别归类')
   }else{s.tick++;s.done=true}
   paint();break;
  case 'sort':go(i>=92&&i!==107?'ui.search.sort':'ui.home.list-order');break;
  case 'jump':{const f=iframeDoc.querySelector('.s63content');f.scrollTop=j?f.scrollHeight:0;break}
  case 'reload':s.reloaded=true;paint();break;
  case 'info':
   if(i===71&&word==='重试'){s.tick++;say('已在当前平台重试，登录状态由客户端确认');break}
   open();break;
  case 'flag':s.flags[word]=b.querySelector('[role=switch]').getAttribute('aria-checked')!=='true';paint();break;
  case 'check':
   if(s.kind==='shelves'&&i===92&&j===0)s.picked=s.picked.size===v.length?new Set():new Set(v.map((_,ix)=>ix));
   else{toggle(s.picked,j);if(s.kind==='shelves'&&i===92)s.picked.delete(0)}paint();break;
  case 'one':s.index=j;
   if(s.kind==='shelves'&&i===83){
    if(word==='关注分区')go('route.FavoriteAreas');
    else if(word==='平台显示')go('route.SettingsHotAreas');
    else{demoRoom.areaSource=word;go('ui.discover.area-platform')}
    break
   }
   if(i===24){close();say('已选择「'+word+'」');break}if(l==='platforms'&&i===60)go('ui.home.fallback-area');else if(l==='order'||l==='limit')paint();else open();break;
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
   if(s.kind==='shelves'&&i===38){go('ui.home.card-tags');return true}
   if(s.kind==='shelves'&&i===25){
    const name=(s.fields['标签名称']??'特别关注').trim(),note=(s.fields['标签说明']||'').trim();
    if(!name||Array.from(name).length>15||Array.from(note).length>40){say('名称为 1 至 15 字，说明最多 40 字');return true}
    const parent=[...sceneSessions.values()].find(x=>x.kind==='shelves'&&x.p.seq===24);
    if(parent){
     const labels=parent.p.options.slice(0,-1);
     if(labels.some(x=>x.slice(0,x.lastIndexOf('='))===name)){say('已存在同名标签');return true}
     parent.p={...parent.p,options:[...labels,name+'=0 间关注','新建特别关注标签']};
     parent.index=labels.length
    }
    close();say('已在本次预览中绑定「'+name+'」');return true
   }
   if(l==='schedule'&&s.tab===1){
    const minutes=(s.fields['倒计时（分钟）']??v[2]).trim();
    if(!/^\d+$/.test(minutes)||+minutes<1||+minutes>525600){say('请输入 1 至 525600 分钟');break}
   }
   if(s.kind==='shelves'&&i===53){
    if(!s.picked.size){say('请保留至少一个目标，或返回取消计划');break}
    const kept=[0,1].filter(i=>s.picked.has(i)).length;
    pending('保存开播插播目标？','保留 '+kept+' 项，移出 '+(2-kept)+' 项，新增 '+(s.picked.size-kept)+' 项。已暂停的目标仍然暂停。',close);break
   }
   if(s.kind==='shelves'&&i===86){
    const read=name=>iframeDoc.querySelector('[data-sfield="'+name+'"]')?.value.trim()||'';
    const label=read('本地名称');
    if(label.length>60){say('本地名称请保留在 60 字以内');break}
    let code='1010016,1';
    if(s.tab===1){
     const term=read('分区名称');
     if(!term||!'万象棋'.includes(term)){say('离线样例中未找到此分区，请试试「万象棋」');break}
    }else{
     const text=read(s.tab?'房间号或链接':'分区编号').replace('，',',');
     const value=text.replace(/^https?:\/\/live\.douyin\.com\/category(?:new)?\/([^/?#]+)\/?(?:[?#].*)?$/,'$1');
     const pair=value.match(/^([1-9]\d{0,23})\s*,\s*(\d{1,3})$/);
     if(pair)code=pair[1]+','+pair[2];
     else if(/^(?:\d{1,3}_[1-9]\d{0,23}_){0,5}\d{1,3}_[1-9]\d{0,23}$/.test(value)){
      const p=value.split('_');code=p.at(-1)+','+p.at(-2)
     }else{say(s.tab?'直播间归属查询需在客户端进行，离线预览请用分区网址':'请输入分区号和类型，例如 1010016,1');break}
    }
    if(demoRoom.areaFollowed?.[code]){say('已关注「'+demoRoom.areaFollowed[code]+'」');break}
    demoRoom.areaDraft={code,name:label||(code==='1010016,1'?'万象棋':code)};
    go('ui.discover.custom-follow');break
   }
   if(s.kind==='shelves'&&i===88){
    const {code,name}=demoRoom.areaDraft??{code:'1010016,1',name:'万象棋'};
    (demoRoom.areaFollowed??={})[code]=name;delete demoRoom.areaDraft;
    close();say('已在本次预览中关注「'+name+'」');break
   }
   if(Object.entries(s.fields).some(([k,z])=>(k.includes('名称')||k==='标签名')&&!z.trim())){say('请先填写名称');break}
   if(['import','export'].includes(l)&&!s.picked.size){say('请选择一个房间');break}
   if(l==='limit'&&s.index===4&&(!/^\d+$/.test(s.fields['自定义数量']??120)||Number(s.fields['自定义数量']??120)<1)){say('请输入正整数');break}
   if(l==='order'){demoRoom.shelfDuration=!!s.flags['显示已播时长'];demoRoom.shelfScroll=s.fields.scroll;for(const entry of sceneSessions.values())if(entry.kind==='shelves')entry.fast=demoRoom.shelfDuration}
   if(s.kind==='shelves'&&i===66){go('detail.undoDelete');break}
   close();say(word+' · 本地预览');break
  }
  default:open()
 }
 return true
}
