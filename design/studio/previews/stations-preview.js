// Local sessions are scoped to a board, including the device and entry state.
const stationSessions=new Map();
let nextBaiduPreview=false,nextYouTubeCard=null;
const ytPreviewFollows63=new Set();
function selectYouTubeCard63(card){
 nextYouTubeCard=card;previewTo('site.youtube')
}
function openBaiduPreview63(){
 nextBaiduPreview=true;previewTo('site.baidulive')
}
function stationBili63(s,requested){
 const pref=prefDraft(),sample=s.biliCase||'paired';
 const prefer=!!pref['setting.bilibili_raw'],codec=pref['setting.preferred_codec']||'H.264';
 const remember=pref['setting.remember_room_playback']!==false;
 const details=!!pref['setting.playback_line_details'];
 if(!remember)delete s.biliPicked;
 const signature=JSON.stringify([sample,prefer,codec,remember,details]);
 if(!requested&&signature===s.biliSignature)return;
 if(s.biliDetails!==details){s.showLineInfo=details;s.biliDetails=details}
 s.media=frame.biliMedia63(sample,prefer,codec);
 s.biliSignature=signature;s.dirty=true;
 s.quality=['downgrade','standard'].includes(sample)?'超清':requested||s.quality;
 const tier=s.media.qualities.indexOf(s.quality);
 const items=s.media.routes[tier]||[];
 s.line=Math.max(1,items.findIndex(r=>r.id===s.biliPicked?.[s.quality])+1)
}
function enterStation(){
 if(!present||!iframeDoc.querySelector('.station63'))return;
 let s=stationSessions.get(current.key);
 if(!s){s=frame.stationState63();stationSessions.set(current.key,s)}
 if(s.code==='bilibili')stationBili63(s);
 if(demoRoom.publicStation?.site===s.code){
  const {card}=demoRoom.publicStation;
  delete demoRoom.publicStation;
  if(s.showIndex!==card.showIndex||s.title!==card.title||s.host!==card.host){
   clearTimeout(s.localTimer);
   s=Object.assign(frame.stationState63(),card,{dirty:true});
   stationSessions.set(current.key,s)
  }
 }
 if(s.code==='youtube'&&nextYouTubeCard){
  const card=nextYouTubeCard;nextYouTubeCard=null;
  if(s.showIndex!==card.showIndex||s.preview||s.title!==card.title||s.ytOwner!==card.ytOwner){
   s=Object.assign(frame.stationState63(),card,{dirty:true,following:ytPreviewFollows63.has(card.ytOwner)});
   stationSessions.set(current.key,s)
  }
  s.following=ytPreviewFollows63.has(card.ytOwner)
 }
 if(s.code==='baidulive'&&nextBaiduPreview){
  nextBaiduPreview=false;
  s=frame.stationState63();s.preview=true;s.ready=false;s.dirty=true;
  s.title='海岸线特别报道';s.host='海岸新闻';
  stationSessions.set(current.key,s)
 } else if(s.code==='baidulive'&&s.preview){
  s=frame.stationState63();s.dirty=true;
  stationSessions.set(current.key,s)
 }
 stationDraw(s,'',s.dirty)
}
function stationDraw(s,focus='',again=true){
 const app=iframeDoc.querySelector('#app');
 if(again){
  s.dirty=true;app.innerHTML=frame.clientStation63(s);
  for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media)
 }
 frame.livePlacement63(app,prefDraft());
 if(!s.voice&&!s.guide)bindLiveRuler63(app,s);
 for(const n of demoTargets()){
  n.tabIndex=0;n.setAttribute('role','button');n.style.cursor='pointer';
  if(n.matches('.stTap'))n.setAttribute('aria-label',s.hidden?'显示播放控件':'隐藏播放控件')
 }
 const list=app.querySelector('.stChat');
 if(list){
  const jump=app.querySelector('.stLatest63');
  const edge=()=>Math.max(0,list.scrollHeight-list.clientHeight);
  list.scrollTop=jump&&s.readHold63?Math.min(edge(),s.offset63??list.querySelectorAll('.stMsg')[9]?.offsetTop??0):edge();
  if(jump){
   jump.tabIndex=0;jump.setAttribute('role','button');jump.setAttribute('aria-label','回到最新');
   list.onscroll=()=>{
    if(!list.isConnected||!present||stationSessions.get(current.key)!==s)return;
    const away=edge()-list.scrollTop>24;
    if(away&&s.readHold63)s.offset63=list.scrollTop;
    if(!away&&s.readHold63){s.readHold63=false;stationDraw(s);return}
    jump.parentElement.classList.toggle('stHeld63',away)
   }
  }
 }
 const input=app.querySelector('.stDraft');
 if(input){
  input.contentEditable='plaintext-only';input.setAttribute('role','textbox');input.setAttribute('aria-label','本地弹幕，仅自己可见');
  input.textContent=s.draft||'';
  const send=app.querySelector('.stSend');
  const sync=()=>{
   if(!input.composing)s.draft=input.textContent;
   const ready=!input.composing&&Boolean(s.draft?.trim());
   if(send){
    send.innerHTML=frame.mediaGlyph(ready?'sendActive':'send',22);
    send.setAttribute('aria-disabled',String(!ready))
   }
  };
  input.oninput=()=>{s.dirty=true;sync()};
  input.oncompositionstart=()=>{input.composing=true;sync()};
  input.oncompositionend=()=>{input.composing=false;sync()};
  sync();
  input.onkeydown=e=>{
   if(e.isComposing)return;
   if(e.key==='Enter'){e.preventDefault();e.stopPropagation();stationSend(s,input.textContent)}
   if(e.key==='Escape'&&input.textContent){e.preventDefault();e.stopPropagation();input.textContent=s.draft='';sync()}
  }
 }
 const target=(focus&&app.querySelector(focus))||app.querySelector('.tvfocus');
 if(target)demoFocus(target)
}
function stationSend(s,value){
 const text=localText63(value);
 if(!text){iframeDoc.querySelector('.stDraft')?.focus();return}
 s.messages.push(text);s.draft='';s.marked=false;
 s.localUntil=Date.now()+4000;
 clearTimeout(s.localTimer);
 const owner=current.key,expires=s.localUntil;
 s.localTimer=setTimeout(()=>{
  if(s.localUntil!==expires)return;
  s.localUntil=0;
  if(present&&current.key===owner&&stationSessions.get(owner)===s){
   iframeDoc.querySelector('.station63 .stLocalLine')?.remove()
  }
 },4000);
 stationDraw(s,s.expanded?'.stQuick':'.stDraft')
}
function stLiveGuide63(s){
 delete s.guidePlaying;s.title='风光频道 · 云端之城';s.paused=false;s.guidePast=false
}
function stGuidePopup63(s,at){
 const key=current.key;
 const choose=(name,fn)=>B(name,()=>{
  closeModal();
  if(present&&key===current.key&&stationSessions.get(key)===s)fn()
 });
 const draw=()=>stationDraw(s,'.stGuideButton,.st-extra');
 const rows=frame.stSampleGuide63(s);
 if(at==='bind'){
  const names=['自动匹配','风光频道 · 家庭电视','风光频道 · 本地节目单'];
  modal('匹配节目单频道',...names.map(name=>choose(name,()=>{
   s.guideStation=name===names[0]?'':name;s.programs=true;draw()
  })),choose('取消',draw));return
 }
 const row=rows[at];
 if(row){
  const start=at===1&&s.guidePlaying!==1,live=at===2&&s.guidePlaying!=null;
  const status=start?'此频道未声明回看规则，将尝试按节目时间播放。':row.state;
  const actions=[];
  if(start||live)actions.push(choose(start?'尝试回看':'返回直播',()=>{
   if(start){s.guidePlaying=at;s.title='回看中 · '+row.name;s.paused=false}
   else stLiveGuide63(s);
   draw()
  }));
  modal(row.name,E('p','',row.start+' – '+row.end+' · '+status),
    E('p','','Studio 本地示例'),...actions,choose('关闭',draw));return
 }
 modal('频道节目单',E('p','',s.programs?'今天 · 风光频道 · 本地示例':'还没有节目单'),
   ...(s.programs?rows.map(r=>choose(r.start+' · '+r.name+' · '+r.state,()=>stGuidePopup63(s,r.index))):[]),
   choose('手动匹配',()=>stGuidePopup63(s,'bind')),
   choose(s.programs?'更新示例':'导入节目单示例',()=>{s.programs=true;draw();stGuidePopup63(s)}),
   choose('关闭',draw))
}
function stationBack(){
 const s=stationSessions.get(current.key);if(!s)return false;
 if(s.locked)s.locked=false;
 else if(s.hidden)s.hidden=false;
 else if(s.expanded)s.expanded=false;
 else if(s.guide&&s.guidePlaying!=null)stLiveGuide63(s);
 else return false;
 stationDraw(s);return true
}
function stationAction(n){
 const s=stationSessions.get(current.key);
 if(!s||!n.closest('.station63'))return false;
 if(n.matches('.stLatest63')){
  s.readHold63=false;stationDraw(s);
  const list=iframeDoc.querySelector('.stChat');
  if(list){list.tabIndex=-1;list.focus({preventScroll:true})}
  return true
 }
 const key=current.key;
 const menu=(title,values,fn)=>modal(title,...values.map(text=>B(text,()=>{closeModal();if(present&&key===current.key)fn(text)})));
 const guide=()=>stGuidePopup63(s);
 const load=()=>{
  const turn=s.loadTurn=(s.loadTurn||0)+1;
  s.stage='loading';stationDraw(s);
  setTimeout(()=>{
   if(turn!==s.loadTurn||stationSessions.get(key)!==s)return;
   s.stage='main';
   if(s.code==='kilakila')s.ready=true;
   if(present&&current.key===key)stationDraw(s)
  },560)
 };
 const count=()=>s.media?.counts[s.media.qualities.indexOf(s.quality)]??3;
 const lines=()=>{
  const entries=Array.from({length:count()},(_,i)=>(s.guide?'频道源 ':'线路 ')+(i+1));
  const level=s.media?.qualities.indexOf(s.quality);
  const formats=s.media?.byLevel?.[level]??s.media?.formats;
  const tracks=s.media?.tracks?.[level];
  const names=entries.map((entry,i)=>entry+(tracks?.[i]?' · '+tracks[i]:'')+
    (s.showLineInfo&&formats?.[i]?' · '+formats[i]:''));
  const pick=names.map((name,i)=>B(name,()=>{
    closeModal();if(!present||key!==current.key)return;
    s.line=i+1;
    if(s.code==='bilibili'&&prefDraft()['setting.remember_room_playback']!==false){
     s.biliPicked??={};s.biliPicked[s.quality]=s.media.routes[level][i].id
    }
    if(s.guide){s.quality=entries[i];stLiveGuide63(s)}load()
  }));
  if(formats)pick.push(B(s.showLineInfo?'隐藏线路详情':'显示线路详情',()=>{
   if(!present||key!==current.key)return;
   closeModal();s.showLineInfo=!s.showLineInfo;lines()
  }));
  modal(s.guide?'选择频道源':'切换线路',...pick)
 };
 const publicRoom=['tiktok','jdlive'].includes(s.code);
 const publicStep=phase=>{
  s.loadTurn=(s.loadTurn||0)+1;s.stage='main';
  const previous=s.publicPhase??(s.ready?'incoming':'waiting');
  const interrupted=p=>['lost','serverClosed'].includes(p);
  if(interrupted(phase)&&!interrupted(previous)&&!s.keepPublicRows){
   s.publicHistory=['counts','changed','unknown'].includes(previous)?null:previous
  }
  s.keepPublicRows=false;
  s.publicPhase=phase;
  s.readHold63=phase==='reading';
  delete s.recalled63;delete s.offset63;
  s.ready=!interrupted(phase)&&!['waiting','counts','jdTail','jdRetracted','changed','unknown','jdUpcoming','jdPaused','jdMissing','jdEnded'].includes(phase);
  s.marked=false;s.joining=false;s.joinTurn=(s.joinTurn||0)+1;
  stationDraw(s,phase==='reading'?'.stLatest63':['jdPaused','jdMissing','jdUpcoming','jdEnded'].includes(phase)?'.stJdRetry,.stReplay':'.stPublicSample')
 };
 if(publicRoom&&n.matches('.stPublicSample,.st-options,.stMore')){
  const steps=new Map([['只收到聊天区快照','waiting'],['收到一条无昵称的留言','incoming'],
   ['同一条留言同时出现在实时消息和列表','paired'],['连续两条同文留言','twice'],
   ['刷新列表，保留已有留言','reloaded'],['撤回该条留言','removed'],['切换到其他场次','changed']]);
  steps.set('在线人数为零','zero');steps.set('刷新列表后在线字段消失','noMetric');
  steps.set('翻看旧留言时收到 3 条新消息','reading');
  if(s.readHold63&&s.recalled63==null)steps.set('撤回阅读位置的留言','recallReading');
  steps.set(s.code==='jdlive'?'累计仍增长，在线人数已过期':'列表继续更新，在线人数已过期','staleCount');
  steps.set('先撤回，后收到原文','removedFirst');
  steps.set('先有快照，后收到同文新消息','afterHistory');
  if(s.code==='jdlive'){
   steps.set('只读到页面人数，还没有推送','counts');
   steps.set('收到本场实时统计，暂无留言','jdFeedReady');
   steps.set('直播结束前收到最后一条留言','jdLastRow');
   steps.set('最后一条留言撤回后立即关播','jdRetracted');
   steps.set('同场只有点赞，统计已经过期','jdQuiet');
   steps.set('场次预告','jdUpcoming');steps.set('主播暂停直播','jdPaused');
   steps.set('开播但没有公开线路','jdMissing');steps.set('直播结束，公屏未关闭','jdEnded');
   steps.set('核对 HLS 时同一场次转为回放','jdReplaced');
   steps.set('清单结束，复查仍只返回已结束线路','jdRetired')
  }
  steps.set('网页换线，旧连接延迟关闭','handoff');
  steps.set('连接断开，聊天区仍可见','lost');
  if(s.code==='tiktok'){
   steps.set('进房成功，暂无新留言','entered');
   steps.set('收到进房确认，消息字段省略','emptyEntry');
   steps.set('服务器主动关闭弹幕','serverClosed');
   steps.set('房号不变，暂时查不到场次','unknown')
  }
  const actions=[...steps.keys(),'弹幕设置'];
  if(s.code==='tiktok')actions.push('旧版画质与线路偏好');
  if(s.supported)actions.push('查看主播回放');
  menu(s.name+' · Studio 公屏演示',[...actions,'更多设置'],next=>{
   if(next==='更多设置'){previewTo('ui.room.menu');return}
   if(next==='查看主播回放'){previewReplayShelf63(s.p);return}
   if(next==='弹幕设置'){previewTo('ui.chat.look');return}
   if(next==='旧版画质与线路偏好'&&s.code==='tiktok'){
    const variants=['旧版 720p · H.265','旧版 720p · H.265 · HLS','旧版 H.265，后来手选 H.264 · HLS'];
    menu('恢复 720p 偏好 · 离线示例',variants,label=>{
     if(!present||current.key!==key||stationSessions.get(key)!==s)return;
     const codec=label===variants[2]?'H.264':'H.265',format=label===variants[0]?'FLV':'HLS';
     const level=s.media.qualities.indexOf('720p');
     const index=s.media.byLevel?.[level]?.indexOf(format+' · '+codec)??-1;
     if(index<0)return;
     s.quality='720p';s.line=index+1;
     s.stage='main';s.loadTurn=(s.loadTurn||0)+1;
     stationDraw(s,'.st-lines,.stChoose');
     say('720p · '+format+' · '+codec+' · 线路 '+s.line)
    });
    return
   }
   const phase=steps.get(next);
   if(!phase)return;
   if(phase==='recallReading'){
    if(!s.readHold63||stationSessions.get(key)!==s)return;
    const list=iframeDoc.querySelector('.stChat');
    if(!list)return;
    const bounds=list.getBoundingClientRect();
    const rows=[...list.querySelectorAll('.stLines>.stMsg:not(.stPublicNote)')].slice(0,42);
    const first=rows.findIndex(row=>row.getBoundingClientRect().top>=bounds.top);
    s.recalled63=first<0?rows.length-1:first;
    s.offset63=list.scrollTop;
    stationDraw(s,'.stLatest63');say('已隐藏原文，阅读位置与未读数保留');return
   }
   if(phase==='emptyEntry'){
    publicStep('entered');say('进房已经确认，当前仍没有新留言。');return
   }
   if(phase==='jdRetracted'){
    publicStep(phase);say('先处理明确撤回，再结束公屏。普通列表滚动不会触发撤回。');return
   }
   if(phase==='jdQuiet'){
    publicStep(phase);say('仅维持已确认的本场连接，不生成留言，也不保留过期人数。');return
   }
   if(phase==='jdLastRow'){
    publicStep('jdTail');say('最后一条留言已保留，结束后收到的消息不再显示。');return
   }
   if(phase==='jdRetired'){
    publicStep('jdMissing');say('复查后没有新的可用线路，已停止使用原场次的 FLV。');return
   }
   if(phase==='jdReplaced'){
    publicStep('jdEnded');say('已结束本场直播，舍弃旧线路。可在主播回放中选择录像。');return
   }
   if(phase==='reloaded'&&s.publicPhase==='removed'){
    say('已撤回的留言不会再次显示');return
   }
   publicStep(phase);
   const result={reading:'列表暂停跟随，画面继续播放。点击留言可模拟撤回，点击下箭头回到最新',
    staleCount:'已清除过期读数，其他更新继续显示',zero:'明确的零会保留',noMetric:'清除失效的在线数，保留新页面提供的累计值',
    removedFirst:'原文晚于撤回到达，列表和画面均不再显示',
    afterHistory:'快照留在列表，只有新消息飞过一次',paired:'同一条只显示一次',twice:'两次独立发送，列表各保留一条',
    counts:'区分在线和累计人数，仍然等待新留言',reloaded:'快照不会重复飞过画面',changed:'停止接收其他场次，不影响本地消息',
    entered:'进房确认已到，没有虚构留言',handoff:'新连接继续接收，忽略旧连接关闭',
    serverClosed:'停止自动重试，仍可手动重连。视频继续播放',lost:'保留本场留言，按设置重试'};
   say((result[phase]||next)+' · 本地演示')
  })
 }
 else if(['kilakila','liveme'].includes(s.code)&&n.matches('.stMore,.st-options')){
  const same='同一场次续接',next='同一主播已重新开播',wrong='返回其他主播',more='更多设置';
  const local=s.code==='liveme';
  const found=local?'旧场次在本机有唯一记录':'分享页给出了直播场次';
  const missing=local?'未查到旧场次归属':'分享页的目标相互冲突';
  const linked='本机无记录，官方分享给出主播',stale='页面仅给短号，已换场';
  const author='分享页只声明唯一主播',structured='直播页给出了场次与作者';
  const graph='直播和作者分别声明',otherRank='排名改变，另一页仍有本场线路';
    const web='从分享网页确认主播',orders=s.kilaOrders?'收起独立礼物示例':'同一人送出两笔同名礼物';
  const paged='旧页超时，在首页找到同场线路',delayed='主播资料较慢，已核实本场线路',restricted='加载期间当前场次变为受限';
  const ended='旧场次的结束消息晚到',ambiguous='同一短号指向了两位主播';
  menu(s.name+' · Studio 本地恢复演示',[same,next,found,web,...(local?[linked,stale,delayed,paged,otherRank,restricted,ended,ambiguous]:[author,structured,graph,orders]),missing,wrong,more],action=>{
   if(action===more){previewTo('ui.room.menu');return}
   if(action===web){
    sharedPageSample63(s.code,()=>{
     if(stationSessions.get(key)!==s)return;
     s.shareProblem='';load();say('已确认主播，重新读取当前场次。仅演示本地状态。')
    });return
   }
   s.shareProblem='';
   if(!local&&action===graph){
    load();say('本地示例 · 只读取本页明确关联的场次与作者，忽略其他推荐。');return
   }
   if(local&&action===otherRank){
    const level=s.quality;
    load();say('本地示例 · 最近推荐页没有可用线路，另一页已重新核对同一主播、场次及 '+level+' 档。');return
   }
   if(!local&&action===structured){
    load();say('本地示例 · 场次和作者一致，忽略页面里的其他推荐。');return
   }
   if(!local&&action===author){
        load();say('本地示例 · 官方分享页给出了唯一主播，按主播查找当前直播。');return
      }
      if(!local&&action===orders){
    s.kilaOrders=!s.kilaOrders;s.ready=true;s.marked=false;
    stationDraw(s,'.stMore,.st-options');
    say(s.kilaOrders?'两笔单号不同的礼物各显示一条。':'已收起示例');return
   }
   if(local&&action===ended){
    s.originalTitle??=s.title;s.showNumber=Math.max(2,s.showNumber||1);
    s.title=s.originalTitle+' · 第 '+s.showNumber+' 场';
    s.stage='main';s.loadTurn=(s.loadTurn||0)+1;
    stationDraw(s,'.stMore,.st-options');say('已确认新场次，忽略旧场次的下播消息');return
   }
   if(local&&action===ambiguous){
    s.loadTurn=(s.loadTurn||0)+1;s.stage='error';s.shareProblem='LiveMe 用户信息不匹配';
    stationDraw(s,'.stRetry');say('本地示例 · 不采用冲突的房间资料或迟到线路');return
   }
   if(local&&action===paged){
    const level=s.quality;
    load();say('本地示例 · 旧页已超时，使用首页核对过的同场 '+level+' 线路。');return
   }
   if(local&&action===delayed){
    say('同场线路已确认，资料仍在读取中。');load();return
   }
   if(local&&action===restricted){
    s.loadTurn=(s.loadTurn||0)+1;s.stage='error';
    s.shareProblem='当前场次已受限，停止交付旧线路';stationDraw(s,'.stRetry');say(s.shareProblem);return
   }
   if(action===missing||action===stale){
    s.shareProblem=local?'暂未核实此 LiveMe 场次所属的主播':'未识别直播间链接，请检查原始地址或分享内容';
    s.loadTurn=(s.loadTurn||0)+1;s.stage='error';stationDraw(s,'.stRetry');
    say(s.shareProblem);return
   }
   if(action===linked){
    say('主播和短号核对一致，按当前场次重新查询。旧页不提供播放地址。');
    load();return
   }
   if(action===found){
    say(local?'已核对旧场次的主播与短号，重新查询当前直播':'已核对分享页与主播归属');
    load();return
   }
   if(action===wrong){
    s.loadTurn=(s.loadTurn||0)+1;s.stage='error';stationDraw(s);
    say('主播身份不符，已停止恢复');return
   }
   if(action===next){
    s.originalTitle??=s.title;s.showNumber=(s.showNumber||1)+1;
    s.title=s.originalTitle+' · 第 '+s.showNumber+' 场';
    s.localUntil=0;clearTimeout(s.localTimer);
    s.marked=false;
    say('同主播新场次 · 保留本机消息，重置本场互动')
   }else say('同一场次 · 保留本场互动');
   load()
  })
 }
 else if(s.code==='bilibili'&&n.matches('.stMore,.st-options')){
  const modes={'原画候选和转码同时返回':'paired','全部线路有转码标记':'converted',
   '单一线路，无来源标记':'unknown','申请原画，实返超清 720p':'downgrade',
   '额外编码超时，回退 H.264':'standard'};
  const settings=prefDraft();
  const toggle=settings['setting.bilibili_raw']?'关闭原画优先':'开启原画优先';
  menu('哔哩哔哩 · Studio 线路演示',['播放信息','查看主播回放','切换线路',toggle,...Object.keys(modes),'清除本次选线','更多设置'],action=>{
   if(action==='更多设置'){previewTo('ui.room.menu');return}
   if(action==='查看主播回放'){previewReplayShelf63(s.p);return}
   if(action==='切换线路'){lines();return}
   if(action==='播放信息'){
    const route=s.media.routes[s.media.qualities.indexOf(s.quality)][s.line-1];
    demoRoom.biliMetrics={key,quality:s.quality,line:s.line,route,sample:s.biliCase||'paired'};
    previewTo('ui.room.info');return
   }
   if(action===toggle)settings['setting.bilibili_raw']=!settings['setting.bilibili_raw'];
   else if(action==='清除本次选线')delete s.biliPicked;
   else s.biliCase=modes[action];
   stationBili63(s,modes[action]?'原画':s.quality);
   stationDraw(s,'.st-quality');
   say(s.biliCase==='standard'?'额外查询超时，保留超清的 6 条 H.264 线路 · 本地演示':
    s.biliCase==='downgrade'?'平台实际返回 超清 · 1280 × 720':
    s.biliCase==='unknown'?'缺少来源标记，保留普通线路':
    s.biliCase==='converted'?'没有原画候选，保留平台线路':'优先保留手动线路和指定编码 · 本地演示')
  })
 }
 else if(s.code==='cc'&&n.matches('.stCcReceipt,.st-options,.stMore')){
  const names=s.ccAnonymous?'显示示例昵称':'隐藏示例昵称';
  const base=s.ccRaised?4:3,stage=s.ccReceipt||0;
 const next=['同一笔补全名称和批次，仍为 ×'+base,'同批次再送 2 个，合计 ×'+(base+2),'超过 5 秒后开启下一轮','重置礼物示例'][stage];
 const revise='首笔从 3 更正为 4，只增加 1 个';
  const singles=s.ccSingles?'返回连击示例':'查看两笔独立礼物';
  const rerun=s.ccRerun?'切换到直播示例':'切换到重播示例';
  const first=s.ccFirstNamed?'重置独立礼物':'仅补第一笔的名称';
  const switcher='同一秒切换频道',failover='当前线路断开，重取同档备用线路',old='旧频道的消息晚到';
  const items=[s.ccSingles?first:next,...(!s.ccSingles&&!s.ccRaised&&stage<3?[revise]:[]),
  '重复投递同一笔',singles,rerun,switcher,old,'同一主播收到其他频道的礼物',failover,names,'播放信息','弹幕设置','更多设置'];
  menu('网易 CC · 本地演示',items,action=>{
   if(action===switcher){
    const fresh=frame.stationState63();
    s.ccOther=!s.ccOther;s.host=s.ccOther?'海风电台':fresh.host;
    s.title=s.ccOther?'夜航 · 新频道':fresh.title;
    s.greeting=s.ccOther?'新频道见':fresh.greeting;
    s.ccJustChanged=true;s.ccRerun=false;s.ccReceipt=0;s.ccFirstNamed=false;s.ccRaised=false;s.ccSingles=false;
    s.marked=false;s.stage='main';s.line=1;s.ready=true;
    s.loadTurn=(s.loadTurn||0)+1;
    stationDraw(s,'.stCcReceipt');say('主播与频道改变，已退出上一场公屏');return
   }
   if(action===old){say('旧场消息已丢弃，本场数量保持不变');return}
   if(action==='同一主播收到其他频道的礼物'){
    say('频道不符，本场礼物数量和名称保持不变。');return
   }
   if(action===failover){
    const count=s.media.counts[s.media.qualities.indexOf(s.quality)]||1;
    if(count<2){say('此档没有其他可用线路');return}
    s.line=s.line===1?2:1;
    stationDraw(s,'.stMore,.st-options');say(s.quality+' · 同档续接线路 '+s.line);return
   }
   if(action==='更多设置'){previewTo('ui.room.menu');return}
   if(action==='弹幕设置'){previewTo('ui.chat.look');return}
   if(action==='播放信息'){
    demoRoom.ccMetrics={key,quality:s.quality,line:s.line};previewTo('ui.room.info');return
   }
   s.ccJustChanged=false;
   if(action===singles){s.ccSingles=!s.ccSingles;s.ccFirstNamed=false}
  else if(action===revise){s.ccRaised=true;say('收到首笔修正，列表增加 1 个，重复旧投递不减量。')}
   else if(action===first){s.ccFirstNamed=!s.ccFirstNamed;say('两笔分别为 ×3 和 ×2，不合并数量。')}
   else if(action===rerun){s.ccRerun=!s.ccRerun;s.ccReceipt=0;s.ccSingles=false;s.ccRaised=false}
   else if(action===names)s.ccAnonymous=!s.ccAnonymous;
   else if(action===next){
   s.ccReceipt=(stage+1)%4;
   if(!s.ccReceipt)s.ccRaised=false;
   if(s.ccReceipt===1)say('同一投递补齐批次和名称，数量不变，仍从首笔开始计时。')
  }
   else say('投递编号相同，已保留原数量。');
   s.marked=false;stationDraw(s,'.stCcReceipt');
   if(!iframeDoc.querySelector('.stCcReceipt')){
    const qty=(s.ccRaised?4:3)+(s.ccReceipt>=2?2:0);
   const label=s.ccSingles?(s.ccFirstNamed?'星光':'礼物 708')+' ×3 和另一笔礼物 708 ×2':
    (s.ccReceipt?'星光':'礼物 708')+' ×'+qty+(s.ccReceipt===3?' 和新一轮 ×1':'');
    say('Studio · '+label+'，单价未知，仅更新列表')
   }
  })
 }
 else if(s.code==='xiaohongshu'&&n.matches('.stRedSample,.stMore,.st-options,.stChatPrefs')){
  const presence=s.redPresence?'关闭小红书观众活动':'开启小红书观众活动';
  const gift=s.redGift&&!s.redUnpriced?'重置礼物示例':'演示下一轮礼物 ×10';
  const price=s.redUnpriced?'恢复已标价礼物':'演示总价超出精确范围';
  const extras=['播放信息','弹幕设置','更多设置'];
  menu('小红书 · Studio 本地演示',n.matches('.stRedSample')?[gift,price,presence,...extras]:[...extras,presence,gift,price],action=>{
   if(action==='更多设置'){previewTo('ui.room.menu');return}
   if(action==='弹幕设置'){previewTo('ui.chat.look');return}
   if(action==='播放信息'){demoRoom.redMetrics=key;previewTo('ui.room.info');return}
   if(action===presence)s.redPresence=!s.redPresence;
   else if(action===price){
    s.redUnpriced=!s.redUnpriced;
    if(s.redUnpriced)say('保留 ×2，列表和录制文件都省略不确定的金额')
   }else{s.redGift=s.redUnpriced||!s.redGift;s.redUnpriced=false}
   s.ready=true;s.marked=false;
   stationDraw(s,'.stRedSample');
   if(s.stage==='loading'||s.stage==='error')say('恢复示例连接后显示')
  })
 }
 else if(n.matches('.stYouTubeSample')&&s.code==='youtube'){
  const entries=s.ytDeleted?['恢复示例留言']:
    [s.ytExpired?'重新演示置顶':'模拟置顶到期，保留本场历史','撤回这条醒目留言'];
  const viewers='刷新实时人数',connection=s.ytRetry?'恢复当前场次的聊天':'模拟临时连接中断';
  menu('YouTube · 本场留言演示',[...entries,viewers,connection],choice=>{
   if(choice===viewers){
    s.ytViewers=s.ytViewers===152?128:152;
    stationDraw(s,'.stMember63');say('本地示例 · 在线 '+s.ytViewers+'，累计观看不参与刷新');return
   }
   if(choice===connection){
    s.ytRetry=!s.ytRetry;stationDraw(s,'.stMember63');
    say(s.ytRetry?'保留当前留言，稍后重试':'已恢复同一场次，保留原来的撤回状态');return
   }
   if(s.ytDeleted)s.ytDeleted=s.ytExpired=false;
   else if(choice===entries[0])s.ytExpired=!s.ytExpired;
   else s.ytDeleted=true;
   stationDraw(s,s.ytDeleted?'.stMember63':'.stYouTubePaid')
  })
 }
 else if(n.matches('.stDouyuSample')&&s.code==='douyu'){
  const hide=s.dyHidden?'恢复昵称和头像':'隐藏昵称和头像';
  const pay=s.dySecond?'恢复同一笔留言':'两笔无编号的相同留言';
  const gift=s.dyOther?'移除第二位送礼人':'另一人接着送出同款礼物';
  menu('斗鱼 · 本地消息演示',[hide,pay,gift,'同一笔留言再次到达'],choice=>{
   if(choice===hide)s.dyHidden=!s.dyHidden;
   else if(choice===pay){s.dySecond=!s.dySecond;s.marked=true}
   else if(choice===gift){s.dyOther=!s.dyOther;s.marked=false}
   else {s.dySecond=false;s.marked=true;say('同一笔购买只保留一条醒目留言')}
   stationDraw(s,choice===gift?'.stGift63':'.stQuestion63')
  })
 }
 else if(n.matches('.stTwitchSample')&&s.code==='twitch'){
  const entries=s.twitchRemoved?['恢复示例消息']:
    [s.noTwitchGift?'显示礼物':'隐藏礼物，保留原文',s.noTwitchPicture?'恢复表情图片':'模拟表情加载失败','撤回这条 Bits 消息'];
  const auth='Twitch 弹幕授权',fallback=s.twDenied?'恢复默认示例':'模拟弹幕授权失效';
  menu('Twitch · 本地消息演示',[...entries,auth,fallback],choice=>{
   if(choice===auth){previewTo('route.TwitchCookie');return}
   if(choice===fallback){
    s.twDenied=!s.twDenied;s.marked=false;
    stationDraw(s,s.twDenied?'.stTwGuest':'.stNotice63');return
   }
   if(s.twitchRemoved)s.twitchRemoved=s.noTwitchGift=s.noTwitchPicture=false;
   else if(choice===entries[0])s.noTwitchGift=!s.noTwitchGift;
   else if(choice===entries[1])s.noTwitchPicture=!s.noTwitchPicture;
   else s.twitchRemoved=true;
   stationDraw(s,s.twitchRemoved||s.marked?'.stMember63':'.stCheer63')
  })
 }
 else if(n.matches('.stSend')){
  const field=iframeDoc.querySelector('.stDraft');
  if(field&&!field.composing)stationSend(s,field.textContent)
 }
 else if(n.matches('.stQuick')){
  quickMessage63(s,value=>{
   if(stationSessions.get(key)!==s)return false;
   stationSend(s,value)
  })
 }
 else if(s.guide&&n.matches('.stBindGuide'))stGuidePopup63(s,'bind');
 else if(s.guide&&n.matches('.stGuidePast')){s.guidePast=!s.guidePast;stationDraw(s,'.stGuidePast')}
 else if(s.guide&&n.matches('.stGuideLive')){stLiveGuide63(s);stationDraw(s,'.stGuidePast')}
 else if(s.guide&&n.matches('.stProgrammeChoice'))stGuidePopup63(s,Number(n.dataset.program));
 else if(n.matches('.stImport,.stGuideRefresh')){s.programs=true;stationDraw(s,'.stGuidePast,.stGuideLive')}
 else if(n.matches('.stGuideButton')||n.matches('.st-extra')&&s.guide)guide();
 else if(s.code==='jdlive'&&n.matches('.stJdRetry')){
  // A valid retry restores the same programme, never another shop or
  // an archive. A newly loaded public list still waits for a fresh row.
  s.rewindState=null;s.paused=false;publicStep('waiting');load()
 }
 else if(n.matches('.stReconnect')){
  if(s.joining)return true;
  if(publicRoom&&s.publicPhase==='changed'){
   publicStep('waiting');load();return true
  }
  const turn=s.joinTurn=(s.joinTurn||0)+1;
  s.joining=true;stationDraw(s);
  setTimeout(()=>{
   if(s.joinTurn!==turn||stationSessions.get(key)!==s)return;
   s.joining=false;
   if(publicRoom&&!['error','loading'].includes(s.stage)){
    // Successful manual entry is not a new line. Only the separate
    // incoming-message action sends another overlay.
    s.keepPublicRows=['lost','serverClosed'].includes(s.publicPhase)||s.keepPublicRows;
    s.publicPhase=s.code==='tiktok'?'entered':'waiting';s.ready=s.code==='tiktok';
    if(present&&current.key===key)stationDraw(s,'.stPublicSample');
    return
   }
   s.ready=s.stage!=='error'&&s.stage!=='loading';
   if(present&&current.key===key)stationDraw(s)
  },560)
 }
 else if(n.matches('.stPreviewDetails')&&s.code==='youtube'){
  modal('直播间详情',E('p','',s.host+' · '+s.title),E('p','','开播预告 · 今天 20:30'),
    E('p','','Studio 本地示例'),B('返回',closeModal))
 }
 else if(n.matches('.stPreviewDetails')){
  modal('直播间详情',E('p','','开播预告 · 今天 20:30'),E('p','','新闻 · 社会'),
    E('p','','海岸线特别报道，走进海边的社区，听当地人讲述生活的变化。'),
    E('p','','Studio 本地示例'),B('返回',closeModal))
 }
 else if(n.matches('.stRetry,.st-retry,.stRefresh')&&s.preview&&s.code==='youtube'){
  s.preview=false;s.ready=true;s.ytDeleted=s.ytExpired=s.ytRetry=false;s.ytViewers=128;
  s.rewindState=null;load()
 }
 else if(n.matches('.stRetry,.st-retry,.stRefresh')&&s.preview){
  say('示例仍未开播，保留开播时间和简介。')
 }
 else if(n.matches('.stRetry,.st-retry,.stRefresh')){s.rewindState=null;load()}
 else if(n.matches('.stChoose,.st-lines'))lines();
 else if(n.matches('.stSelect,.st-quality')){
  if(s.guide)lines();
  else {
   const choices=s.media?.qualities??(s.voice?['原声','标准']:['原画 1080P60','高清 720P','流畅 480P']);
   const split=n.matches('.plQuality');
   const labels=choices.map((choice,index)=>{
    if(s.code==='bilibili'&&s.showLineInfo){
     if(['downgrade','standard'].includes(s.biliCase)&&choice!=='超清')return choice;
     const shown=choice===s.quality?s.line-1:0;
     return choice+' · '+s.media.byLevel[index][shown]
    }
    if(s.code!=='douyin'||!s.showLineInfo)return choice;
    const transports=s.media.byLevel[index];
    const detail=transports[s.line-1]??transports[0];
    return choice+' · '+detail
   });
   const options=!split&&count()>1?[...labels,'切换线路']:[...labels];
   const douyinToggle=s.codecExample?'Studio · 还原蓝光与原画':'Studio · 演示同档多编码';
   const detailsToggle=s.showLineInfo?'隐藏线路详情':'显示线路详情';
   if(s.code==='douyin')options.push(detailsToggle,douyinToggle);
   if(s.code==='bilibili')options.push(detailsToggle);
   const ccToggle=s.ccReturn?'模拟恢复独立画质':'模拟仅有备用播放列表';
   const twitchToggle=s.twitchReturn?'模拟恢复 Twitch 多档画质':'模拟只返回自动档';
   if(s.code==='twitch')options.push(twitchToggle);
   if(s.code==='cc')options.push(ccToggle);
   menu(s.voice?'选择音质':split?'画质':'画质与线路',options,q=>{
    if(['douyin','bilibili'].includes(s.code)&&q===detailsToggle){
     s.showLineInfo=!s.showLineInfo;stationAction(n);return
    }
    const index=labels.indexOf(q);
    if(index>=0)q=choices[index];
    if(s.code==='bilibili'&&index>=0){
     if(s.quality!==q)stationBili63(s,q);
     stationDraw(s,'.st-quality');
     if(s.quality!==q)say('平台实际返回 '+s.quality);
     return
    }
    if(s.code==='douyin'&&q===douyinToggle){
     if(s.codecExample){
      Object.assign(s,s.beforeCodec);delete s.beforeCodec;s.codecExample=false
     }else{
      s.beforeCodec={media:s.media,quality:s.quality,line:s.line};
      s.codecExample=true;s.media=frame.douyinMedia63(true);s.quality=s.media.qualities[0];s.line=1
     }
     stationDraw(s,'.st-quality');
     say(s.codecExample?'同一档位可切换编码，线路详情显示各自参数':'按平台信息排序，保留上次选择');return
    }
    if(s.code==='twitch'&&q===twitchToggle){
     if(s.twitchReturn){
      Object.assign(s,s.twitchReturn);delete s.twitchReturn
     }else{
      s.twitchReturn={media:s.media,quality:s.quality,line:s.line};
      s.media={qualities:['自动'],counts:[1]};s.quality='自动';s.line=1
     }
     stationDraw(s,'.st-quality');
     say(s.twitchReturn?'仅演示首次打开时使用自动档，保留原画质偏好':'已恢复原档位');
     return
    }
    if(s.code==='cc'&&q===ccToggle){
     if(s.ccReturn){
      Object.assign(s,s.ccReturn);delete s.ccReturn
     }else{
      s.ccReturn={media:s.media,quality:s.quality,line:s.line};
      s.media={qualities:['自动'],counts:[1]};s.quality='自动';s.line=1
     }
     stationDraw(s,'.st-quality');
     say(s.ccReturn?'备用播放列表仅显示自动，不记录画质偏好':'已恢复原画质和线路');
     return
    }
    if(q==='切换线路'){lines();return}
    const track=s.media?.tracks?.[s.media.qualities.indexOf(s.quality)]?.[s.line-1];
    const choicesAtTarget=s.media?.tracks?.[s.media.qualities.indexOf(q)]||[];
    if(track&&choicesAtTarget.length&&!choicesAtTarget.includes(track)){
     say('该画质没有当前音轨，已保留原画质');return
    }
    s.quality=q;
    if(track&&choicesAtTarget.includes(track))s.line=choicesAtTarget.indexOf(track)+1;
    else if(s.line>count())s.line=1;
    stationDraw(s,'.st-quality')
   })
  }
 }
 else if(n.matches('.stToggle,.st-play')){s.paused=!s.paused;stationDraw(s,'.st-play')}
 else if(n.matches('.stTap')){if(!s.locked){s.hidden=!s.hidden;stationDraw(s)}}
 else if(n.matches('.stLock,.stUnlock')){s.locked=!s.locked;stationDraw(s,s.locked?'.stUnlock':'.stLock')}
 else if(n.matches('.stFull,.stExit')){s.expanded=!s.expanded;stationDraw(s)}
 else if(n.matches('.chatSwitch')){s.chatOff=!s.chatOff;stationDraw(s)}
 else if(n.matches('.chatHead .tab')){s.marked=n.textContent.includes('醒目留言');stationDraw(s)}
 else if(n.matches('.stFollow')){
  s.following=!s.following;
  if(s.code==='youtube'&&s.ytOwner){
   if(s.following)ytPreviewFollows63.add(s.ytOwner);else ytPreviewFollows63.delete(s.ytOwner)
  }
  stationDraw(s)
 }
 else if(n.matches('.stMute')){s.muted=!s.muted;stationDraw(s,'.stMute')}
 else if(n.matches('.st-leave,.back'))backPreview();
 else if(n.matches('.st-extra')&&s.voice)previewTo('ui.room.volume');
 else if(n.matches('.stChatPrefs,.chatTune,.st-extra'))previewTo('ui.chat.look');
 else if(n.matches('.stMore,.st-options')&&s.code==='youtube'){
  menu('房间菜单',['更多设置','模拟该频道下一场预告'],action=>{
   if(action==='更多设置'){previewTo('ui.room.menu');return}
   s.preview=true;s.ready=false;s.marked=false;s.messages=[];s.draft='';
   s.title='下一场 · '+s.title;s.hidden=false;
   stationDraw(s,'.stRetry')
  })
 }
 else if(n.matches('.stMore,.st-options')&&s.supported){
  menu('房间菜单',['查看主播回放','更多设置'],action=>{
   if(action==='查看主播回放')previewReplayShelf63(s.p);else previewTo('ui.room.menu')
  })
 }
 else if(n.matches('.stMore,.st-options'))previewTo('ui.room.menu');
 else if(n.matches('.stReplay'))previewReplayShelf63(s.p);
 else if(n.matches('.stCast'))previewTo('ui.remote.cast');
 else if(n.matches('.stMini'))previewTo('detail.floating');
 else if(n.matches('.stAudio'))previewTo('ui.room.audio-only');
 else return false;
 return true
}
