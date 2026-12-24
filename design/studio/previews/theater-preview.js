// Preview-only. Never send chat, payments or stream URLs outside Studio.
// Cumulative gift notifications in the offline editor. Preserve the initial
// quantities on both boards, including a transition from three to four digits.
function previewGiftUpdate63(s,count,restart=false){
 if(restart){s.ccExcluded=false;s.count=count;s.giftRound=(s.giftRound||1)+1;s.ccQuantity=null}
 else if(count>s.count){s.count=count;s.giftReason='数量已更新'}
 else s.giftReason=count===s.count?'重复投递，数量保留':'较早的计数，数量保留';
 if(restart)s.giftReason='新一轮连击'
}
function phraseLength63(value){
 if(typeof Intl.Segmenter==='function')return Array.from(new Intl.Segmenter(undefined,{granularity:'grapheme'}).segment(value)).length;
 return Array.from(value).length
}
// The scale demo owns only the picture. Keep captions, toolbar and
// hit targets in stage coordinates, including when the frame is resized.
function bindVideoTransform63(el,s){
 const reset=el.querySelector('.v63ZoomReset'),stage=reset?.closest('.v63Stage');
 const photo=stage?.querySelector('.v63Photo');
 if(!photo)return;
 const points=new Map();
 let origin=null,blocked=false;
 const bounds=(n,max)=>Math.min(max,Math.max(-max,n));
 const apply=(factor,x,y)=>{
  const z=Math.min(5,Math.max(1,factor));
  if(![z,x,y].every(Number.isFinite))return;
  s.scale=z;
  s.panX=bounds(x,stage.clientWidth*(z-1)/2);
  s.panY=bounds(y,stage.clientHeight*(z-1)/2);
  photo.style.transform='translate('+s.panX+'px,'+s.panY+'px) scale('+z+')';
  reset.style.display=z<1.02?'none':'';
  stage.setAttribute('aria-label','视频 · '+Math.round(z*100)+'% · 加减键缩放，0 还原')
 };
 const local=e=>{
  const r=stage.getBoundingClientRect();
  return [(e.clientX-r.left-r.width/2)*stage.clientWidth/r.width,
          (e.clientY-r.top-r.height/2)*stage.clientHeight/r.height]
 };
 const measure=()=>{
  const [a,b=a]=points.values();
  return {x:(a[0]+b[0])/2,y:(a[1]+b[1])/2,d:Math.max(1,Math.hypot(a[0]-b[0],a[1]-b[1]))}
 };
 const scaleAt=(old,x,y,z)=>{
  z=Math.min(5,Math.max(1,z));
  apply(z,x+(old.panX-old.x)*z/old.scale,y+(old.panY-old.y)*z/old.scale)
 };
 const start=()=>({scale:s.scale,panX:s.panX,panY:s.panY});
 const cancel=()=>{
  if(origin)apply(origin.scale,origin.panX,origin.panY);
  origin=null;blocked=points.size>0
 };
 stage.tabIndex=0;
 stage.style.touchAction='none';
 apply(s.scale,s.panX||0,s.panY||0);
 stage.onpointerdown=e=>{
  if(e.button!==0||e.target.closest('button,input,a,[data-action],.v63ZoomReset'))return;
  if(!points.size)blocked=false;
  points.set(e.pointerId,local(e));
  stage.setPointerCapture(e.pointerId);
  if(points.size>2){cancel();return}
  if(!blocked)origin={...start(),...measure()}
 };
 stage.onpointermove=e=>{
  if(!origin||blocked||!points.has(e.pointerId))return;
  points.set(e.pointerId,local(e));
  const p=measure();
  scaleAt(origin,p.x,p.y,origin.scale*p.d/origin.d)
 };
 stage.onpointerup=e=>{
  if(!points.delete(e.pointerId))return;
  if(!blocked&&s.scale<1.02)apply(1,0,0);
  origin=null;blocked=points.size>0
 };
 stage.onpointercancel=stage.onlostpointercapture=e=>{
  if(points.delete(e.pointerId))cancel()
 };
 stage.onwheel=e=>{
  if(points.size||e.ctrlKey||e.metaKey||e.target.closest('button,input'))return;
  e.preventDefault();
  const [x,y]=local(e);
  scaleAt({...start(),x,y},x,y,s.scale*(e.deltaY<0?1.12:1/1.12))
 };
 stage.onkeydown=e=>{
  if(e.target!==stage||e.ctrlKey||e.metaKey||e.altKey||!['+','=','-','0'].includes(e.key))return;
  e.preventDefault();e.stopPropagation();cancel();
  scaleAt({...start(),x:0,y:0},0,0,e.key==='0'?1:s.scale*(e.key==='-' ? 0.8 : 1.25))
 }
}
function bindTheater63(el,s){
 if(s.p.seq===22)bindVideoTransform63(el,s);
 const {p,kit:m}=s;
 if(p.layout==='reconnect')for(const input of el.querySelectorAll('[data-plan-value]')){
  const [id]=p.rules[Number(input.dataset.planValue)];
  const restore=()=>{input.value=String(s.maintenance[id]);input.removeAttribute('aria-invalid')};
  input.oninput=()=>input.setAttribute('aria-invalid',String(!input.validity.valid));
  input.onchange=()=>{
   if(input.validity.valid)s.maintenance[id]=id==='clock'?input.value:input.valueAsNumber;
   restore()
  };
  input.onkeydown=e=>{
   if(e.key==='Escape'){e.stopPropagation();restore();input.blur()}
   if(e.key==='Enter'&&input.reportValidity())input.blur()
  }
 }
 const record=el.querySelector('.v63RoomRecord:not([inert] *)');
 if(record){
  const slot=s.slot,room=s.wall[slot];
  let hold;
  const cancel=()=>clearTimeout(hold);
  const menu=()=>{
   cancel();
   if(!record.isConnected||!present||s.wall[slot]!==room||sceneSessions.get(current.key)!==s)return;
   s.recordSlot=slot;s.recordMenu=room;s.recordState=!!s.recordings?.has(room);paintScene63(s);
   iframeDoc.querySelector('.s63panel [data-sc^="gridRecord"]')?.focus({preventScroll:true})
  };
  record.oncontextmenu=e=>{e.preventDefault();menu()};
  record.onpointerdown=e=>{cancel();if(e.button===0)hold=setTimeout(menu,520)};
  record.onpointerleave=record.onpointercancel=record.onpointerup=cancel;
  record.onkeydown=e=>{if(e.key==='ContextMenu'||e.shiftKey&&e.key==='F10'){e.preventDefault();menu()}}
 }
 if(p.seq===32){
  const panel=el.ownerDocument.createElement('details');
  panel.className='v63DemoEvents v63GiftEvents';panel.open=!!s.metricEvents;
  panel.ontoggle=()=>{if(panel.isConnected)s.metricEvents=panel.open};
  const modes={'':'原示例',first:'Media3 首次采样',normal:'平稳输出',empty:'缓冲偏低',lost:'连续丢帧',slow:'播放进度偏慢',trial:'试用其他线路',
   rebind:'等待纹理首帧',restored:'纹理已恢复',frozen:'时钟与画面停滞'};
  Object.assign(modes,{vaapi:'Linux · VA-API',copyBack:'Linux · VA-API 回拷',
   software:'Linux · 软件解码',pendingDecoder:'Linux · 等待解码信息'});
  modes.ksCache='快手 · 竖播缓冲';
  if(s.ccMetrics)modes.cc='网易 CC · 线路标称';
  if(s.biliMetrics)modes.bilibili='哔哩哔哩 · 平台响应';
  const remarks={
   ksCache:'Android 9 模拟器的快手竖播采样。输出与解码分别计数，等待缓冲由播放器报告。',
   vaapi:'播放器报告 VA-API。视频输出、硬件解码和音频输出分别读取。',
   copyBack:'解码后复制到系统内存。CPU 负载和画面是否嵌入仍需分别确认。',
   software:'请求了硬件解码，当前播放器报告软件解码。',
   pendingDecoder:'解码器还没有返回结果。保留未知，等待实际解码器的报告。',
   bilibili:s.biliMetrics?.sample==='standard'?'额外编码超时为模拟情形，6 条 H.264 线路来自 S07 访客标准响应。':
    s.biliMetrics?.sample==='downgrade'?'S07 记录中，请求 10000 后平台返回 250 档。未采集解码帧和下载速率。':
    '线路来源为 Studio 演示。候选只依赖平台标记，未测量原始码率。',
   cc:'原画与高清示例采用平台标称值，其他档位缺少数据时省略。下载速率随播放变化。',
   lost:'过去 5 秒中有 90 帧未输出。停在原线路，用户可以选择试用。',
   slow:'设置速度为 1 倍，5 秒内媒体进度只前进了 3.8 秒。实际数据取自可见画面。',
   trial:'左侧保留原线路样本，右侧显示试用线路。实测结果以设备为准。',
   rebind:'原生画面丢失后切回纹理。仅听结束或归还小窗也要等待新帧，旧帧不参与统计。',
   restored:'前台播放，已收到新画面，两次有效采样后显示帧率。',
   frozen:'已有 4.8 秒缓存。播放时钟与输出帧数连续 8 次未变化时，交由播放器按设置恢复。'
  };
  const label=el.ownerDocument.createElement('summary');
  label.textContent='Studio · 模拟数据 · '+modes[s.decoderSample||''];panel.append(label);
  if(remarks[s.decoderSample]){
   const note=el.ownerDocument.createElement('div');note.textContent=remarks[s.decoderSample];panel.append(note)
  }
  for(const [id,name] of Object.entries(modes)){
   const button=el.ownerDocument.createElement('button');
   button.type='button';button.className='s63btn';button.textContent=name;
   button.setAttribute('aria-pressed',String((s.decoderSample||'')===id));
   button.onclick=e=>{
    e.stopPropagation();
      if(id==='trial'&&s.decoderSample!=='trial')s.priorDecoder=s.decoderSample==='slow'?'slow':'lost';
      s.decoderSample=id;s.metricEvents=false;paintScene63(s);
    iframeDoc.querySelector('.v63DemoEvents summary')?.focus({preventScroll:true})
   };
   panel.append(button)
  }
  el.append(panel)
 }
 if(p.layout==='diag'){
  const control=el.ownerDocument.createElement('button');
  control.className='v63DemoEvents s63btn';control.type='button';
  control.setAttribute('aria-pressed',String(!!s.giftBurst));
  control.textContent=s.giftBurst?'Studio · 还原计数':'Studio · 模拟一秒 18 条普通礼物';
  control.onclick=e=>{e.stopPropagation();s.giftBurst=!s.giftBurst;paintScene63(s)};
  el.append(control)
 }
 if([109,117].includes(p.seq)){
  const panel=el.ownerDocument.createElement('details');
  panel.className='v63DemoEvents v63GiftEvents';panel.open=!!s.giftEvents;
  const title=el.ownerDocument.createElement('summary');
  title.textContent='Studio · 第 '+(s.giftRound||1)+' 组 · ×'+s.count;
  panel.append(title);
  panel.ontoggle=()=>{if(panel.isConnected)s.giftEvents=panel.open};
  const info=el.ownerDocument.createElement('div');
  info.textContent=s.giftReason||'离线示例 · CC 逐笔送出，累计型通知仅取增量';
  info.setAttribute('role','status');panel.append(info);
  for(const [name,run] of [
   ['累计数增加',()=>previewGiftUpdate63(s,s.count+1)],
   ['CC 不同投递号各 1 件',()=>{
    previewGiftUpdate63(s,s.count+2);s.ccQuantity=1;
    s.giftReason='同一商品，两次独立投递合计增加 2 件'
   }],
   ['CC 同一投递从 1 改为 3',()=>{
    if(s.ccQuantity==null){s.giftReason='先模拟不同投递号各送 1 件，再修正最后一笔';return}
    const delta=3-s.ccQuantity;
    if(delta>0){previewGiftUpdate63(s,s.count+delta);s.ccQuantity=3}
    s.giftReason=delta>0?'已记 1 件，同一投递只补差额 2 件':'已处理这笔修正，数量保持不变'
   }],
   ['CC 连击省略名称',()=>{
    previewGiftUpdate63(s,s.count+1);
    s.giftReason=s.ccComboName==='礼物 102'?'这组还没有礼物名，继续显示编号':'同一主播、赠送人和商品，保留上一条名称'
   }],
   ['CC 新一组缺资料',()=>{
    previewGiftUpdate63(s,1,true);
    s.ccComboName='礼物 102';
    s.giftReason='新一组只有礼物编号，不沿用上一组名称和图标'
   }],
   ['CC 同一投递补全名称',()=>{
    if(s.ccComboName==='礼物 102'){
     s.ccComboName='星光';s.giftReason='只更新原行和待写入记录，数量保持不变'
    }else s.giftReason='请先选择「CC 新一组缺资料」，再补全名称'
   }],
   ['CC 补全后命中屏蔽词',()=>{
    if(s.ccComboName!=='礼物 102'){
     s.giftReason='先开启「CC 新一组缺资料」，再模拟名称命中屏蔽词';return
    }
    s.ccExcluded=true;s.ccComboName='星光';
    s.giftReason='补全的「星光」已被屏蔽。这组从弹幕列表和待写入的录制中移除，已写入的文件保留原样。'
   }],
   ['CC 间隔 6 秒后新送',()=>{
    previewGiftUpdate63(s,1,true);s.ccComboName='礼物 102';s.giftReason='已超过 5 秒，开始新的一组'
   }],
   ['重复投递',()=>previewGiftUpdate63(s,s.count)],
   ['迟到计数',()=>previewGiftUpdate63(s,Math.max(0,s.count-1))],
   ['间隔 16 秒后新送',()=>{s.ccComboName='';previewGiftUpdate63(s,1,true)}],
   ['重置',()=>{s.ccExcluded=false;s.count=p.seq===109?36:999;s.giftReason='';s.giftRound=1;s.ccComboName='';s.ccQuantity=null}],
  ]){
   const key=el.ownerDocument.createElement('button');
   key.className='s63btn';key.type='button';key.textContent=name;
   key.disabled=!!s.ccExcluded&&!['CC 新一组缺资料','CC 间隔 6 秒后新送','间隔 16 秒后新送','重置'].includes(name);
   key.onclick=e=>{e.stopPropagation();s.giftEvents=true;run();paintScene63(s)};
   panel.append(key)
  }
  el.append(panel)
 }
 if(p.layout==='portraitChat'){
  if(demoRoom.portraitArea63!=null){
   const area=demoRoom.portraitArea63;
   delete demoRoom.portraitArea63;
   if(area!==s.stackArea){s.stackArea=area;paintScene63(s);return}
  }
  // Scale the visible stack using actual rendered line boxes, including
  // wrapped text. Keep its oldest hidden rows available for expiry.
  const stack=el.querySelector('.v63Floats'),stage=stack?.closest('.v63Stage');
  if(stage){
   const h=stage.clientHeight;
   let space=Math.min(320,h*Math.min(.36,(s.stackArea??100)/100),h-128-(s.stackInset??0));
   let fresh=true;
   for(const row of Array.from(stack.children).reverse()){
    const height=row.offsetHeight;
    if(!fresh&&height>space){row.style.display='none';space=0;continue}
    space-=height+4;fresh=false
   }
  }
  // Deterministic steps keep the reference board legible when left open.
  const box=el.ownerDocument.createElement('details');
  box.className='v63DemoEvents';box.open=!!s.stackEvents;
  const title=el.ownerDocument.createElement('summary');
  title.textContent='Studio · 堆叠弹幕 · '+(s.chatOff?'已隐藏':s.paused?'暂停播放':s.portraitRows.length+' 条');
  box.append(title);
  box.ontoggle=()=>{if(box.isConnected)s.stackEvents=box.open};
  const action=(name,run,disabled=false)=>{
   const key=el.ownerDocument.createElement('button');
   key.type='button';key.textContent=name;key.className='s63btn';key.disabled=disabled;
   key.onclick=e=>{e.stopPropagation();s.stackEvents=true;run();paintScene63(s)};
   box.append(key)
  };
  const append=(name,text,local=false)=>{
   s.portraitRows.push({name,text,local,age:0});
   s.portraitRows=s.portraitRows.slice(-6)
  };
  const next=()=>{const [a,c]=m.chats[s.portraitCursor++%m.chats.length];append(a,c)};
  action('下一条',next,s.chatOff||s.paused);
  action('连发 3 条',()=>{for(let i=0;i<3;i++)next()},s.chatOff||s.paused);
  action('切换末条标记',()=>{
   const row=s.portraitRows.at(-1);row.marked=!row.marked
  },s.chatOff||!s.portraitRows.length||s.portraitRows.at(-1).local);
  action('区域 '+(s.stackArea??100)+'%',()=>{s.stackArea=({100:25,25:10,10:0,0:100})[s.stackArea??100]??100});
  action('底部留白 '+(s.stackInset??0)+' px',()=>{s.stackInset=s.stackInset?0:32});
  action('本地弹幕',()=>append('本机','这里的风景真好',true),s.chatOff);
  for(const step of [2,8])action('前进 '+step+' 秒',()=>{
   for(const row of s.portraitRows)if(!s.paused||row.local)row.age+=step;
   s.portraitRows=s.portraitRows.filter(row=>row.age<8)
  },s.chatOff);
  action('撤回末条',()=>s.portraitRows.pop(),s.chatOff||!s.portraitRows.length);
  action('重新演示',()=>{
   s.paused=false;s.chatOff=false;s.portraitCursor=4;s.stackArea=100;s.stackInset=0;
   s.portraitRows=m.chats.slice(0,4).map(([name,text],j)=>({name,text,age:6-j*2,local:false}))
  });
  el.append(box)
 }
 if(p.seq===45){
  // Preview events live only in the editor. The exported product scene and
  // the Flutter client have no event-injection controls.
  const panel=el.ownerDocument.createElement('details');
  panel.className='v63DemoEvents';
  panel.open=!!s.eventsOpen;
  const summary=el.ownerDocument.createElement('summary');
  const wall=s.noticeMode==='wall';
  const state=s.stopped?'已停止':s.call?'通话中':s.waiting?'正在重新连接':s.offline?'断流':s.noticeEnd?'已播放完毕':s.paused?'已暂停':'正在播放';
  summary.textContent='Studio · 模拟事件 · '+state;
  panel.append(summary);
  panel.ontoggle=()=>{if(panel.isConnected)s.eventsOpen=panel.open};
  const add=(name,run)=>{
   const btn=el.ownerDocument.createElement('button');
   btn.type='button';btn.className='s63btn';btn.textContent=name;
   btn.onclick=e=>{e.stopPropagation();s.eventsOpen=true;run();paintScene63(s)};
   panel.append(btn)
  };
  const pause=()=>{s.paused=true;s.restore=false;s.offline=false;s.waiting=false};
  const changeMode=mode=>Object.assign(s,{noticeMode:mode,noticePrivate:false,
    noticeIndex:1,noticeEnd:false,noticePosition:mode==='music'?75:197,noticeRate:1.5,
    wallOwner:0,retiredReport:false,lateIgnored:false,
    paused:false,call:false,restore:false,offline:false,waiting:false,stopped:false});
  const timed=s.noticeMode==='music'||s.noticeMode==='replay';
  for(const [mode,title] of [['live','直播'],['wall','多画面'],['replay','回放'],['music','音乐']]){
   add(title,()=>changeMode(mode));
   const btn=panel.lastElementChild,chosen=(s.noticeMode||'live')===mode;
   btn.setAttribute('aria-pressed',String(chosen));btn.classList.toggle('s63pick',chosen)
  }
  if(wall){
   if(!s.stopped&&!s.call){
    add('切到第 '+(s.wallOwner?1:2)+' 格声音',()=>{
     s.wallOwner=s.wallOwner?0:1;
     s.paused=s.offline=s.waiting=s.lateIgnored=false;
     s.retiredReport=true
    })
   }
   if(s.stopped||s.retiredReport){
    add('旧线路迟到回报',()=>{s.lateIgnored=true});
    if(s.lateIgnored){
     const note=el.ownerDocument.createElement('div');
     note.setAttribute('role','status');
     note.textContent=s.stopped?'已停止，旧线路不会重新显示通知。':'保留第 '+(s.wallOwner+1)+' 格，忽略上一格的回报。';
     panel.append(note)
    }
   }
  }
  if(!s.stopped&&!wall){
   add(s.noticePrivate?'公开节目示例':'本地文件示例',()=>{
    if(!s.noticePrivate)changeMode('replay');
    s.noticePrivate=!s.noticePrivate
   });
   if(timed){
    if(s.noticeMode==='replay')add('变更倍速',()=>{s.noticeRate=({1:1.5,1.5:2,2:1})[s.noticeRate??1.5]});
    if(!s.call)add('播放结束',()=>{s.noticePosition=s.noticeMode==='music'?244:726;s.noticeEnd=true;pause()});
    const slider=el.querySelector('[data-notice-time]');
    if(slider){
     slider.oninput=()=>{
      const pos=Number(slider.value);
      s.noticePosition=pos;s.noticeEnd=pos===Number(slider.max);
      if(s.noticeEnd)pause();
      slider.previousElementSibling.textContent=[Math.floor(pos/60),pos%60].map(x=>String(x).padStart(2,'0')).join(':')
     };
     slider.onchange=()=>paintScene63(s)
    }
   }
  }
  if(!s.stopped){
   if(s.call){
    add('通话结束',()=>{s.call=false;s.paused=!s.restore;s.restore=false});
    add('结束并保持暂停',()=>{s.call=false;pause()})
   }else if(!s.offline){
    add('来电',()=>{s.restore=!s.paused&&!s.noticeEnd;s.call=true;s.paused=true})
   }
   if(!timed&&!s.call&&!s.paused){
    if(s.offline)add(wall?'新线路接通':'恢复网络',()=>{s.offline=false;s.waiting=false});
    else add(wall?'同一场直播换线':'断网',()=>{s.offline=true;s.waiting=true;s.lateIgnored=false});
    if(s.waiting&&!wall)add('主播已下播',()=>{s.waiting=false})
   }
   const end=()=>{pause();s.stopped=true;s.call=false;s.lateIgnored=false};
   add('拔耳机',wall&&s.waiting?end:pause);
   add('定时结束',end);
   add('划走任务',end)
  }
  add('重新演示',()=>changeMode(s.noticeMode||'live'));
  el.append(panel);
 }
 if([113,115].includes(p.seq)&&s.banner&&!s.expiryStarted){
  s.expiryStarted=true;
  s.undoTimeout=setTimeout(()=>{
   s.banner=false;
   if(sceneSessions.get(current.key)===s&&present)paintScene63(s)
  },6000)
 }
 if(p.seq===86&&demoRoom.theaterMessage){
  Object.assign(s,demoRoom.theaterMessage);delete demoRoom.theaterMessage;paintScene63(s);return
 }
 if(p.seq===104&&s.savedPhrases!==demoRoom.savedPhrases){
  s.savedPhrases=demoRoom.savedPhrases;paintScene63(s);return
 }
 if(p.layout==='message'){
  const key=el.ownerDocument.createElement('button');
  key.type='button';key.className='s63btn';key.textContent='Studio · 演示撤回此消息';
  key.onclick=e=>{
   e.stopPropagation();
   if(sceneSessions.get(current.key)!==s)return;
   s.revoked=true;
   const parent=sceneSessions.get(s.parentKey);
   if(parent&&s.sourceRow){
    if(s.fromStack)parent.portraitRows=parent.portraitRows.filter(row=>row!==s.sourceRow);
    else (parent.withdrawnRows??=new Set()).add(s.sourceRow)
   }
   delete demoRoom.theaterMessage;
   sceneSessions.delete(current.key);
   if(trail.length)backPreview();else previewTo('route.LivePlay');
   say('消息已撤回，操作菜单已关闭')
  };
  el.querySelector('.s63panel .s63flow')?.append(key)
 }
 if(p.seq===53&&!s.keyboardHidden){
  const x=el.querySelector('.s63panel [data-sc=back]');
  if(x)x.dataset.sc='hideKeys'
 }
 const edit=(n,fun)=>{
  const a=n.dataset.sfield,pos=n.selectionStart;
  fun();paintScene63(s);
  const q=iframeDoc.querySelector('.studio63 [data-sfield="'+a+'"]:not([inert] *)');
  if(q){q.focus({preventScroll:true});q.setSelectionRange(pos,pos)}
 };
 for(const input of el.querySelectorAll('[data-sfield]')){
  const name=input.dataset.sfield;
  input.maxLength=m.keylimits[name]||({新规则:40,标题或作者:80}[name]||160);
  if(name==='弹幕'){
   input.maxLength=120;
   input.oncompositionstart=()=>input.oninput({isComposing:true})
  }
  input.oninput=e=>{
   if(name==='弹幕'){
    if(!e.isComposing)s.fields[name]=input.value;
    const enabled=!e.isComposing&&!!input.value.trim();
    for(const x of el.querySelectorAll('[data-sc=sendLocal]')){
     x.disabled=!enabled;
     x.innerHTML=frame.mediaGlyph(enabled?'sendActive':'send',22)
    }
    return
   }
   if(e.isComposing)return;
   edit(input,()=>s.fields[name]=input.value)
  };
  input.oncompositionend=()=>input.oninput({});
  input.onkeydown=e=>{
   if(e.key!=='Enter'||e.isComposing)return;
   e.preventDefault();const a=name==='弹幕'?'sendLocal':name==='新规则'?'addRule':'save';
   el.querySelector('[data-sc="'+a+'"]:not([inert] *)')?.click()
  }
 }
 for(const bar of el.querySelectorAll('[data-slider]')){
  const name=bar.dataset.slider;
  bar.oninput=()=>{
   const v=Number(bar.value);
   if(name==='侧栏宽度'){s.split=v;bar.closest('.v63Split').style.setProperty('--part',v+'%')}
   else if(name==='弹幕栏高度'){s.high=v;bar.closest('.v63Split').style.setProperty('--chat',[0,26,43,59][v]+'%')}
   else if(name==='回看'){
    const live=activeRuler63();
    if(live)live.cursor=v;
    s.fields[name]=v;
    const behind=100-v, lag='距直播 '+[Math.floor(behind/60),behind%60].map(n=>String(n).padStart(2,'0')).join(':');
    const heading=bar.previousElementSibling;
    heading.lastElementChild.textContent=lag;
    const glyph=heading.querySelector('[data-media-icon]');
    const state=v<100?'rewindActive':'rewind';
    if(glyph&&glyph.dataset.mediaIcon!==state)glyph.outerHTML=frame.mediaGlyph(state,20);
    bar.setAttribute('aria-valuetext',lag);
    for(const step of bar.parentElement.querySelectorAll('[data-sc^="rewind"]')){
     step.disabled=v<Number(step.dataset.sc.slice(6))
    }
   }
   else if(name==='回放进度'){s.cursor=v;bar.previousElementSibling.textContent=[Math.floor(v/60),v%60].map(q=>String(q).padStart(2,'0')).join(':')}
   else{
    if(name==='精细调节')s.speed=v;else s.fields[name]=v;
    bar.parentElement.querySelector('.s63link').textContent=v+(m.knobs[name]?.[3]||'×');
    const sample=el.querySelector('.v63Test');
    if(sample&&name==='字号')sample.style.fontSize=v+'px';
    if(sample&&name==='透明度')sample.style.opacity=v/100;
   }
  };
  if(name==='回看'&&activeRuler63()){
   bar.value=String(activeRuler63().cursor);
   bar.oninput()
  }
  bar.onchange=()=>paintScene63(s)
 }
 if(p.seq===38)for(const q of el.querySelectorAll('.s63panel [data-sc^="option"]')){
  const txt=m.tips[Number(q.dataset.sc.slice(6))];
  let timer;
  q.onpointerdown=()=>{timer=setTimeout(()=>{say(txt);q.dataset.held='yes'},520)};
  q.onpointerleave=q.onpointerup=q.onpointercancel=()=>clearTimeout(timer)
 }
 const library=el.querySelector('.v63Library:not([inert] *)');
 if(library)library.addEventListener('scroll',()=>{
  if(s.limit<12&&p.seq!==172&&(p.seq!==171||s.retried)&&library.scrollTop+library.clientHeight>=library.scrollHeight-42){
   s.limit=12;paintScene63(s)
  }
 })
}
function theaterAction63({s,a,j,act,word,n,go,close,paint,toggle,pending}){
 const {p,kit:m,flags:g,fields:f}=s,{seq:i,layout:l,options:v,note}=p;
 const dest=k=>{const pair=m.target[k];if(pair)go(...pair);else say('操作由宿主提供')};
 if(a==='queueBatch'){
  previewQueueBatch63(s.tab===4,null,s,paint);return true
 }
 const done=()=>{close();say(word+' · 仅本次预览')};
 const wall=i>=125&&i<=155;
 const closeRecordMenu=()=>{delete s.recordSlot;delete s.recordMenu;delete s.recordDraft;delete s.recordState};
 const ownsRecord=room=>s.recordMenu==null?s.wall[s.slot]===room:
   s.recordMenu===room&&s.wall[s.recordSlot]===room&&!!s.recordings?.has(room)===s.recordState;
 if(wall&&s.recordMenu!=null&&!ownsRecord(s.recordMenu)){
  closeRecordMenu();paint();say('录制状态已变化，请重新确认');return true
 }
 const reset=()=>{
  s.index=p.defaultIndex??0;s.channel=0;s.speed=1;s.dates=null;s.cleared=true;s.color=undefined;f['标题或作者']='';
  for(const k of Object.keys(m.knobs))delete f[k]
 };
 if(n.closest('[inert]')||n.closest('[disabled]'))return true;
 if(l==='restoreWall'&&!s.skipRestore){
  if(act==='skipGrid'){s.skipRestore=true;paint();return true}
  if(act==='restoreGrid'){
   const area=n.ownerDocument.documentElement;
   dest(area.clientWidth>=920?128:area.clientWidth>area.clientHeight?127:126);
   return true
  }
 }
 if(l==='message'&&s.revoked)return true;
 if((l==='message'&&word==='保存为常用语')||(i===104&&act==='save')){
  const value=(i===104?f['常用语']||'':s.message??note.split(' · ')[1]??'').trim();
  if(s.noLocal||!value)return true;
  if(phraseLength63(value)>120){say('每条最多 120 个字');return true}
  const previous=(demoRoom.savedPhrases||[]).filter(text=>text!==value);
  if(previous.length>=20){say('最多 20 条常用语');return true}
  demoRoom.savedPhrases=[value,...previous];
  close();say('已保存到常用语 · 仅本次预览');return true
 }
 if(i===104&&act==='pickPhrase'){
  f['常用语']=s.savedPhrases?.[j]??'';paint();return true
 }
 if(l==='message'&&word==='跟发到本机'){
  const text=(s.message??note.split(' · ')[1]??'').trim();
  if(s.noLocal||!text||phraseLength63(text)>120)return true;
  const parent=sceneSessions.get(s.parentKey);
  if(parent&&s.fromStack){
   parent.portraitRows.push({name:'本机',text,local:true,age:0});
   parent.portraitRows=parent.portraitRows.slice(-6)
  }else if(parent)parent.local.unshift(['本机',text]);
  close();say('跟发仅在本机可见 · 仅本次预览');return true
 }
 if(act==='trialSwitch'&&i===32){
  if(s.decoderSample==='trial')s.decoderSample=s.priorDecoder||'lost';
  else{s.priorDecoder=s.decoderSample;s.decoderSample='trial'}
  paint();return true
 }
 switch(act){
  case 'roomExample':s.roomExample=j;break;
  case 'letter':case 'space':case 'delKey':{
   const k=i===53?'筛选房间':'弹幕',v=f[k]||'';
   f[k]=a==='delKey'?[...v].slice(0,-1).join(''):v+(a==='space'?' ':word.toLowerCase());
   break
  }
  case 'hideKeys':s.keyboardHidden=true;break;
  case 'rewind':{
   const current=f['回看']??60;
   if(i!==46||![10,30,60].includes(j)||current<j)return true;
   f['回看']=current-j;
   const live=activeRuler63();if(live)live.cursor=f['回看'];
   break
  }
  case 'dest':
   if(i===46&&j===12&&activeRuler63()){
    activeRuler63().cursor=100;backPreview();return true
   }
   if(j===88)s.read=true;
   if(j===86&&n.closest('.v63Line,.v63StackLine')){
    const line=n.closest('.v63Line,.v63StackLine'),el=line.querySelector('.v63Words');
    if(!el)return true;
    const sender=el.querySelector('strong')?.textContent??'',fromStack=line.classList.contains('v63StackLine');
    const lines=Array.from(line.parentElement.querySelectorAll(fromStack?'.v63StackLine':'.v63Line'));
    const rows=fromStack?s.portraitRows.slice(-lines.length):s.local.concat(i===13?[]:m.chats).filter(row=>!s.withdrawnRows?.has(row));
    const sourceRow=rows[lines.indexOf(line)];
    const noLocal=line.matches('.v63Prize,.v63LocalPost')||s.local.includes(sourceRow);
    const message=(fromStack?el.querySelector('.v63StackText')?.textContent||'':el.textContent.slice(sender.length)).trim();
    demoRoom.theaterMessage={sender,message,parentKey:current.key,sourceRow,fromStack,
     noLocal:noLocal||!message||phraseLength63(message)>120}
   }
   if(j===156)demoRoom.collectionOrigin=current.key;
   dest(j);return true;
  case 'expandPlayer':s.full=!(s.full??m.full.includes(i));s.exitFull=!s.full;break;
  case 'unlock':s.unlocked=true;break;
  case 'pause':
   if(i===45){
    s.restore=false;
    if(s.call){s.paused=true;break}
    if(s.noticeMode==='wall'&&s.waiting){
     s.stopped=true;s.paused=true;s.offline=s.waiting=s.lateIgnored=false;break
    }
    if(s.noticeEnd){s.noticePosition=0;s.noticeEnd=false}
    s.offline=false;s.waiting=false
   }
   s.paused=!s.paused;break;
  case 'noticePrevious':case 'noticeNext':{
   if(s.call||s.stopped||s.offline)break;
   const prev=act==='noticePrevious',music=s.noticeMode==='music';
   if(!(prev&&music&&(s.noticePosition??75)>5)){
    const next=(s.noticeIndex??1)+(prev?-1:1);
    s.noticeIndex=music?(next+3)%3:Math.min(2,Math.max(0,next))
   }
   s.noticePosition=0;s.noticeEnd=false;break
  }
  case 'noticeStop':
   s.stopped=s.paused=true;s.restore=s.call=s.offline=s.waiting=s.lateIgnored=false;break;
  case 'previewPip':go('ui.system.pip');return true;
  case 'chatToggle':
   s.chatOff=!s.chatOff;
   if(s.chatOff&&l==='portraitChat')s.portraitRows=[];
   break;
  case 'mute':s.muted=!s.muted;break;
  case 'followRoom':s.off=!s.off;break;
  case 'hideSide':s.noSide=!s.noSide;break;
  case 'unzoom':s.scale=1;s.panX=s.panY=0;break;
  case 'combo':previewGiftUpdate63(s,s.count+1);break;
  case 'refresh':case 'retry':s.retried=true;say('已重新加载本地示例');break;
  case 'paid':s.paid=!!j;if(j)s.read=true;break;
  case 'paidTab':s.paidTab=j;break;
  case 'paidType':s.paidType=j;s.paidTier=0;break;
  case 'paidTier':s.paidTier=j;break;
  case 'foldStats':s.foldStats=!s.foldStats;break;
  case 'sendLocal':{
   const x=f['弹幕'].trim();if(!x)return true;
   s.local.unshift(['本机',x]);s.keyboardHidden=true;f['弹幕']='';s.paid=false;paint();
   const el=iframeDoc.querySelector('.v63Messages');if(el)el.scrollTop=0;return true
  }
  case 'addRule':{
   const x=(f['新规则']||'').trim();if(!x||s.extra.includes(x)){say('输入新关键词或用户');return true}
   if(g['正则匹配'])try{new RegExp(x)}catch{say('请检查表达式');return true}
   s.extra.push(x);f['新规则']='';break;
  }
  case 'flag':g[word]=n.closest('[data-sc]').querySelector('[role=switch]').getAttribute('aria-checked')!=='true';break;
  case 'dismiss':s.banner=false;break;
  case 'source':if([40,41,53,54].includes(i)&&j===3){dest(167);return true}s.tab=j;break;
  case 'tab':s.tab=j;break;
  case 'category':s.category=j;break;
  case 'reshuffle':s.tick++;break;
  case 'more':s.limit=12;s.retried=true;break;
  case 'clearQuery':f['筛选房间']='';break;
  case 'clearSearch':f['标题或作者']='';break;
  case 'playVideo':go('route.ArchivePlayer');return true;
  case 'chatNow':s.reconnected=true;s.skipped=false;break;
  case 'chatSkip':s.skipped=true;paint();iframeDoc.querySelector('[data-sc="chatNow"]')?.focus({preventScroll:true});return true;
  case 'planToggle':{
   const id=p.rules[j][0];s.maintenance[id]=!s.maintenance[id];break
  }
  case 'gridQuality':case 'gridComments':
   if(!s.recordDraft||!ownsRecord(s.recordDraft.room)||j>(act==='gridQuality'?5:2))return true;
   s.recordDraft[act==='gridQuality'?'quality':'comments']=j;paint();return true;
  case 'gridApply':
   if(s.recordDraft?.room!==j||!ownsRecord(j))return true;
   (s.recordOptions??=new Map()).set(j,{...s.recordDraft});
   closeRecordMenu();paint();iframeDoc.querySelector('.v63RoomRecord')?.focus({preventScroll:true});return true;
  case 'gridDismiss':closeRecordMenu();paint();iframeDoc.querySelector('.v63RoomRecord')?.focus({preventScroll:true});return true;
  case 'gridSettings':case 'gridLibrary':case 'gridRecord':{
   if(!wall||!ownsRecord(j))return true;
   if(act==='gridSettings'){
    s.recordDraft={room:j,quality:0,comments:0,...s.recordOptions?.get(j)};
    paint();iframeDoc.querySelector('.v63GridOptions .s63pick')?.focus({preventScroll:true});return true
   }
   closeRecordMenu();
   if(act==='gridLibrary'){go('ui.record.filters');return true}
   const recorded=s.recordings??=new Set();
   if(recorded.has(j))recorded.delete(j);else recorded.add(j);
   paint();iframeDoc.querySelector('.v63RoomRecord')?.focus({preventScroll:true});return true
  }
  case 'slot':
   if(i===154&&j!==s.slot){
    const from=s.slot;
    if(s.recordSlot===from||s.recordSlot===j)closeRecordMenu();
    [s.wall[from],s.wall[j]]=[s.wall[j],s.wall[from]];
    if(s.sound===from)s.sound=j;else if(s.sound===j)s.sound=from
   }
   s.slot=j;break;
  case 'sound':s.slot=j;s.sound=s.sound===j?-1:j;break;
  case 'swap':case 'assign':{
   const k=act==='swap'?0:s.slot,c=act==='swap'?s.slot||1:s.wall.indexOf(j);
   if(s.recordSlot===c||s.recordSlot===k)closeRecordMenu();
   if(c>=0){
    [s.wall[c],s.wall[k]]=[s.wall[k],s.wall[c]];
    if(s.sound===c)s.sound=k;else if(s.sound===k)s.sound=c
   }else s.wall[k]=j;
   if(l==='multiPick'){done();return true}break
  }
  case 'less':case 'plus':s.cursor=Math.max(0,Math.min(3600,s.cursor+(act==='less'?-10:10)));break;
  case 'speed':s.speed=Number(v[j]);break;
  case 'slower':case 'faster':s.speed=Math.max(.25,Math.min(4,Math.round((s.speed+(act==='slower'?-.05:.05))*100)/100));break;
  case 'prev':case 'next':{
   const d=new Date(s.year,s.month-1+(act==='next'?1:-1),1);s.month=d.getMonth()+1;s.year=d.getFullYear();break
  }
  case 'date':{
   const d=s.year+'-'+String(s.month).padStart(2,'0')+'-'+String(j).padStart(2,'0');
   if(s.end){s.start=d;s.end=''}else if(d<s.start){s.end=s.start;s.start=d}else s.end=d;break
  }
  case 'later':case 'earlier':{
   const [h,q]=f['时间'].split(':').map(Number),v=((h*60+q||0)+1440+(act==='later'?1:-1))%1440;
   f['时间']=[Math.floor(v/60),v%60].map(x=>String(x).padStart(2,'0')).join(':');break
  }
  case 'color':s.color=j;break;
  case 'style':s.style=j;break;
  case 'channel':s.channel=j;break;
  case 'directLevel':s.pickLink='quality';break;
  case 'directRoute':s.pickLink='route';break;
  case 'closePick':s.pickLink='';break;
  case 'directPick':
   if(s.pickLink==='quality')s.index=j;else s.channel=j;
   s.pickLink='';break;
  case 'fetchExample':reset();say('已重新载入示例画质和线路');break;
  case 'copyExample':say(v[s.index]+' · 线路 '+((s.channel||0)+1)+' · 离线演示，未写入剪贴板');return true;
  case 'preset':s.index=j;f[note]='';break;
  case 'option':
   if(i===129&&j===1)return true;
   if(n.closest('[data-sc]').dataset.held){delete n.closest('[data-sc]').dataset.held;return true}
   if(word==='自定义日期'){dest(168);return true}
   if(p.byQuality&&j!==s.index){
    const lines=p.byQuality[s.index]||[],next=p.byQuality[j]||[];
    const format=x=>(x||'').split(' · ').slice(0,2).join(' · ');
    const key=format(lines[s.channel||0]);
    s.channel=Math.max(0,next.findIndex(x=>format(x)===key))
   }
   s.index=j;
   if(l==='collection'){
    const parent=sceneSessions.get(demoRoom.collectionOrigin);
    if(parent?.kind==='theater'&&parent!==s){
     parent.replayGroup=j;parent.collectionTitle=v[j];parent.limit=8
    }
    delete demoRoom.collectionOrigin
   }
   if(['quality','line','collection','mode'].includes(l)){done();return true}break;
  case 'reset':reset();break;
  case 'removeItem':{
   s.removed=word.slice(3);s.hidden.add(s.removed);s.banner=true;
   const wordAtRemoval=s.removed;
   clearTimeout(s.undoTimeout);
   s.undoTimeout=setTimeout(()=>{
    if(s.removed!==wordAtRemoval)return;
    s.removed='';s.banner=false;
    if(sceneSessions.get(current.key)===s&&present)paintScene63(s)
   },6000);
   break
  }
  case 'undo':clearTimeout(s.undoTimeout);s.hidden.delete(s.removed||'广告');s.removed='';s.cleared=false;s.banner=false;break;
  case 'clearLog':s.cleared=true;break;
  case 'choose':case 'episode':done();return true;
  case 'save':
   if(i===129&&s.index===1)return true;
   if(i===70){close();say('已保留本地播放');return true}
   if(l==='prompt'){dest(12);return true}
   for(const parent of sceneSessions.values()){
    if(parent===s||parent.kind!=='theater')continue;
    if(l==='speed')parent.speed=s.speed;
    if(l==='filter')parent.fields['标题或作者']=f['标题或作者'];
    if((l==='dates'||l==='datePick')&&parent.p.seq>=156&&parent.p.seq<=172){
     // Dates belong to the Studio fixture, whose newest item is Nov 24.
     const offset=n=>new Date(Date.UTC(2026,10,24-n)).toISOString().slice(0,10);
     const dates=[null,[offset(0),offset(0)],[offset(1),offset(1)],
      ...[3,7,30,90,365].map(n=>[offset(n-1),offset(0)]),
      ['2026-01-01',offset(0)],['2025-01-01','2025-12-31']];
     if(l==='datePick'&&s.index>=dates.length){dest(168);return true}
     parent.dates=l==='dates'?[s.start,s.end]:dates[s.index];
     parent.cleared=!parent.dates
    }
    if(l==='sort'&&parent.p.layout==='videos')parent.sort=s.index;
    if(l==='wipe'&&parent.p.seq===158)parent.cleared=true
   }
   done();return true;
  case 'jump':case 'act':{
   if(wall&&word==='切换直播间'){dest(136);return true}
   if(/^(移除|从列表移除|关闭本格|取消标记)/.test(word)){pending(word+'？','仅在当前示例生效。',done);return true}
   if(word==='回到顶部'){dest(79);return true}
   if(word.startsWith('恢复')){reset();break}
   const d=m.go[word]||(word.includes('节目单')?m.go['节目单']:null);
   if(d){if(typeof d==='number')dest(d);else go(d);return true}
   const opts=word==='推荐标签'?['户外','音乐']:wall&&word==='位置'?['右上角','右下角','左下角','左上角']:m.cycle[word];
   if(opts){const key='setting'+word;f[key]=opts[(opts.indexOf(f[key]||opts[0])+1)%opts.length];break}
   say(word+' · 由宿主接收操作');return true
  }
  case 'check':case 'all':case 'invert':return false;
  default:say(word+' · 本地预览');return true
 }
 paint();return true
}
