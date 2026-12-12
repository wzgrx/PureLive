// Local editing demo. No clipboard, file, network, pairing or OS side effects.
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
 if(l==='parts'||l==='restore'||i===192)enabled=!!s.picked.size;
 if(l==='files')enabled=i===101||!!(i===100?field('文件名'):s.fileName);
 if(l==='window')enabled=['宽度','高度'].every(k=>/^\d+$/.test(field(k))&&+field(k)>=400&&+field(k)<=16384);
 if(['server','form','install'].includes(l))enabled=[...el.querySelectorAll('.s63panel [data-sfield]')].every(k=>k.value.trim()||k.dataset.sfield.includes('可选')||k.dataset.sfield==='User-Agent');
 if(i===180)enabled=enabled&&/^https?:\/\/[^/\s]+/.test(field('订阅地址'));
 const save=el.querySelector('[data-sc=accept]');
 if(save)save.disabled=!enabled;
 const connect=el.querySelector('[data-sc=cmd][aria-label=连接]');
 if(connect)connect.disabled=!code();
 const send=el.querySelector('[data-sc=cmd][aria-label=发送到电视]');
 if(send)send.disabled=!field('关键词');
 for(const [caption,name] of [['推送并播放',i===170?'链接':'直播间链接或口令'],['输入到接收端','文字']]){
  const button=el.querySelector('[data-sc=cmd][aria-label="'+caption+'"]');
  if(button)button.disabled=!field(name);
 }
}
function bindTools63(el,s){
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
 if(w){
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
function toolsAction63({s,a,j,act,word,n,go,close,paint,toggle,pending}){
 const {seq:i,layout:l,options:v,note:u}=s.p,m=s.kit,f=s.fields;
 const open=k=>go(m.target[k]),done=()=>{close();say(word+' · 仅为本地预览')};
 if(n.closest('[disabled],[inert]'))return true;
 if(act==='accept'){
  if(l==='restore'&&s.tab===1)open(119);
  else if([57,59,102].includes(i))open(58);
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
  case 'toolSearch':open(4);return true;
  case 'star':toggle(s.follow,j);break;
  case 'importSrc':open(177);return true;
  case 'epg':if(s.tab===0||s.tab===1&&j<4)open(189);else say(s.tab===1&&j===4?'当前正在直播':'节目尚未开始');return true;
  case 'toLive':open(187);return true;
  case 'stop':s.hide=true;break;
  case 'badge':open(194);return true;
  case 'osMenu':open(67+j);return true;
  case 'fl':if(word==='返回'||word==='关闭'){close();return true}
   if(word==='缩放')s.z=s.z===1?1.23:1;else if(word==='收起'||word==='展开')s.hide=!s.hide;else if(word==='静音'||word==='有声')s.mute=!s.mute;else s.off=!s.off;break;
  case 'event':s.page=j;break;
  case 'swatch':f['颜色码']=word;break;
  case 'chip':case 'load':case 'font':s.index=j;break;
  case 'emptyQuery':for(const x of iframeDoc.querySelectorAll('[data-sfield]'))f[x.dataset.sfield]='';break;
  case 'val':f['自定义数值']=v[j];break;
  case 'insert':{
   const x=f['每页数量']?.trim()||'';
   if(!/^\d{1,3}$/.test(x)||+x<1||+x>100||s.sizes.includes(String(+x))){say('请输入 1 至 100 之间未用过的数量');return true}
   s.sizes.push(String(+x));f['每页数量']='';break
  }
  case 'remove':if(s.sizes.length>1)s.sizes.splice(j,1);else say('至少保留一个选项');break;
  case 'site':if(l==='sites')done();return true;
  case 'lang':if(j===0)s.picked.clear();else if(j===1)s.picked=new Set([2,4]);else toggle(s.picked,j);break;
  case 'window':[f['宽度'],f['高度']]=v[j].split('×');break;
  case 'parent':s.folder=(s.folder||u).split('/').slice(0,-1).join('/')||'本地存储';s.fileName='';break;
  case 'file':if(word.endsWith('.json')){s.fileName=word;if(i===100)f['文件名']=word}else{s.folder=(s.folder||u)+'/'+word;s.fileName=''}break;
  case 'pickAll':s.picked=s.picked.size===v.length?new Set():new Set(v.map((_,k)=>k));break;
  case 'preset':s.tab=j;break;
  case 'zoom':s.z=s.z===1?2:1;break;
  case 'acc':s.index=j;break;
  case 'drop':pending('移除此账号？','仅影响本次预览中的已保存账号。',()=>{s.hidden.add(j);paint()});return true;
  case 'newQr':s.reloaded=true;break;
  case 'key':s.last=word;break;
  case 'enable':s.reloaded=true;break;
  case 'play':if(l==='mirror')s.hide=false;else s.off=!s.off;break;
  default:{
   if(word==='取消'||word==='收起'||word==='关闭'){close();return true}
   if(word==='清空'){f[i===186?'User-Agent':'登录信息']=''}
   else if(word==='选择图片')s.tick++;
   else if(word==='使用默认目录'&&i===203)f['上级目录']='Downloads';
   else if(word==='恢复默认'&&l==='type')s.fields={};
   else if(word==='保存我的方案'){demoRoom.toolPlan=s.index;say('方案已保存在预览会话中')}
   else if(word==='应用我的方案')s.index=demoRoom.toolPlan??0;
   else if(word==='重置'&&l==='templates')s.index=0;
   else if(word==='使用说明'||word==='预览操作菜单')s.about=!s.about;
   else if(word==='文字滚动'){const modes=['不滚动','仅主播名','仅时长'];f['滚动']=modes[(modes.indexOf(f['滚动']||'不滚动')+1)%3]}
   else if(word==='置顶'||word==='取消置顶')s.flags['顶置']=!s.flags['顶置'];
   else if(word==='播放'||word==='暂停'||word==='继续播放')s.off=!s.off;
   else if(word==='停止观看'||word==='停止查看'||word==='停止共享')s.hide=true;
   else if(word==='下一段'||word==='上一段')s.page=Math.max(-1,Math.min(1,s.page+(word==='下一段'?1:-1)));
   else if(word==='撤销配对')s.reloaded=true;
   else if(word==='取消等待')s.hidden.add(1);
   else {
    let dest=m.go[i+word]||m.go[word];
    const k=word==='发送到电视'?167:word==='连接'?(i===169?170:160):word==='下载'&&l==='releases'?57:i===173&&word.endsWith('配置')?(word==='接收配置'?154:153):0;
    if(k)open(k);else if(dest)go(dest);else say(word+' · 预览不调用系统或外部服务');
    return true
   }
  }
 }
 paint();return true
}
