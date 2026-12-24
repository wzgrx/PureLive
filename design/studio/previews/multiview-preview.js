// Keep the focused slot, source and audible room distinct within preview.
const multiStates=new Map();
const viewCapacity=layout=>frame.viewCount63(layout);
function enterMulti(){
 if(!present||current.id!=='route.Multiview')return;
 const s=multiStates.get(current.key);
 if(s)redrawMulti(s);else multiStates.set(current.key,frame.viewingData(current.stage))
}
function redrawMulti(s,focus='',reset=false){
 const app=iframeDoc.querySelector('#app'),scrolled=app.querySelector('.pickScroll')?.scrollTop||0;
 app.innerHTML=frame.viewing(s);
 for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 for(const node of demoTargets()){node.tabIndex=0;node.style.cursor='pointer';node.setAttribute('role','button')}
 const list=app.querySelector('.pickScroll');if(list)list.scrollTop=reset?0:scrolled;
 const node=focus?app.querySelector(focus):null;
 if(node){node.focus({preventScroll:true});node.scrollIntoView({block:'nearest',inline:'nearest'})}
 armWallCaption63(s);
}
function exitMultiFull(){
 const s=multiStates.get(current.key);
 if(!s?.full||current.id!=='route.Multiview')return false;
 s.full=false;redrawMulti(s,'.expandViewing');return true
}
function previewWallCaption63(s){
 const use=s.full?'fullCaption':'regularCaption';
 const captions={fullCaption:{...s.fullCaption},regularCaption:{...s.regularCaption}};
 const all=['左上角','右上角','左下角','右下角'];
 function showOptions(key){
  const style=captions[key],full=key==='fullCaption';
  const toggle=(label,field)=>B(label+(style[field]?' · 开启':' · 关闭'),()=>{
   style[field]=!style[field];
   if(field==='keep'&&style.keep)style.autoHide=false;
   if(field==='autoHide'&&style.autoHide)style.keep=false;
   closeModal();showOptions(key)
  },style[field]?'wide solid':'wide');
  modal('标题设置 · '+(full?'全屏模式':'常规模式'),
   B(full?'编辑常规模式':'编辑全屏模式',()=>{closeModal();showOptions(full?'regularCaption':'fullCaption')},'wide'),
   toggle('显示直播间标题','titles'),
   B('画面文字位置 · '+all[style.place??2],()=>{
    closeModal();
    modal('画面文字位置',...all.map((place,i)=>B(place,()=>{
     style.place=i;closeModal();showOptions(key)
    },(style.place??2)===i?'wide solid':'wide')))
   },'wide'),
   toggle('自动收起直播间标题','autoHide'),toggle('收起控件后保留画面文字','keep'),
   B('应用',()=>{Object.assign(s,captions);closeModal();redrawMulti(s,'.viewSettings')},'wide solid'))
 }
 showOptions(use)
}
function chooseWallSource63(s,index){
 const go=(name='',topicIndex=0)=>{
  s.source=index;s.query='';s.more=false;s.topicName=name;s.topicIndex=topicIndex;
  redrawMulti(s,'.sourceChoice .on',true)
 };
 const choices=(name,items,fn)=>modal(name,...items.map((label,i)=>B(label,()=>{closeModal();fn(label,i)},'wide')));
 if(index<4){go();return}
 if(index===6){choices('关注的分区 · 离线示例',['虎牙 · 星秀','YouTube · 新闻直播','哔哩哔哩 · 绘画'],go);return}
 const areas=[['绘画','虚拟主播','户外'],['星秀','游戏','音乐'],['正在直播','新闻直播','游戏直播','体育直播']];
 choices('选择平台 · 本地示例',['哔哩哔哩','虎牙','YouTube'],(site,i)=>{
  if(index===4){go(site+' · 热门',i);return}
  choices(site+' · 分区',areas[i],(label,j)=>go(site+' · '+label,i+j))
 })
}
function armWallCaption63(s){
 clearTimeout(s.captionTimer);
 const style=frame.wallCaption63(s);
 if(!style.autoHide)return;
 const target=iframeDoc.querySelector('.multi63 .viewWall');
 if(!target)return;
 const reveal=()=>{
  clearTimeout(s.captionTimer);
  target.classList.remove('captionAway63');
  s.captionTimer=setTimeout(()=>{
   if(target.isConnected&&present&&multiStates.get(current.key)===s)target.classList.add('captionAway63')
  },3000)
 };
 target.onpointerdown=target.onkeydown=reveal;reveal()
}
function multiClick(n){
 if(current.id!=='route.Multiview'||!n.closest('.multi63'))return false;
 const s=multiStates.get(current.key),cap=viewCapacity(s.layout);
 const firstSound=()=>s.rooms.slice(0,viewCapacity(s.layout)).findIndex(id=>id!=null);
 const muteAll=()=>{
  if(s.sound>=0)s.mutedRoom=s.rooms[s.sound];
  s.sound=-1
 };
 const layout=l=>{
  const hadSound=s.sound>=0;
  if(l==='single'&&s.active>0){
   const a=s.active;[s.rooms[0],s.rooms[a]]=[s.rooms[a],s.rooms[0]];
   if(s.sound===a)s.sound=0;else if(s.sound===0)s.sound=-1
  }
  s.layout=l;
  const max=viewCapacity(l);
  while(s.rooms.length<max){
   const candidate=Array.from({length:12},(_,i)=>i).find(i=>!s.rooms.includes(i));
   s.rooms.push(candidate??null)
  }
  if(s.active>=max)s.active=0;
  if(hadSound&&(s.sound<0||s.sound>=max))s.sound=firstSound();
  redrawMulti(s,l==='focus'&&!frame.viewModes63().includes(l)?'.moreLayouts':'.modeStrip .on')
 };
 const focusPlan=()=>{
  let low=!!s.smallCellsLowQuality;
  const toggle=B('',()=>{
   low=!low;paint()
  },'wide');
  function paint(){
   toggle.textContent='小画面优先流畅 · '+(low?'开启':'关闭');
   toggle.setAttribute('aria-pressed',String(low));toggle.classList.toggle('solid',low)
  }
  paint();
  modal('主次分栏',E('p','','第 1 格为主画面。和其他格交换时，声音仍跟随原房间。'),toggle,
   E('p','','仅对分栏小画面生效，手动选择的画质优先。'),
   B('取消',closeModal),B('应用',()=>{
    s.smallCellsLowQuality=low;closeModal();layout('focus')
   },'solid'))
 };
 const cellSettings=()=>{
  const muted=new Set(s.mutedChat),before=s.rooms.slice(0,cap),panel=E('section','multiPolicy63');
  for(const [i,id] of before.entries()){
   const host=id==null?'尚未选台':frame.wallLabels63(id,s);
   const label=E('label','wallToggle63','第 '+(i+1)+' 格 · '+host),check=E('input');
   check.type='checkbox';check.checked=!muted.has(i);
   check.onchange=()=>{if(check.checked)muted.delete(i);else muted.add(i)};
   label.append(check);panel.append(label)
  }
  modal('逐格设置',panel,B('取消',closeModal),B('应用',()=>{
   closeModal();
   if(multiStates.get(current.key)!==s||cap!==viewCapacity(s.layout)||before.some((id,i)=>s.rooms[i]!==id))return;
   s.chatOn=true;s.chatRange='custom';s.mutedChat=[...muted];
   redrawMulti(s,'.viewSettings')
  },'solid'))
 };
 const chatSettings=()=>{
  const index=s.active;
  const change=fn=>{fn();closeModal();redrawMulti(s,'.viewSettings');chatSettings()};
  const muted=s.mutedChat.includes(index);
  const choices=[['active','仅选中画面'],['audible','跟随出声画面'],['all','全部画面']];
  modal('多画面弹幕',E('p','','第 '+(index+1)+' 格 · 开关保留在此格，显示时机由弹幕范围决定。'),
    B('本格弹幕 · '+(s.chatOn&&!muted?'开启':'关闭'),()=>change(()=>{
     if(s.chatOn&&!muted)s.mutedChat.push(index);
     else{s.mutedChat=s.mutedChat.filter(i=>i!==index);s.chatOn=true}
    }),'wide'),
    E('p','','弹幕范围'),
    B('未开启',()=>change(()=>s.chatOn=false),!s.chatOn?'wide solid':'wide'),
    ...choices.map(([key,text])=>B(text,()=>change(()=>{s.chatOn=true;s.chatRange=key}),
     s.chatOn&&s.chatRange===key?'wide solid':'wide')),
    B('逐格设置',()=>{closeModal();cellSettings()},s.chatOn&&s.chatRange==='custom'?'wide solid':'wide'),
    B('完成',()=>{closeModal();redrawMulti(s,'.viewSettings')},'wide'))
 };
 const select=i=>{
  const old=s.rooms.indexOf(i),at=s.active,wasEmpty=firstSound()<0,hadSound=s.sound>=0;
  if(old!==at){
   if(old!==-1){
    if(s.sound===old)s.sound=at;
    else if(s.sound===at)s.sound=old<cap?old:-1;
    s.rooms[old]=s.rooms[at]
   }
   s.rooms[at]=i;
   if(wasEmpty)s.sound=at;
   else if(hadSound&&s.sound<0)s.sound=firstSound()
  }
  s.query='';redrawMulti(s,'.active',true)
 };
 if(n.matches('.cell')){s.active=+n.dataset.slot;if(s.rooms[s.active]===null)s.full=false;redrawMulti(s,'.active')}
 else if(n.matches('[data-candidate]'))select(+n.dataset.candidate);
 else if(n.matches('.modeStrip .opt'))layout(frame.viewModes63()[qa('.opt',n.parentNode).indexOf(n)]);
 else if(n.matches('.moreLayouts')){
  const labels=['单画面','左右双画面','四宫格','主辅叠加','上下双画面','1×4 竖排','主次分栏 · 1 主 3 小'];
  const layouts=['single','duo','grid','floating','stacked','vertical','focus'];
  if(s.largeWall){
   layouts.push('five','six');
   labels.push('1 主 4 辅 · 四角','1 主 5 辅 · 四角与中央')
  }
  modal('画面布局',...labels.map((title,i)=>B(title,()=>{closeModal();if(layouts[i]==='focus')focusPlan();else layout(layouts[i])},layouts[i]===s.layout?'wide solid':'wide')))
 }else if(n.matches('.sourceChoice .opt')){
  chooseWallSource63(s,frame.wallShelfTabs63(s.source)[qa('.opt',n.parentNode).indexOf(n)])
 }else if(n.matches('.wallMoreSources63')){
  const labels=frame.wallShelfLabels63();
  modal('更多来源',...[0,2,1,4,3,5,6].map(i=>
   B(labels[i],()=>{closeModal();chooseWallSource63(s,i)},s.source===i?'wide pale':'wide')),B('取消',closeModal))
 }else if(n.matches('.wallBrowse63')){
  chooseWallSource63(s,s.source===4?4:5)
 }else if(n.matches('.wallSort63')){
  const orders=s.orders??={};
  modal('排序 · 仅本次多画面',...['默认顺序','反向排列','主播名升序','主播名降序','在线人数从多到少'].map((label,i)=>
    B(label,()=>{orders[s.source]=i;closeModal();redrawMulti(s,'.wallSort63',true)},(orders[s.source]||0)===i?'wide solid':'wide')))
 }else if(n.matches('.wallNext63')){
  s.more=true;redrawMulti(s,'.sourceChoice .on')
 }else if(n.matches('.expandViewing,.fullPick')){
  s.full=n.matches('.expandViewing')&&!s.full;
  redrawMulti(s,s.full?'.expandViewing':'.active')
 }else if(n.matches('.wallMix63')){
  s.mixed=!s.mixed;redrawMulti(s,'.wallMix63')
 }else if(n.matches('.wallMute63')){
  if(s.sound>=0)muteAll();
  else{
   const old=s.mutedRoom==null?-1:s.rooms.slice(0,cap).indexOf(s.mutedRoom);
   s.sound=old>=0?old:firstSound()
  }
  redrawMulti(s,'.wallMute63')
 }else if(n.matches('.pickAudio')){
  const options=s.rooms.slice(0,cap).map((r,i)=>[r,i]).filter(([r])=>r!==null);
  modal('声音来源',...options.map(([r,i])=>B((i+1)+' 号 · '+frame.wallLabels63(r,s),()=>{closeModal();s.sound=i;s.mixed=false;redrawMulti(s,'.pickAudio')},!s.mixed&&s.sound===i?'wide solid':'wide')),B('全部静音',()=>{closeModal();muteAll();redrawMulti(s,'.pickAudio')},'wide'))
 }else if(n.matches('.searchbox')){
  const input=E('input');input.type='search';input.value=s.query;input.placeholder='主播、标题、房间号或链接';
  const key=current.key,slot=s.active,source=s.source,oldLayout=s.layout,oldRooms=s.rooms.slice();
  const sameSelection=()=>current.key===key&&multiStates.get(key)===s&&s.active===slot&&
   s.source===source&&s.layout===oldLayout&&oldRooms.every((id,i)=>s.rooms[i]===id);
  const filter=()=>{
   if(!sameSelection()){closeModal();return}
   const raw=input.value.trim(),links=findRoomLinks(raw);
   if(links===null){s.query=raw;closeModal();redrawMulti(s,'.searchbox',true);return}
   if(!links.length){say('未识别直播间链接，请检查原始地址或分享内容');return}
   const choose=label=>{
    closeModal();
    if(!sameSelection())return;
    if(label.includes('需在客户端')){say(label);return}
    const labels=s.linkLabels??={};
    for(const id of Object.keys(labels))if(!s.rooms.includes(+id))delete labels[id];
    let id=12;
    while(labels[id]&&labels[id]!==label)id++;
    labels[id]=label;select(id);
    say('已在第 '+(slot+1)+' 格显示链接示例，未联网')
   };
   if(links.length===1){choose(links[0]);return}
   closeModal();
   modal('选择要打开的直播间',...links.map(label=>B(label,()=>choose(label),'wide')),B('取消',closeModal,'wide'))
  };
  input.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing){e.preventDefault();filter()}};
  modal('查找直播间',input,B('查找',filter,'solid'));input.focus()
 }else if(n.matches('.empty .btn')){s.query='';redrawMulti(s,'.searchbox',true)}
 else if(n.matches('.displayPrefs'))previewTo('ui.multi.settings');
 else if(n.matches('.viewSettings')){
  const clear=B('移除此格画面',()=>{closeModal();s.rooms[s.active]=null;if(s.sound===s.active)s.sound=firstSound();s.full=false;redrawMulti(s,'.active')},'wide');
  modal('第 '+(s.active+1)+' 格',
    B('标题设置',()=>{closeModal();previewWallCaption63(s)},'wide'),
    ...(s.rooms[s.active]!=null?[B('多画面弹幕',()=>{closeModal();chatSettings()},'wide')]:[]),
    ...(s.layout==='focus'?[B('主次分栏设置',()=>{closeModal();focusPlan()},'wide')]:[]),
    B('定时轮播'+(s.turns?.rotate?' · 已开启':''),()=>multiRules63(s,'cycle'),'wide'),
    B('播放失败自动换台'+(s.turns?.fallback?' · 已开启':''),()=>multiRules63(s,'failure'),'wide'),
    B('为这一格选台',()=>{closeModal();s.full=false;redrawMulti(s,'.searchbox')},'wide'),...s.rooms.slice(0,cap).flatMap((r,i)=>i===s.active?[]:[B('和第 '+(i+1)+' 格交换',()=>{
   closeModal();const a=s.active;[s.rooms[i],s.rooms[a]]=[s.rooms[a],s.rooms[i]];
   if(s.sound===i)s.sound=a;else if(s.sound===a)s.sound=i;
   s.active=i;redrawMulti(s,'.active')
  },'wide')]),clear)
 }else return false;
 return true
}

// Demonstrate a single turn with board data. The preview has no player,
// network requests or timer behind a closed board.
function multiRules63(s,mode){
 const cap=viewCapacity(s.layout);
 const base=s.turns??{period:60,rotate:false,fallback:false,slots:Array.from({length:6},(_,i)=>({rotate:i===0,source:'all',order:'ordered',fallback:true}))};
 const draft=clone(base);
 while(draft.slots.length<cap)draft.slots.push({rotate:false,source:'all',order:'ordered',fallback:true});
 const cycling=mode==='cycle';
 const sources={all:['关注',[0,1,2,3,4,5,6,7]],queue:['轮播列表',[0,1,2,3]],tag:['标签 · 游戏',[4,5,0,2]],talk:['标签 · 聊天',[1,3,6,7]],recent:['历史记录',[7,2,4,8,9]],popular:['热门',[9,10,11,5,0,2]]};
 const panel=E('section','multiPolicy63');
 const addSwitch=(parent,title,checked,change)=>{
  const row=E('label','wallToggle63',title),check=E('input');
  check.type='checkbox';check.checked=checked;check.onchange=()=>change(check.checked);
  row.append(check);parent.append(row);return check
 };
 const choose=(parent,title,items,value,change)=>{
  const row=E('label','wallChoice63',title),select=opts(E('select'),items,value);
  select.onchange=()=>change(select.value);row.append(select);parent.append(row)
 };
 const fields=[];
 const update=()=>{
  for(const [i,check,body] of fields){
   check.disabled=!(cycling?draft.rotate:draft.fallback);
   if(body)body.hidden=check.disabled||!draft.slots[i].rotate
  }
 };
 addSwitch(panel,cycling?'定时轮播':'多画面自动换台',cycling?draft.rotate:draft.fallback,on=>{
  if(cycling)draft.rotate=on;else draft.fallback=on;update()
 });
 if(cycling)choose(panel,'轮播间隔',[15,30,60,120,300,600,1800,3600].map(n=>[n,n+' 秒']),draft.period,n=>draft.period=+n);
 for(let i=0;i<cap;i++){
  const rule=draft.slots[i],cell=E('section','wallRule63');
  const target=cycling?'rotate':'fallback';
  const check=addSwitch(cell,'画面 '+(i+1)+(cycling?' · 参与轮播':' · 故障时换台'),rule[target],on=>{rule[target]=on;update()});
  const body=cycling?E('div','wallFields63'):null;
  if(body){
   choose(body,'轮播来源',Object.entries(sources).map(([id,v])=>[id,v[0]]),rule.source,v=>rule.source=v);
   choose(body,'轮播顺序',[['ordered','按列表顺序'],['reverse','倒序'],['shuffled','随机播放']],rule.order,v=>rule.order=v);
   cell.append(body)
  }
  fields.push([i,check,body]);panel.append(cell)
 }
 update();
 const message=E('div','wallNote63','仅使用本页示例。手动预览一次切换，声音和选中位置保留在原格。');
 message.setAttribute('role','status');panel.append(message);
 const apply=simulate=>{
  const active=Array.from({length:cap},(_,i)=>i).filter(i=>cycling?draft.rotate&&draft.slots[i].rotate:draft.fallback&&s.active===i&&draft.slots[i].fallback);
  if(cycling&&draft.rotate&&!active.length){message.textContent='请至少选择一个可见画面';return}
  if(simulate&&!active.length){message.textContent=cycling?'请先开启轮播':'请先为当前格开启故障换台';return}
  if(simulate){
   const available=new Set(s.rooms.filter((n,i)=>!active.includes(i)&&n!=null));
   let best=null;
   const plans=active.map(i=>{
    const r=draft.slots[i],from=s.rooms[i],line=[...sources[cycling?r.source:'all'][1]];
    if(r.order==='reverse'&&cycling)line.reverse();
    if(r.order==='shuffled'&&cycling){
     for(let k=line.length-1;k>0;k--){const at=Math.floor(Math.random()*(k+1));[line[k],line[at]]=[line[at],line[k]]}
    }else if(line.includes(from))line.push(...line.splice(0,line.indexOf(from)+1));
    return [...line.filter(n=>n!==from&&!available.has(n)).slice(0,cap),from]
   });
   const visit=(at,rooms,score)=>{
    if(best&&score>=best.score)return;
    if(at===active.length){best={rooms:[...rooms],score};return}
    const i=active[at];
    for(const [rank,n] of plans[at].entries()){
     if(n!=null&&available.has(n))continue;
     if(n!=null)available.add(n);
     rooms[i]=n;visit(at+1,rooms,score+(n===s.rooms[i]?cap*cap+1:rank));
     if(n!=null)available.delete(n)
    }
   };
   visit(0,[...s.rooms],0);
   if(!best||best.rooms.every((v,i)=>s.rooms[i]===v)){message.textContent='暂无可接替的画面，已保留当前布局';return}
   if(s.rooms.slice(0,cap).every(id=>id==null))s.sound=best.rooms.slice(0,cap).findIndex(id=>id!=null);
   const mutedSlot=s.mutedRoom==null?-1:s.rooms.indexOf(s.mutedRoom);
   if(mutedSlot>=0)s.mutedRoom=best.rooms[mutedSlot];
   s.rooms=best.rooms
  }
  s.turns=draft;
  closeModal();redrawMulti(s,'.viewSettings')
 };
 if(!cycling){
  panel.append(E('p','', '正常播放时每分钟核对可换台画面。明确下播先重试原房间，查询超时保留画面。'));
  panel.append(B('模拟查询超时',()=>{message.textContent='未确认下播。画面、选格和声音保持原样。'},'wide'),
   B('模拟原房间恢复',()=>{message.textContent='原房间已恢复播放，本次不再查找候选。'},'wide'));
 }
 panel.append(B(cycling?'预览下一轮':'模拟原房间重试仍失败',()=>apply(true),'wide'),B('应用',()=>apply(false),'wide solid'));
 modal(cycling?'定时轮播':'播放失败自动换台',panel)
}
