// Local editing demo. No clipboard, file, network, pairing or OS side effects.
function restoredExtras63(s){
 return ['导入网络电视','恢复 8 条搜索记录','搜索范围','恢复手机、平板与电脑布局','恢复电视多画面布局','本地互动记录 · +16'].some(k=>s.flags[k]===true)
}
function blockedOwnerRestore63(s){
 return s.p.seq===134&&!s.onlyTv&&s.tab===1&&s.flags.ownerConflict&&
   [0,2,4].some(index=>s.picked.has(index))
}
function toolsGuard63(el,s){
 const {seq:i,layout:l,note:u}=s.p;
 let enabled=true;
 const field=name=>el.querySelector('[data-sfield="'+name+'"]')?.value.trim()??'';
 const code=()=>/^\d{6}$/.test(field('配对码'));
 if(l==='pair')enabled=code();
 if(l==='number'){
  const [,unit,a,b]=u.split(' '),x=field('自定义数值');
  enabled=!!unit&&/^\d+$/.test(x)&&+x>=+a&&(!+b||+x<=+b)
 }
 if(l==='colors')enabled=/^#[a-f0-9]{6}$/i.test(field('颜色码'));
 if(l==='parts'||l==='restore')enabled=!!s.picked.size||i===134&&!s.tab&&restoredExtras63(s);
 if(l==='files')enabled=i===101||!!(i===100?field('文件名'):s.fileName);
 if(l==='window')enabled=['宽度','高度'].every(k=>/^\d+$/.test(field(k))&&+field(k)>=(k==='宽度'?440:320)&&+field(k)<=16384);
 if(l==='server')enabled=!!field('配置名称')&&/^https?:\/\//i.test(field('服务器地址'))&&
  (!!field('用户名')||!el.querySelector('[data-sfield="密码"]')?.value);
 if(['form','install'].includes(l))enabled=[...el.querySelectorAll('.s63panel [data-sfield]')].every(k=>k.value.trim()||k.dataset.sfield.includes('可选')||k.dataset.sfield==='User-Agent');
 if(i===180)enabled=enabled&&/^https?:\/\/[^/\s]+/.test(field('订阅地址'));
 const save=el.querySelector('[data-sc=accept]');
 if(save)save.disabled=!enabled||!!blockedOwnerRestore63(s);
 const connect=el.querySelector('[data-sc=cmd][aria-label=连接]');
 if(connect)connect.disabled=!code();
 const send=el.querySelector('[data-sc=cmd][aria-label=发送到电视]');
 if(send)send.disabled=!field('关键词');
 for(const [caption,name] of [['推送并播放',i===170?'链接':'直播间链接或口令'],['输入到接收端','文字']]){
  const button=el.querySelector('[data-sc=cmd][aria-label="'+caption+'"]');
  if(button)button.disabled=!field(name);
 }
}
function saveMirrorPreview63(s,kind){
 if(kind!=='png')s.recordAt=0;
 s.savedMirror=[kind,...(s.savedMirror||[])].slice(0,2)
}
// State changes are editor controls outside the client dialog. They do
// not touch a native window, a real recording or persisted preferences.
function desktopCloseSample63(el,s){
 const d=el.ownerDocument,panel=d.createElement('details'),label=d.createElement('summary');
 const cases={idle:'空闲',record:'直播录制',mirror:'镜像录像',mixed:'直播与镜像',convert:'转封装',mirrorConvert:'镜像与转封装',denied:'系统拒绝退出'};
 if(s.closeHost!=='linux')cases.noTray='托盘不可用';
 panel.className='t63RecorderSample';
 label.textContent='Studio · '+cases[s.closeCase];panel.append(label);
 const status=d.createElement('div');
 status.setAttribute('role','status');
 status.textContent='本次预览的关闭设置 · '+['每次询问','最小化','退出应用'][demoRoom.desktopChoice||0];
 panel.append(status);
 for(const [state,title] of Object.entries(cases)){
  const button=d.createElement('button');
  button.type='button';button.className='s63btn';button.textContent=title;
  button.setAttribute('aria-pressed',String(state===s.closeCase));
  button.onclick=event=>{
   event.stopPropagation();
   if(['record','mirror','mixed','convert','mirrorConvert'].includes(state)){
    s.closeCanRemember=false;s.flags[frame.uiText63('记住选择')]=false
   }
   s.closeCase=state;
   paintScene63(s);
   iframeDoc.querySelector('.t63RecorderSample summary')?.focus({preventScroll:true})
  };
  panel.append(button)
 }
 el.append(panel)
}
// Preview the sender after capability negotiation. Keep the catalogue
// immutable and preserve explicit selections by name when indices change.
function syncPeerSample63(el,s){
 const bar=el.querySelector('[data-sc="pickAll"]')?.closest('.s63bar');
 if(!bar)return;
 const sample=el.ownerDocument.createElement('button'),legacy=!!s.flags.oldSyncPeer;
 sample.type='button';sample.className='s63btn '+(legacy?'s63pick':'t63chip');
 sample.textContent='Studio · 模拟旧接收端';
 sample.setAttribute('aria-pressed',String(legacy));
 sample.onclick=e=>{
  e.stopPropagation();
  const all=s.syncOptions??=s.p.options;
  const chosen=new Set([...s.picked].map(k=>s.p.options[k]));
  const options=legacy?all:all.filter(x=>!['应用设置','关注标签'].includes(x.split('=')[0]));
  s.p={...s.p,options};
  s.picked=new Set(options.map((_,j)=>j).filter(j=>chosen.has(options[j])));
  s.flags.oldSyncPeer=!legacy;
  paintScene63(s);
 };
 bar.before(sample);
 if(legacy){
  const notice=el.ownerDocument.createElement('div');
  notice.className='t63msg';notice.setAttribute('role','status');
  const parts=['关注标签','应用设置'].map(k=>frame.uiText63(k)).join(' / ');
  notice.textContent=frame.uiText63('接收端需更新才能核对小红书主播。此次已排除 {parts}。').replace('{parts}',parts);
  bar.before(notice)
 }
}
function bindTools63(el,s){
 if(s.p.seq===153)syncPeerSample63(el,s);
 if(s.p.seq===91){
  const panel=el.ownerDocument.createElement('button');
  panel.className='t63RecorderSample s63btn';panel.type='button';
  panel.textContent=s.roomOpen?'Studio · 直播间':'Studio · 主页';
  panel.setAttribute('aria-pressed',String(!!s.roomOpen));
  panel.setAttribute('aria-label','切换主页与直播间快捷键');
  panel.onclick=event=>{
   event.stopPropagation();s.roomOpen=!s.roomOpen;paintScene63(s);
   iframeDoc.querySelector('.t63RecorderSample')?.focus({preventScroll:true})
  };
  el.append(panel)
 }
 if(s.p.seq===18){
  const panel=el.ownerDocument.createElement('details');
  panel.className='t63RecorderSample';panel.open=!!s.wallEvents;
  panel.ontoggle=()=>{if(panel.isConnected)s.wallEvents=panel.open};
  const title=el.ownerDocument.createElement('summary'),note=el.ownerDocument.createElement('div');
  const mode=s.wallPreview||'home';
  title.textContent='Studio · 背景切换示例';
  note.textContent=({home:'当前壁纸。演示只使用内置图片。',
   waiting:'模拟视频首帧延迟，保留当前封面。',
   draft:'首帧就绪，显示新草稿。当前壁纸的封面仍保留。',
   cancelled:'取消预览，回到原壁纸。',
   stale:'旧预览的首帧迟到，当前壁纸不变。'})[mode];
  note.setAttribute('role','status');panel.append(title,note);
  const action=(name,next)=>{
   const item=el.ownerDocument.createElement('button');
   item.type='button';item.textContent=name;item.className='s63btn';
   item.onclick=e=>{
    e.stopPropagation();if(!panel.isConnected)return;
    s.wallEvents=true;s.wallPreview=next;paintScene63(s);
    iframeDoc.querySelector('.t63RecorderSample summary')?.focus({preventScroll:true})
   };
   panel.append(item)
  };
  if(mode==='waiting')action('收到首帧','draft');
  if(mode==='waiting'||mode==='draft')action('取消预览','cancelled');
  else action('预览其他视频','waiting');
  if(mode==='cancelled')action('旧首帧迟到','stale');
  if(mode!=='home')action('还原示例','home');
  el.append(panel)
 }
 if(s.closeHost&&[61,62].includes(s.p.seq))desktopCloseSample63(el,s);
 if(s.p.seq===209){
  const panel=el.ownerDocument.createElement('details');
  panel.className='t63RecorderSample';panel.open=!!s.recordScenarioOpen;
  panel.ontoggle=()=>{if(panel.isConnected)s.recordScenarioOpen=panel.open};
  const mode=s.recordInterruption||'';
  const labels={timeout:'系统时限已到',removed:'最近任务已移除',returned:'已回到前台'};
  const label=el.ownerDocument.createElement('summary');
  label.textContent='Studio · 模拟录制 · '+(labels[mode]||'服务运行中');panel.append(label);
  const state=el.ownerDocument.createElement('div');
  state.setAttribute('role','status');
  state.textContent=mode==='returned'?'未重启手动录制。等待开播的房间恢复检查，用户暂停的房间仍暂停。':
   mode?'通知已撤下，现有内容收尾保存。保留其他房间的计划，后台暂缓新的开播检查。':
   '点击通知标题切换阶段。启动恢复任务取流期间也显示准备通知。';
  panel.append(state);
  const choices=mode?[[mode==='returned'?'resume':'returned',mode==='returned'?'模拟启动恢复':'回到前台'],['reset','还原示例']]:
   [['timeout','模拟超时'],['removed','模拟移除任务'],['resume','模拟启动恢复']];
  for(const [key,name] of choices){
   const button=el.ownerDocument.createElement('button');
   button.type='button';button.className='s63btn';button.textContent=name;
   button.onclick=e=>{
    e.stopPropagation();s.recordInterruption=labels[key]?key:'';
    s.recordPhase=key==='resume'?1:0;s.recordScenarioOpen=true;
    paintScene63(s);iframeDoc.querySelector('.t63RecorderSample summary')?.focus({preventScroll:true})
   };
   panel.append(button)
  }
  el.append(panel)
 }
 if(s.p.layout==='remote')bindSampleSeek63(el,s);
 if(s.p.layout==='mirror'&&s.recordAt){
  bindMirrorClock63(el,s,()=>{saveMirrorPreview63(s,'video');paintScene63(s)});
  const sample=el.ownerDocument.createElement('button');
  sample.className='t63RecorderSample';sample.type='button';
  sample.textContent='Studio · 模拟封装超时';
  sample.onclick=event=>{
   event.stopPropagation();
   if(!s.recordAt)return;
   saveMirrorPreview63(s,'partial');
   paintScene63(s);
   iframeDoc.querySelector('[data-sc="downloadMirror0"]')?.focus()
  };
  el.append(sample)
 }
 toolsGuard63(el,s);
 el.addEventListener('input',e=>{
  const n=e.target,a=n.dataset.sfield;
  if(!a)return;
  s.fields[a]=n.value;
  toolsGuard63(el,s);
  if(e.isComposing||!['搜索平台','搜索频道','过滤路径','查找设置','搜索依赖','搜索字体','颜色码','自定义数值','配对码'].includes(a))return;
  const pos=n.selectionStart;
  paintScene63(s);
  const next=iframeDoc.querySelector('[data-sfield="'+a+'"]');
  next?.focus({preventScroll:true});if(next)next.setSelectionRange(pos,pos)
 });
 el.addEventListener('change',e=>{
  const name=e.target.dataset.slide;
  if(name){s.fields[name]=e.target.value;paintScene63(s);iframeDoc.querySelector('[data-slide="'+name+'"]')?.focus({preventScroll:true})}
 });
 const w=el.querySelector('.t63float');
 if(w?.classList.contains('t63overlay'))bindOverlay63(w,s);
 else if(w){
  let at;
  w.onpointerdown=e=>{if(e.target.closest('button'))return;at=[e.clientX,e.clientY,...s.xy];w.setPointerCapture(e.pointerId)};
  w.onpointermove=e=>{
   if(!at)return;
   const clamp=x=>Math.max(0,Math.min(1,x));
   s.xy=[clamp(at[2]+(e.clientX-at[0])/Math.max(1,el.clientWidth-w.offsetWidth)),clamp(at[3]+(e.clientY-at[1])/Math.max(1,el.clientHeight-w.offsetHeight))];
   w.style.setProperty('--left',s.xy[0]*100+'%');w.style.setProperty('--top',s.xy[1]*100+'%')
  };w.onpointerup=w.onpointercancel=()=>{at=null}
 }
}
// Studio owns only this preview's local state. Pointer coordinates are in
// the iframe's CSS pixels, independently of Studio's outer zoom level.
function bindOverlay63(w,s){
 const points=new Map(),container=w.parentElement,unit=+w.dataset.unit,limit=+w.dataset.limit;
 const clamp=x=>Math.min(1,Math.max(0,x)),span=()=>{
  const [a,b]=points.values();return Math.hypot(a.x-b.x,a.y-b.y)
 };
 let origin,previous,base,grip,dragged=false,scaled=false,blockClick=false;
 function begin(e){
  origin={x:e.x,y:e.y,width:w.offsetWidth,height:w.offsetHeight,dx:w.offsetLeft-w.offsetWidth*s.xy[0],
    dy:w.offsetTop-w.offsetHeight*s.xy[1],left:s.xy[0]<.5,span:points.size===2?Math.max(1,span()):0};
  previous={x:e.x,at:e.timeStamp,speed:0}
 }
 function position(x,y){
  s.xy=[clamp(x/Math.max(1,container.clientWidth-w.offsetWidth)),clamp(y/Math.max(1,container.clientHeight-w.offsetHeight))];
  w.style.setProperty('--left',s.xy[0]*100+'%');w.style.setProperty('--top',s.xy[1]*100+'%')
 }
 w.addEventListener('click',e=>{
  if(blockClick&&e.detail){e.preventDefault();e.stopImmediatePropagation();blockClick=false}
 },true);
 w.onpointerdown=e=>{
  if(e.button!==0||points.size>=2||s.hide&&points.size)return;
  const button=e.target.closest('button');
  if(!points.size){
   if(button&&!s.hide&&!button.classList.contains('t63grip'))return;
   base={z:s.z,xy:[...s.xy]};grip=!!button&&!s.hide;dragged=scaled=blockClick=false
  }
  points.set(e.pointerId,e);
  (button||w).setPointerCapture(e.pointerId);
  if(points.size===2)scaled=dragged=true;
  begin(e)
 };
 w.onpointermove=e=>{
  if(!points.has(e.pointerId))return;
  points.set(e.pointerId,e);
  const dx=e.x-origin.x,dy=e.y-origin.y,dt=e.timeStamp-previous.at;
  if(!dragged&&Math.hypot(dx,dy)<4)return;
  dragged=true;
  if(dt>=10)previous={x:e.x,at:e.timeStamp,speed:1000*(e.x-previous.x)/dt};
  if(s.hide){position(origin.dx,origin.dy+dy);return}
  if(grip||points.size===2){
   const across=origin.left?dx:-dx,down=dy*16/9,pinching=points.size===2;
   const next=pinching?origin.width*span()/origin.span:origin.width+(Math.abs(across)>Math.abs(down)?across:down);
   const width=Math.min(limit,unit*4,Math.max(160,next));
   s.z=width/unit;w.style.width=width+'px';
   position(origin.dx+(origin.width-width)*(pinching?0.5:origin.left?0:1),origin.dy+(pinching?(origin.height-w.offsetHeight)/2:0))
  }else position(origin.dx+dx,origin.dy+dy)
 };
 function end(e,cancelled){
  if(!points.delete(e.pointerId))return;
  if(cancelled){
   points.clear();s.xy=base.xy;s.z=base.z;paintScene63(s);return
  }
  if(points.size){begin(points.values().next().value);return}
  if(!dragged)return;
  blockClick=true;
  const speed=e.timeStamp-previous.at<=80?previous.speed:0;
  const center=(container.clientWidth-w.offsetWidth)*s.xy[0]+w.offsetWidth/2,projected=center+speed*.18;
  if(!grip&&!scaled&&!s.hide&&Math.abs(speed)>740&&(projected<0||projected>container.clientWidth)){
   s.hide=true;s.xy[0]=projected<0?0:1
  }else s.xy[0]=s.xy[0]<.5?0:1;
  paintScene63(s)
 }
 w.onpointerup=e=>end(e,false);
 w.onlostpointercapture=w.onpointercancel=e=>end(e,true)
}
function toolsAction63({s,a,j,act,word,n,go,close,paint,toggle,pending}){
 const {seq:i,layout:l,options:v,note:u}=s.p,m=s.kit,f=s.fields;
 const open=k=>go(m.target[k]),done=()=>{close();say(word+' · 仅为本地预览')};
 if(n.closest('[disabled],[inert]'))return true;
 if(i===200&&act.startsWith('clip')){
  if(act==='clipRate'){go('ui.record.speed');return true}
  if(act==='clipMenu')s.clipOptions=true;
  if(act==='clipDismiss')s.clipOptions=false;
  if(act==='clipStep'||act==='clipChoose'){
   const end=(s.recordChoices?.length??3)-2;
   s.page=Math.max(-1,Math.min(end,act==='clipChoose'?j-2:s.page+(j===0?-1:1)));
   s.clipOptions=false
  }
  paint();
  const focus=s.clipOptions?'clipChoose'+(s.page+2):act==='clipStep'&&s.page===0?a:'clipMenu';
  iframeDoc.querySelector('[data-sc="'+focus+'"]')?.focus({preventScroll:true});
  return true
 }
 if(l==='tasks'&&act.startsWith('rec')){
  if(act==='recPlay'){
   const imported=j>=5?[...s.imported].filter(k=>!s.removedFiles?.has(k+5)).sort((a,b)=>a-b):null;
   if(imported&&!imported.includes(j-5))return true;
   demoRoom.recordingVisit={from:current.key,files:imported?.map(k=>s.oldFiles[k]),
     starts:imported?.map(k=>s.importedMarks?.get(k)||0),
     position:imported?imported.indexOf(j-5):j===4?2:1};
   go('ui.record.player');return true
  }
  if(act==='recDelete'){
   const warning=j===2?'中断原片可能仍可恢复，删除后无法找回。':j===1&&!s.recPublished?
    '这份录制尚未完成转封装，删除后将失去原片。':'同场最后一份录制删除后，配套弹幕也会删除。';
   pending(frame.uiText63('删除这份录制？'),frame.uiText63(warning),()=>{
    (s.removedFiles??=new Set()).add(j);
    if(j>=5)s.importedMarks?.delete(j-5);
    s.recNotice='';paint()
   });return true
  }
  s.recNotice='';
  if(act==='recTab'){s.showFiles=!!j;s.importSet=null}
  else if(act==='recImport'){
   s.importable=s.oldFiles.map((_,k)=>k).filter(k=>!s.imported?.has(k)||s.removedFiles?.has(k+5));
   if(!s.importable.length){say(frame.uiText63('没有发现待导入的录制'));return true}
   s.importSet=new Set();s.importDone=false;
   s.recCandidates=null;s.recPositions=false;s.recSaved=0
  }
  else if(act==='recMatch'){
   // Fixed sample positions in seconds. Studio never opens a local database.
   s.recCandidates=new Map([[0,374],[3,817]].filter(([k])=>s.importable.includes(k)));
   s.recPositions=false
  }
  else if(act==='recPositions'&&s.recCandidates?.size)s.recPositions=!s.recPositions;
  else if(act==='recPickAll')s.importSet=s.importSet.size===s.importable.length?new Set():new Set(s.importable);
  else if(act==='recPick')toggle(s.importSet,j);
  else if(act==='recCopy'&&s.importSet.size){
   const picked=[...s.importSet];
   const marks=s.recPositions?picked.filter(k=>s.recCandidates?.has(k)):[];
   const summary=[frame.uiText63('已选择 {count} 份').replace('{count}',picked.length)];
   if(marks.length)summary.push(frame.uiText63('带入 {count} 个续播点').replace('{count}',marks.length));
   summary.push(frame.uiText63('保留来源文件。同名 XML 可能包含昵称和消息。'));
   pending(frame.uiText63('复制到当前录制库？'),summary.join(' · '),()=>{
    s.importDone=true;s.imported=new Set([...(s.imported||[]),...picked]);
    s.recSaved=marks.length;s.importedMarks??=new Map();
    for(const k of picked)s.removedFiles?.delete(k+5);
    for(const k of marks)s.importedMarks.set(k,s.recCandidates.get(k));
    paint();
    iframeDoc.querySelector('[data-sc="recTab1"]')?.focus({preventScroll:true})
   });return true
  }else if(act==='recRetry'&&!s.recPublished&&!s.removedFiles?.has(1)){
   // This sample represents an external move of the conflicting namesake.
   s.recPublished=true;s.recNotice='已保存'
  }else if(act==='recRecover'&&!s.recRecovered&&!s.removedFiles?.has(2)){
   s.recRecovered=true;s.recNotice='仅恢复完整片段，原片保留'
  }
  else if(act==='recRefresh')s.recNotice='已刷新';
  paint();
  const focus=act==='recImport'?'recPickAll':act==='recMatch'&&s.recCandidates?.size?'recPositions':act==='recRetry'?'recPlay3':act==='recRecover'?'recPlay4':a;
  iframeDoc.querySelector('[data-sc="'+focus+'"]')?.focus({preventScroll:true});
  return true
 }
 if(l==='cast'&&act.startsWith('cast')){
  if(act==='castLevel')s.castLevel=j;
  else if(act==='castRoute')s.castRoute=j;
  else if(act==='castTarget'){s.castPending=j;s.castReturn=j}
  else if(act==='castCancel')s.castPending=null;
  else if(act==='castRefresh')say('仅刷新示例设备，不搜索局域网。');
  else if(act==='castSend'&&s.castPending!=null){
   const option=(k,n)=>v[k].split('>').at(-1).split('|')[n]||['高清','线路 2'][k];
   s.castDevice=s.castPending;s.castPending=null;s.castPaused=false;
   s.castLabel=frame.uiText63(option(0,s.castLevel??0))+' · '+frame.uiText63(option(1,s.castRoute??0));
   s.castNotice='请求已发送，请查看接收设备'
  }else if(act==='castCommand'&&s.castDevice!=null){
   if(j===3){s.castDevice=null;s.castNotice='已停止'}
   else{
    if(j<2)s.castPaused=j===1;
    s.castNotice=j===2?(s.castPaused?'已暂停':'正在播放'):'请求已发送，请查看接收设备'
   }
  }
  paint();
  const target=act==='castTarget'?'castCancel':act==='castCancel'?'castTarget'+s.castReturn:
    act==='castSend'?'castCommand2':act==='castCommand'&&j===3?'castRefresh':a;
  iframeDoc.querySelector('[data-sc="'+target+'"]')?.focus({preventScroll:true});
  return true
 }
 if(i===55&&act==='act'){open(58);return true}
 if(i===60&&act==='act'){
  if(j===0)open(55);else say(j===1?'演示保留当前页面，不打开浏览器。':'演示不读取或更改剪贴板。');
  return true
 }
 if(i===58&&act==='packagePause'){s.transferPaused=!s.transferPaused;paint();return true}
 if(i===58&&act==='packageFinish'){s.done=true;paint();return true}
 if(i===102&&act==='packageRetry'){open(58);return true}
 if(act==='packageWeb'||act==='packageOpen'){say('本地预览只展示操作，不调用系统安装器。');return true}
 if(i===142&&act.startsWith('red')){
  const apply=status=>{s.redWait=status==='wait';if(!s.redWait)s.redView=status;paint()};
  if(act==='redCheck'){
   const checked=s.redView;
   const pick=status=>()=>{closeModal();if(s.redView===checked&&current.key===screenKey)apply(status)};
   const screenKey=current.key;
   modal('模拟平台返回',B('确认昵称',pick('checked'),'wide'),B('登录已过期',pick('expired'),'wide'),
    B('暂时不可用',pick('wait'),'wide'),B('取消',closeModal,'wide'))
  }else if(act==='redSave'||act==='redForget'){
   if(act==='redSave'&&s.redCleared){s.redCleared=false;paint();return true}
   s.redCleared=act==='redForget';s.redNote=false;apply(act==='redSave'?'saved':'empty')
  }else if(act==='redNote'){s.redNote=!s.redNote;paint()}
  else if(act==='redHelp')say('先保存示例账号，再手动核对。备注保留在本机。')
  else if(act==='redClear'){s.redCleared=true;paint()}
  return true
 }
 if(i===144&&act==='dyLineRefresh'){s.flags.dyRefresh=!s.flags.dyRefresh;paint();return true}
 if(l==='channels'){
  if(s.scanAt&&act!=='back')return true;
  if(act==='applyChannels'||act==='undoChannels'){
   if(act==='applyChannels')s.channelSnapshot={hidden:new Set(s.guideHidden),locked:new Set(s.guideLocked)};
   else {s.guideHidden=new Set(s.channelSnapshot.hidden);s.guideLocked=new Set(s.channelSnapshot.locked)}
   paint();return true
  }
  if(act==='hideMatches'||act==='showMatches'){
   for(const k of s.visibleChannels)if(act==='hideMatches')s.guideHidden.add(k);else s.guideHidden.delete(k);
   paint();return true
  }
  if(act==='stationHide'||act==='stationLock'){
   toggle(act==='stationHide'?s.guideHidden:s.guideLocked,j);paint();return true
  }
  if(act==='hiddenOnly'||act==='lockedOnly'){s.flags[act]=!s.flags[act];paint();return true}
  if(act==='stationReset'){s.tab=0;s.flags.hiddenOnly=s.flags.lockedOnly=false;f['搜索频道']='';paint();return true}
  if(act==='enableTv'){s.guideEnabled=true;paint();return true}
  if(act==='simSync'){
   const key=current.key;
   s.scanAt=1;s.feedSynced=false;paint();
   const advance=()=>{
    if(!present||current.key!==key||sceneSessions.get(key)!==s){s.scanAt=0;return}
    if(s.scanAt===1){s.scanAt=2;paint();setTimeout(advance,860)}
    else{s.scanAt=0;s.feedSynced=true;paint();say('仅更新 Studio 本地示例')}
   };
   setTimeout(advance,860);return true
  }
 }
 if(i===176&&act==='feedAction'){
  if(j===1)open(184);
  else if(j===0||j===2)open(175);
  else if(j===3){s.feedSynced=true;paint();say('仅更新示例状态，未访问网络。')}
  else if(j===4){s.flags.feedAuto=!s.flags.feedAuto;paint()}
  else if(j===5)say('预览保留原剪贴板内容。');
  else if(j===6)open(183);
  return true
 }
 if(i===132&&act==='plbExample'){
  s.accountPreview=true;delete s.flags['哔哩哔哩'];paint();return true
 }
 if(l==='server'&&act==='existingDav'){
  s.flags.existingDav=!(s.flags.existingDav??(i===138));paint();return true
 }
 if(l==='server'&&act==='accept'){
  const finish=()=>{delete f['密码'];delete f['用户名'];done()};
  if(s.flags.existingDav??(i===138)){
   const detail=f['用户名']?.trim()?'将保存这次填写的用户名和密码。':'用户名和密码为空，将保存为匿名连接。';
   pending(frame.uiText63('替换本机登录信息？'),frame.uiText63(detail)+' '+
     frame.uiText63('自动备份需重新启用。新计划单独计时，保留此前上传的文件。'),finish)
  }else finish();
  return true
 }
 if(i===132&&s.accountPreview&&act==='accept'){
  if(s.flags['哔哩哔哩'])pending('仅恢复所选平台账号？','应用资料和已有账号保持原样。此处不会写入任何账号记录。',done);
  else open(134);
  return true
 }
 if((i===124&&act==='saveDav')||((i===133&&s.uploadReview||i===118)&&act==='accept')){
  const locked=s.flags['加密备份并包含平台账号']&&(i!==124||s.flags['应用运行时自动备份']);
  if(locked)pending('设置备份口令','正式客户端会要求输入并确认独立口令。Studio 仅演示 .plb 备份，不收集口令。',done);
  else done();
  return true
 }
 const clearExtras=()=>{
  delete s.flags['本次包含网络电视'];delete s.flags['本次包含多画面布局']
 };
 if(i===118&&act==='one'){
  s.index=j;if(!j)clearExtras();
  paint();return true
 }
 if(i===133&&word==='上传资料备份'){
  s.uploadReview=true;clearExtras();delete s.flags['本次包含本地互动记录'];
  delete s.flags['加密备份并包含平台账号'];paint();return true
 }
 if(i===133&&act==='flag'&&j===711&&s.flags['包含可迁移设置']!==false)clearExtras();
 if(i===134&&act==='tab')s.restoreReset=false;
 if(i===134&&s.tab===1&&(act==='check'||act==='pickAll')){
  s.tab=0;s.restoreReset=true
 }
 if(i===134&&act==='onlyTv'){
  s.onlyTv=true;s.tab=0;s.flags['导入网络电视']=true;paint();return true
 }
 if(i===134&&act==='allParts'){s.onlyTv=false;paint();return true}
 if(i===134&&s.onlyTv&&act==='replaceTv'){
  pending('替换全部自建列表？','将本机 3 个自建列表替换为备份的 2 个列表。列表专属节目单将移除，保留内置列表、收藏和历史。只演示确认流程。',done);
  return true
 }
 if(i===190&&act==='pauseGuide'){s.pausedGuide=!s.pausedGuide;paint();return true}
 if(l==='guide'&&act==='reloadGuide'){
  if(i===190)open(187);else say('已刷新本地示例，未连接节目源');return true
 }
 if(l==='guide'&&act==='manualGuide'){
  modal('匹配节目单频道',...['自动匹配','旅行频道 · 线路一','旅行频道 · 线路二'].map(name=>B(name,()=>{closeModal();if(i===190)open(187);else say('已选择 '+name)},'wide')),B('取消',closeModal,'wide'));
  return true
 }
 if(l==='parts'&&act==='accept'){
  if(!s.picked.size)return true;
  const selected=v.filter((_,k)=>s.picked.has(k)).map(x=>x.split('=')[0]);
  const message=selected.join('、')+(i===153?'。等待对方确认。':'。请核对合并范围。')+
    (!selected.includes('本地互动记录')?'':i===153?'本次将发送本地弹幕正文和模拟礼物。':'新增 16 条。将移除本机最早的 3 条互动记录。只合并记录，保留最近 2000 条，不重放、不重复结算。');
  modal(i===153?'确认发送给客厅电视？':'导入预览',E('p','',message),
    B(i===153?'允许发送':'确认合并',()=>{closeModal();done()},'wide'),B('返回选择',closeModal,'wide'));
  return true
 }
 if(act==='accept'&&blockedOwnerRestore63(s))return true;
 if(i===134&&act==='accept'&&!s.picked.size&&(!restoredExtras63(s)||s.tab))return true;
 if(l==='mirror'){
  if(act==='snapshot')saveMirrorPreview63(s,'png');
  else if(act==='movie'){
   if(s.recordAt)saveMirrorPreview63(s,'video');
   else s.recordAt=Date.now()
  }else if(act==='stopMirror'){
   if(s.recordAt)saveMirrorPreview63(s,'video');
   s.hide=true;s.big=false
  }else if(act==='clearSnapshots')s.savedMirror=[];
  else if(act==='expandMirror')s.big=!s.big;
  else if(act==='downloadMirror'){say('镜像文件预览，不创建下载');return true}
  else if(act==='play')s.hide=false;
  else return false;
  paint();return true
 }
 if(i===172&&act==='endLocalShare'){s.hide=true;paint();return true}
 if(i===203&&act.startsWith('folder')){
  s.folderHint='';
  if(act==='folderShared'){open(81);return true}
  if(act==='folderChoose'&&s.folderHost==='android')s.volumes=true;
  else if(act==='folderBack')s.volumes=false;
  else if(act==='folderCopy')s.folderHint='已复制录制目录';
  else{
   s.folderPath=act==='folderVolume'?(j===1?'/storage/DEMO':'/storage/emulated/0')+'/Android/data/PureLive/files/Movies':
     act==='folderDefault'?s.folderRoot:s.folderRoot+'/Demo';
   s.volumes=false;s.folderHint='新录制将保存在所选目录。原文件保留，自动清理已关闭。'
  }
  paint();return true
 }
 if(i===209&&act==='recordPhase'){
  s.recordPhase=((s.recordPhase||0)+1)%5;paint();
  iframeDoc.querySelector('[data-sc="recordPhase"]')?.focus({preventScroll:true});return true
 }
 if(l==='notification'&&act==='openRecording'){go(s.recordPhase>=3?'detail.recFinish':'ui.record.filters');return true}
 if(i===209&&act==='saveRecording'){
  s.recordPhase=3;paint();iframeDoc.querySelector('[data-sc="openRecording"]')?.focus({preventScroll:true});return true
 }
 if(i===91&&act==='appleKey'){
  const targets=['route.Search','ui.search.link','route.Settings','route.Favorite',
   'route.Popular','route.Areas','route.RecordPage','route.History'];
  if(targets[j])go(targets[j]);
  else if(j===8)close();
  else if(j===9&&s.roomOpen)go('route.LivePlay');
  return true
 }
 if(i===111&&act==='quick'){
  if(j<2){demoRoom.name=word;go('route.LivePlay')}else go(j===2?'route.Search':'ui.record.filters');
  return true
 }
 if(i===106&&act==='cmd'){
  if(word==='画质')go('ui.home.direct-quality');
  else if(word==='线路')go('ui.home.direct-line');
  else if(word==='弹幕设置')go('ui.chat.drawer');
  else if(word==='弹幕'){s.chatOff=!s.chatOff;paint()}
  else if(word==='暂停'||word==='播放'){s.off=!s.off;paint()}
  else if(word==='全屏')go('route.LivePlay');
  else say('已重载本地播放示例');
  return true
 }
 if(i===86&&a==='denyLan'){open(108);return true}
 if(i===108&&act==='accept'){open(86);return true}
 if(i===81&&act==='accept'){open(90);return true}
 if(i===93&&word==='界面语言'){f['界面语言']=f['界面语言']==='English'?'简体中文':'English';paint();return true}
 if(i===93&&word==='浏览'){
  f['安装目录']=f['安装目录']?.startsWith('D:')?'C:\\Apps\\PureLive Astra':'D:\\Apps\\PureLive Astra';
  paint();return true
 }
 if(i===45&&act==='one')demoRoom.desktopChoice=j;
 if([63,64,65].includes(i)&&word==='关闭'){open(61);return true}
 if(s.closeHost&&(act==='desktopMinimize'||act==='desktopExit')){
  const exit=act==='desktopExit';
  if(exit&&['convert','mirrorConvert'].includes(s.closeCase))return true;
  if(exit&&s.closeCase==='denied'){
   say('系统拒绝退出，原关闭设置已保留 · 本地演示');return true
  }
  if(s.closeCanRemember&&s.flags[frame.uiText63('记住选择')])demoRoom.desktopChoice=exit?2:1;
  demoRoom.trayHidden=!exit&&s.closeHost!=='linux'&&s.closeCase!=='noTray';
  const result=exit?(s.closeCase==='record'?'录制已保存，应用已退出':'应用已退出'):
   demoRoom.trayHidden?'已隐藏到托盘':'已最小化窗口';
  const mirror=['mirror','mixed','mirrorConvert'].includes(s.closeCase);
  close();say(result+(mirror?'，镜像录像结束':'')+' · 本地演示');return true
 }
 if(i===65&&word==='隐藏窗口'){demoRoom.trayHidden=true;close();say('预览窗口已隐藏，可从托盘菜单恢复');return true}
 if(i===65&&word==='录制中心'){demoRoom.trayHidden=false;go('route.RecordPage');return true}
 if(i===65&&word==='显示 PureLive'){demoRoom.trayHidden=false;close();say('预览窗口已恢复');return true}
 if(i===65&&word==='退出 PureLive'){open(62);return true}
 if(act==='accept'){
  if(i===93){
   const path=(f['安装目录']??v[1].split('=')[1]).trim();
   if(!/^[A-Za-z]:[\\/].+/.test(path)){say('请指定完整安装目录');return true}
   pending('确认安装位置',path+' · '+(f['界面语言']||'简体中文')+'。本地预览将模拟应用未退出的情况。',()=>open(94));return true
  }
  if(i===94){open(93);return true}
  if(l==='presets'&&!s.pagesOff){
   for(const area of ['关注','热门','分区','观看历史']){
    const mode=Number(f[area+'方式']||0);
    if(mode<3)continue;
    const val=f[area+(mode===3?'固定页数':'固定每页数量')]??(mode===3?'3':'20');
    if(!/^\d+$/.test(val)||+val<1||+val>1000){say(area+'请输入 1 至 1000 的整数');return true}
   }
  }
  if(i===109){go('route.FollowBatch');return true}
  if(l==='restore'&&s.tab===1)open(119);
  else if(i===59)open(60);
  else if([57,102].includes(i))open(58);
  else if(i===152)open(153);
  else if(i===74||i===92)go('route.LivePlay');
  else if(i===163)open(164);
  else if(i===178||i===180||i===181)open(179);
  else done();
  return true
 }
 if(act==='flag'||act==='tab'||act==='check'||act==='room') {
  if(act==='room'){go('route.LivePlay');return true}
  return false
 }
 if(act==='one'){s.index=j;if(l==='pick')paint();else done();return true}
 switch(act){
  case 'pagesToggle':s.pagesOff=!s.pagesOff;break;
  case 'pagesArea':s.pagesArea=j;break;
  case 'pagesMode':f[['关注','热门','分区','观看历史'][s.pagesArea||0]+'方式']=String(j);break;
  case 'toolSearch':open(4);return true;
  case 'star':toggle(s.follow,j);break;
  case 'importSrc':open(177);return true;
  case 'epg':{
   const day=s.tab,live=day===1&&j===4,past=day===0||day===1&&j<4;
   const playing=s.catchupRow?.day===day&&s.catchupRow?.slot===j;
   const status=playing?'回看中':live?'直播中':!past?'节目尚未开始':!j?'已超出频道回看期限':
      j===1?'此频道未声明回看规则，将尝试按节目时间播放。':'可回看';
   const buttons=[];
   if(!playing&&(past&&j>0||live&&s.catchupRow))buttons.push(
     B(live?'返回直播':j===1?'尝试回看':'播放回看',()=>{
      closeModal();if(!present||sceneSessions.get(current.key)!==s)return;
      s.catchupRow=live?null:{day,slot:j};paint()
     },'solid'));
   modal(m.epg[j],E('p','',v[day]+' · '+(j+15)+':00 – '+(j+16)+':00'),
    E('p','',status),E('p','','Studio 本地节目表示例'),...buttons,B('关闭',closeModal));return true
  }
  case 'toLive':s.catchupRow=null;s.tab=1;paint();return true;
  case 'stop':s.hide=true;break;
  case 'badge':open(194);return true;
  case 'osMenu':open(67+j);return true;
  case 'floatSize':{
   const panel=n.closest('.t63overlay');
   if(!panel||s.hide)return true;
   const unit=+panel.dataset.unit,limit=+panel.dataset.limit;
   s.z=(panel.offsetWidth>=limit-1?Math.min(160,limit):Math.min(limit,panel.offsetWidth*1.25))/unit;
   break
  }
  case 'floatOp':{
   const op=j===4?'展开':v[j];
   if(op==='返回'){previewTo('route.LivePlay');return true}
   if(op==='关闭'){close();return true}
   if(op==='收起'||op==='展开'){
    if(!s.hide){s.expandedAt=[...s.xy];s.xy=[s.xy[0]<.5?0:1,s.xy[1]]}
    else if(i===84)s.xy=[s.xy[0]<.5?0:1,s.xy[1]];
    else if(s.expandedAt)s.xy=s.expandedAt;
    s.hide=!s.hide
   }else if(op==='静音')s.mute=!s.mute;
   else if(op==='暂停')s.off=!s.off;
   break
  }
  case 'event':s.page=j;break;
  case 'swatch':f['颜色码']=word;break;
  case 'chip':case 'load':case 'font':s.index=j;break;
  case 'emptyQuery':for(const x of iframeDoc.querySelectorAll('[data-sfield]'))f[x.dataset.sfield]='';break;
  case 'val':f['自定义数值']=v[j];break;
  case 'insert':{
   const x=f['每页数量']?.trim()||'';
   if(!/^\d{1,3}$/.test(x)||+x<1||+x>100||s.sizes.includes(String(+x))){say('请输入 1 至 100 之间未用过的数量');return true}
   if(s.sizes.length>=10){say('最多保留 10 个选项');return true}
   s.sizes.push(String(+x));s.sizes.sort((a,b)=>Number(a)-Number(b));f['每页数量']='';break
  }
  case 'remove':if(s.sizes.length>1)s.sizes.splice(j,1);else say('至少保留一个选项');break;
  case 'site':if(l==='sites')done();return true;
  case 'lang':if(j===0)s.picked.clear();else if(j===1)s.picked=new Set([2,4]);else toggle(s.picked,j);break;
  case 'window':[f['宽度'],f['高度']]=v[j].split('×');break;
  case 'parent':s.folder=(s.folder||u).split('/').slice(0,-1).join('/')||'本地存储';s.fileName='';break;
  case 'file':if(word.endsWith('.json')){s.fileName=word;if(i===100)f['文件名']=word}else{s.folder=(s.folder||u)+'/'+word;s.fileName=''}break;
  case 'noteChoice':case 'linkChoice':case 'ownerConflict':case 'repeatImport':s.flags[act]=!s.flags[act];break;
  case 'pickAll':{
   const ordinary=frame.ordinaryParts63(v),clear=ordinary.every(k=>s.picked.has(k));
   for(const k of ordinary)if(clear)s.picked.delete(k);else s.picked.add(k);
   break
  }
  case 'preset':s.tab=j;break;
  case 'zoom':s.z=s.z===1?2:1;break;
  case 'acc':s.index=j;break;
  case 'drop':pending('移除此账号？','仅影响本次预览中的已保存账号。',()=>{s.hidden.add(j);paint()});return true;
  case 'newQr':s.reloaded=true;break;
  case 'receiverKey':{
   const pressed=n.closest('[data-rkey]')?.dataset.rkey;
   if(!pressed)return true;
   if(pressed==='enterList'){previewPlaylistInput63();return true}
   previewReceiverKey63(s,pressed);paint();
   iframeDoc.querySelector('[data-rkey="'+pressed+'"]')?.focus({preventScroll:true});
   return true
  }
  case 'key':s.last=word;break;
  case 'enable':s.reloaded=true;break;
  case 'play':s.off=!s.off;break;
  default:{
   if(word==='取消并返回登录方式'){go('route.BiliBiliQRLogin');return true}
   if(i===150){
    const link={'备份与恢复':'route.Backup','旧版数据迁移':'route.UserManage','WebDAV 云端备份':'route.WebDavPage','局域网设备同步':'route.RemoteSync','平台账号':'route.SettingsAccount'}[word];
    if(link){go(link);return true}
   }
   if(word==='取消'||word==='收起'||word==='关闭'){close();return true}
   if(word==='清空'){f[i===186?'User-Agent':'登录信息']=''}
   else if(word==='选择图片'){s.tick++;s.wallPreview='home'}
   else if(word==='恢复默认'&&l==='type')s.fields={};
   else if(word==='保存我的方案'){demoRoom.toolPlan=s.index;say('方案已保存在预览会话中')}
   else if(word==='应用我的方案')s.index=demoRoom.toolPlan??0;
   else if(word==='重置'&&l==='templates')s.index=0;
   else if(word==='使用说明'||word==='预览操作菜单')s.about=!s.about;
   else if(word==='文字滚动'){const modes=['不滚动','仅主播名','仅已播时长'];f['滚动']=modes[(modes.indexOf(f['滚动']||'不滚动')+1)%3]}
   else if(word==='置顶'||word==='取消置顶')s.flags['顶置']=!s.flags['顶置'];
   else if(word==='播放'||word==='暂停'||word==='继续播放')s.off=!s.off;
   else if(word==='停止观看'||word==='停止查看'||word==='停止共享')s.hide=true;
   else if(word==='下一段'||word==='上一段')s.page=Math.max(-1,Math.min(1,s.page+(word==='下一段'?1:-1)));
   else if(word==='撤销配对')s.reloaded=true;
   else if(word==='取消等待'){s.hidden.add(1);s.tab=0;say('已取消此房间的等待任务')}
   else if(i===212&&word==='重试'){open(195);return true}
   else {
    let dest=m.go[i+word]||m.go[word];
    const k=word==='发送到电视'?167:word==='连接'?(i===169?170:160):word==='下载'&&l==='releases'?57:0;
    if(k)open(k);else if(dest)go(dest);else say(word+' · 预览不调用系统或外部服务');
    return true
   }
  }
 }
 paint();return true
}
