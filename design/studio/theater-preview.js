// Preview-only. Never send chat, payments or stream URLs outside Studio.
function bindTheater63(el,s){
 const {p,kit:m}=s;
 if(p.seq===86&&demoRoom.theaterMessage&&!s.sender){
  Object.assign(s,demoRoom.theaterMessage);delete demoRoom.theaterMessage;paintScene63(s);return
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
  input.oninput=e=>{
   if(e.isComposing)return;
   if(name==='弹幕'){s.fields[name]=input.value;for(const x of el.querySelectorAll('[data-sc=sendLocal]'))x.disabled=!input.value.trim();return}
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
   else if(name==='回看'){s.fields[name]=v}
   else if(name==='回放进度'){s.cursor=v;bar.previousElementSibling.textContent=[Math.floor(v/60),v%60].map(q=>String(q).padStart(2,'0')).join(':')}
   else{
    if(name==='精细调节')s.speed=v;else s.fields[name]=v;
    bar.parentElement.querySelector('.s63link').textContent=v+(m.knobs[name]?.[3]||'×');
    const sample=el.querySelector('.v63Test');
    if(sample&&name==='字号')sample.style.fontSize=v+'px';
    if(sample&&name==='透明度')sample.style.opacity=v/100;
   }
  };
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
 const done=()=>{close();say(word+' · 仅本次预览')};
 const wall=i>=125&&i<=155;
 const reset=()=>{
  s.index=s.channel=0;s.speed=1;s.dates=null;s.cleared=true;s.color=undefined;f['标题或作者']='';
  for(const k of Object.keys(m.knobs))delete f[k]
 };
 if(n.closest('[inert]')||n.closest('[disabled]'))return true;
 switch(act){
  case 'letter':case 'space':case 'delKey':{
   const k=i===53?'筛选房间':'弹幕',v=f[k]||'';
   f[k]=a==='delKey'?[...v].slice(0,-1).join(''):v+(a==='space'?' ':word.toLowerCase());
   break
  }
  case 'hideKeys':s.keyboardHidden=true;break;
  case 'dest':
   if(j===88)s.read=true;
   if(j===86&&n.closest('.v63Line')){
    const el=n.closest('.v63Line').querySelector('.v63Words'),sender=el.querySelector('strong').textContent;
    demoRoom.theaterMessage={sender,message:el.textContent.slice(sender.length).trim()}
   }
   dest(j);return true;
  case 'expandPlayer':s.full=!(s.full??m.full.includes(i));s.exitFull=!s.full;break;
  case 'unlock':s.unlocked=true;break;
  case 'pause':s.paused=!s.paused;break;
  case 'chatToggle':s.chatOff=!s.chatOff;break;
  case 'mute':s.muted=!s.muted;break;
  case 'followRoom':s.off=!s.off;break;
  case 'hideSide':s.noSide=!s.noSide;break;
  case 'unzoom':s.scale=1;break;
  case 'combo':s.count++;break;
  case 'refresh':case 'retry':s.retried=true;say('已重新加载本地示例');break;
  case 'paid':s.paid=!!j;if(j)s.read=true;break;
  case 'paidTab':s.paidTab=j;break;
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
  case 'slot':s.slot=j;break;
  case 'sound':s.slot=j;s.sound=s.sound===j?-1:j;break;
  case 'swap':case 'assign':{
   const k=act==='swap'?0:s.slot,c=act==='swap'?s.slot||1:s.wall.indexOf(j);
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
  case 'preset':s.index=j;f[note]='';break;
  case 'option':
   if(n.closest('[data-sc]').dataset.held){delete n.closest('[data-sc]').dataset.held;return true}
   if(word==='自定义日期'){dest(168);return true}
   s.index=j;if(['quality','line','collection','mode'].includes(l)){done();return true}break;
  case 'reset':reset();break;
  case 'removeItem':s.removed=word.slice(3);s.hidden.add(s.removed);break;
  case 'undo':s.hidden.delete(s.removed||'广告');s.removed='';s.cleared=false;s.banner=false;break;
  case 'clearLog':s.cleared=true;break;
  case 'choose':case 'episode':done();return true;
  case 'save':
   if(l==='prompt'){dest(12);return true}
   for(const parent of sceneSessions.values()){
    if(parent===s||parent.kind!=='theater')continue;
    if(l==='speed')parent.speed=s.speed;
    if(l==='filter')parent.fields['标题或作者']=f['标题或作者'];
    if(l==='dates'&&parent.p.seq>=156){parent.dates=[s.start,s.end];parent.cleared=false}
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
   if(word==='跟发到本机'){dest(122);return true}
   say(word+' · 由宿主接收操作');return true
  }
  case 'check':case 'all':case 'invert':return false;
  default:say(word+' · 本地预览');return true
 }
 paint();return true
}
