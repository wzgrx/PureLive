// Navigation sessions only survive within interactive preview.
const tvDrafts=new Map();
function enterTv63(){
 if(!present||!iframeDoc.querySelector('.television63'))return;
 const old=tvDrafts.has(current.key);
 if(!old)tvDrafts.set(current.key,frame.tvState63());
 const s=tvDrafts.get(current.key);
 if(['tv.route.LivePlay','ui.tv.controls'].includes(current.id)&&demoRoom.tvSelected!=null){
  frame.tvUseRoom63(s,demoRoom.tvSelected);paintTv63(s,true)
 }else paintTv63(s,old)
}
function paintTv63(s,rebuild=true){
 const app=iframeDoc.querySelector('#app');
 if(rebuild){
  app.innerHTML=frame.television63(s);
  for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media)
 }
 const controls=app.querySelectorAll('[data-tel]');
 for(const n of controls){
  n.tabIndex=0;
  n.onfocus=()=>{s.index=Number(n.dataset.tel);app.querySelector('.tvfocus')?.classList.remove('tvfocus');n.classList.add('tvfocus')};
  n.oncontextmenu=e=>{e.preventDefault();n.focus();tvLift63(s)}
 }
 if(controls[s.index])demoFocus(controls[s.index])
}
function tvTo63(route){
 if(!route)return false;
 const [page,stage]=route.split('@');previewTo(page,stage);return true
}
function tvLift63(s){
 if(!['order','platform'].includes(s.page.type)||s.interactive[s.index]?.action==='保存顺序'||s.page.num===81&&s.index<4)return;
 if(s.moving==null)s.moving=s.index;else s.moving=null;
 paintTv63(s);say(s.moving!=null?'上下移动，确定放下，返回撤销。':'已放下')
}
function tvReorder63(s,d){
 const next=s.index+d,items=s.interactive;
 if(!items[next]||items[next].action==='保存顺序'||s.page.num===81&&next<4)return false;
 for(const attr of ['action','icon','hint','t','value']){
  const a=items[s.index],b=items[next];[a[attr],b[attr]]=[b[attr],a[attr]]
 }
 s.index=next;return true
}
function tvKey63(e){
 const s=tvDrafts.get(current.key);if(!s||!iframeDoc.querySelector('.television63'))return false;
 const b=s.interactive[s.index],k=e.key,h=k==='ArrowLeft'||k==='ArrowRight',v=k==='ArrowDown'||k==='ArrowUp',d=k==='ArrowDown'||k==='ArrowRight'?1:-1;
 if(k==='Escape'){
  if(s.page.num===2||s.page.num===245){
   const b=selectSpec(getRecord('tv.route.LivePlay'),current.profile,'clean');
   Promise.resolve(go(b)).then(()=>frame.focus());return true
  }
  if(s.moving!=null){
   while(s.index!==s.moving&&tvReorder63(s,Math.sign(s.moving-s.index))){}
   s.moving=null;paintTv63(s);return true
  }
  if(s.page.num===1&&s.index>=10){s.index=0;paintTv63(s);return true}
  if(!trail.length&&s.page.num===1){previewTo('ui.tv.exit');return true}
  return false
 }
 if(!b){
  if(k==='Enter'||k===' '){go(selectSpec(getRecord('tv.route.LivePlay'),current.profile,'main'));return true}
  if(h||v){previewTo(h?'ui.tv.room-list':'ui.tv.channel');return true}
  return false
 }
 if(k==='ContextMenu'||k==='Enter'&&e.repeat){if(s.moving==null)tvLift63(s);return true}
 if(v||h){
  if(s.moving!=null){if(v&&tvReorder63(s,d))paintTv63(s);return true}
  if(s.page.num===1&&s.index<10){
   if(h&&d<0)return true;
   s.index=h?10:(s.index+d+10)%10;paintTv63(s);return true
  }
  const match=String(b.value||'').match(/^(-?\d+(?:\.\d+)?)(%|dB)?$/);
  if(h&&match&&b.icon!=='edit'){
   const unit=match[2]||'',step=match[1].includes('.')?.5:unit==='%'?5:1;
   b.value=Math.max(unit==='dB'?-12:0,Math.min(unit==='dB'?12:unit==='%'?100:240,Number(match[1])+d*step))+unit;paintTv63(s);return true
  }
  if(v&&current.id==='tv.route.LivePlay'&&current.stage!=='lock'){previewTo('ui.tv.channel');return true}
 }
 return false
}
function tvEntry63(s,b){
 const origin=current.key,a=b.action,input=E('input'),error=E('p','');
 input.setAttribute('aria-label',a);input.maxLength=a==='标签名称'?15:2048;
 input.value=/^(输入|填写|主演|主播、|粘贴)/.test(b.value)?'':b.value;input.placeholder=b.value;
 function valid(t){
  if(!t)return false;
  const range={'播放秒数':[5,86400],'分钟数':[1,525600],'位置秒数':[0,100],'间隔分钟':[1,525600],'倒计时秒数':[1,31536000],'保留数量':[1,9999999]}[a];
  if(range)return /^\d+$/.test(t)&&Number(t)>=range[0]&&Number(t)<=range[1];
  if(['每天时间','时分'].includes(a))return /^(?:[01]\d|2[0-3]):?[0-5]\d$/.test(t);
  if(a==='本地日期')return /^\d{4}-\d\d-\d\d$/.test(t)&&Number.isFinite(Date.parse(t))&&new Date(t).toISOString().slice(0,10)===t;
  if(a==='标签名称'&&['户外','音乐','旅行','赛事'].includes(t))return false;
  if(['视频地址','直播间链接'].includes(a)){try{const url=new URL(t);return ['https:','http:'].includes(url.protocol)&&!url.username&&!url.password}catch{return false}}
  return true
 }
 const save=()=>{
  const value=input.value.trim();if(!valid(value)){error.textContent='请核对名称、格式和允许范围。';input.focus();return}
  closeModal();if(!present||origin!==current.key)return;
  b.value=value;paintTv63(s)
 };
 input.onkeydown=e=>{if(!e.isComposing&&e.key==='Enter'){e.preventDefault();save()}};
 modal(a,input,error,B('取消',closeModal),B('确定',save,'solid'));input.focus();input.select()
}
function tvAction63(n){
 const target=n.closest('[data-tel]'),s=tvDrafts.get(current.key);
 if(!target||!s)return false;
 const items=s.interactive,{type,num}=s.page;
 s.index=Number(target.dataset.tel);
 const b=items[s.index],a=b.action,stem=a.split(':')[0];
 const draw=()=>paintTv63(s);
 const back=()=>trail.length?backPreview():$('viewOnly').click();
 if(s.moving!=null||type==='order'&&a!=='保存顺序'){tvLift63(s);return true}
 if(['取消','关闭','返回','保留','保留全部','继续观看','稍后','结束分享','知道了','退出全屏'].includes(a)){back();return true}
 if(type==='form'&&b.icon==='edit'){tvEntry63(s,b);return true}
 if(type==='form'&&!['手机输入','批量选择','清空备注'].includes(a)){
  const first=items.find(x=>x.icon==='edit'&&/^(输入|填写|主播、|粘贴)/.test(x.value));
  if(first){s.index=first.index;tvEntry63(s,first);return true}
 }
 if(num===263&&a==='切换声音'){for(const r of items.slice(0,2))r.t=r.t.endsWith(' · 有声')?r.t.slice(0,-5).trim():r.t+' · 有声';draw();return true}
 if(a==='暂停'||a==='播放'&&type==='play'){b.t=b.t==='暂停'?'播放':'暂停';draw();return true}
 if(['关','开'].includes(b.value)){
  const req=items.find(r=>r.action==='同时录制弹幕');
  if(a==='包含礼物'&&req?.value==='关'){s.index=req.index;draw();say('先开启同时录制弹幕。');return true}
  b.value=b.value==='开'?'关':'开';draw();return true
 }
 if(['已显示','已隐藏'].includes(b.value)){b.value=b.value==='已显示'?'已隐藏':'已显示';draw();return true}
 if(type==='check'&&(['已选','未选'].includes(b.value)||['清空选择','全部平台'].includes(a))){
  for(const r of items)if(r.value&&(r===b||a==='清空选择'||a==='全部平台'))r.value=r===b&&b.value==='未选'||a==='全部平台'?'已选':'未选';
  draw();return true
 }
 if(stem==='select'||['全选','反选'].includes(a)){
  const selectable=items.filter(r=>r.action.startsWith('select:'));
  for(const r of selectable){
   if(type==='one')r.selected=r===b;
   else if(r===b||stem!=='select')r.selected=a==='全选'||!r.selected;
   r.value=r.selected?'✓':'○'
  }
  const note=s.nodes.find(r=>r.t?.startsWith('已选择 '));
  if(note)note.t='已选择 '+selectable.filter(r=>r.selected).length+' 项　　 确定键选择　　 返回键关闭';
  draw();return true
 }
 if(['matrix','colors','choice'].includes(type)){
  for(const r of items){r.selected=r===b;if(type==='choice')r.value=r.selected?'✓':''}
  draw()
 }
 if(stem==='room'){demoRoom.tvSelected=Number(a.split(':')[1]);tvDrafts.delete('tv.route.LivePlay--'+current.profile)}
 const route=frame.tvDestination63(num,stem);
 if(route&&route!==current.id+'@'+current.stage){tvTo63(route);return true}
 if(a==='清空备注'){items[0].value='';draw();return true}
 if(a==='关注'&&type==='play'){b.t=b.t==='关注'?'已关注':'关注';draw();return true}
 if(b.k==='chip'&&type!=='confirm'&&type!=='notice'){
  for(const r of items)if(r.k==='chip')r.selected=r===b;
  draw()
 }
 if(type==='confirm'||type==='notice'){say('预览只确认当前选择。');back();return true}
 say(a+' · 预览操作仅在本地显示。');return true
}
