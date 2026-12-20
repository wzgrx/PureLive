// One draft per device profile, shared between its category and search links.
const prefSessions=new Map();
let prefSearchRequested=false;
function prefDraft(){
 const pr=current.profile;
 if(!prefSessions.has(pr))prefSessions.set(pr,{});
 return prefSessions.get(pr)
}
// Change only the running preview. Original labels, ids, per-device
// drafts and the editor's layer selectors stay independent.
function usePreviewLanguage(){
 const value=present?prefDraft()['setting.language']:null;
 const names=lib.languageCodes||{};
 let code=names[value]||'zh';
 if(value==='跟随系统'){
  const supported=new Set(Object.values(names));
  code='zh';
  for(const tag of navigator.languages||[]){
   const [lang,...rest]=tag.toLowerCase().split('-');
   if(lang==='zh'){
    if(!rest.includes('hans')&&rest.some(t=>['hant','tw','hk','mo'].includes(t)))code='zh_Hant';
    break
   }
   if(supported.has(lang)){code=lang;break}
  }
 }
 frame.clientWords=lib.languageText?.[code]||{};
 iframeDoc.documentElement.lang=code.replace('_','-')
}
function prefScheme(values){
 const theme=values['setting.theme_mode'];
 const dark=theme&&theme!=='跟随系统'?theme==='深色':!!prof.dark;
 const body=iframeDoc.body;
 body.classList.toggle('dark',dark);body.classList.toggle('light',!dark);
 const black=dark&&values['setting.pure_black'];
 if(black)body.style.setProperty('--bg','#000');else body.style.removeProperty('--bg')
}
function enterPreferences(){
 const root=iframeDoc.querySelector('.preferences63');
 if(prefSearchRequested&&iframeDoc.querySelector('.optText')){
  prefSearchRequested=false;iframeDoc.querySelector('.optText').focus()
 }
 if(!root){iframeDoc.body.style.removeProperty('--bg');return}
 if(!present)return;
 const v=prefDraft();
 if(Object.keys(v).length)paintPreferences();
 else bindPreferences()
}
function paintPreferences(at='',focus=''){
 const app=iframeDoc.querySelector('#app'),v=prefDraft();
 const top=app.querySelector('.pfContent')?.scrollTop,side=app.querySelector('.sidePref')?.scrollTop;
 usePreviewLanguage();prefScheme(v);app.innerHTML=frame.preferences63(v);
 for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 bindPreferences();
 if(!at){frame.revealPrefs63();return}
 const pane=app.querySelector('.pfContent'),nav=app.querySelector('.sidePref');
 pane.scrollTop=top||0;if(nav)nav.scrollTop=side||0;
 const row=app.querySelector('[data-pf="'+at+'"]');
 if(row)demoFocus((focus&&row.querySelector(focus))||row)
}
function bindPreferences(){
 const app=iframeDoc.querySelector('.preferences63');
 const v=prefDraft(),s=frame.preferenceState63(current.id,v);
 for(const n of demoTargets()){n.tabIndex=0;n.style.cursor='pointer'}
 for(const button of app.querySelectorAll('[data-audience-site]')){
  button.onclick=e=>{
   e.stopPropagation();
   const key=button.dataset.audienceSite;
   if(button.disabled||!s.read('setting.audience_online'))return;
   const enabled=button.getAttribute('aria-checked')!=='true';
   (v.audienceSelection??={})[key]=enabled;
   button.setAttribute('aria-checked',String(enabled));
   button.querySelector('.toggle')?.classList.toggle('checked',enabled)
  }
 }
 for(const row of app.querySelectorAll('[data-pf]')){
  const id=row.dataset.pf,x=s.controls[id];
  if(x.kind==='toggle'||x.kind==='radio'){
   row.setAttribute('role',x.kind==='toggle'?'switch':'radio');row.setAttribute('aria-checked',s.read(id));
   const sw=row.querySelector('.toggle');if(sw)sw.setAttribute('aria-hidden','true')
  }else if(['status','segments','order','slider'].includes(x.kind)){row.tabIndex=-1;row.removeAttribute('role')}
  else row.setAttribute('role','button');
  const slider=row.querySelector('.pfRange');
  if(slider){
   slider.oninput=()=>{
    const num=Number(slider.value);
    v[id]=num;slider.style.setProperty('--pct',(num-x.low)*100/(x.high-x.low)+'%');
    row.querySelector('.pfMeter').textContent=num+(x.unit==='%'||!x.unit?'':' ')+x.unit;
    const preview=app.querySelector('.pfDemo');
    if(preview)preview.outerHTML=frame.prefsInfo63(s)
   }
  }
  for(const el of row.querySelectorAll('[data-pf-item]')){
   el.ondragstart=e=>e.dataTransfer.setData('text/plain','pf-order-'+el.dataset.pfItem);
   el.ondragover=e=>e.preventDefault();
   el.ondrop=e=>{
    e.preventDefault();
    const i=e.dataTransfer.getData('text/plain').match(/^pf-order-(\d+)$/);
    if(i)movePref(s,id,+i[1],+el.dataset.pfItem)
   }
  }
 }
 const active=app.querySelector('.tvfocus');if(active)active.focus({preventScroll:true})
}
function movePref(s,id,from,to){
 const values=[...s.read(id)];if(from<0||to<0||Math.max(from,to)>=values.length)return;
 values.splice(to,0,...values.splice(from,1));prefDraft()[id]=values;
 paintPreferences(id,'[data-pf-item="'+to+'"] button:not(:disabled)')
}
function previewExitRenewal63(s){
 const home=current.profile.startsWith('ios')||current.profile==='ipad';
 const label=key=>frame.uiText63(key);
 const minutes=parseInt(s.read('setting.auto_exit_minutes'),10)||120;
 const title=label(home?'定时返回首页':'定时退出');
 const hint=label(home?'{seconds} 秒后暂停并返回首页。':'{seconds} 秒后退出应用。');
 const text=E('p');text.setAttribute('aria-live','polite');
 const meter=E('progress');meter.max=3;
 const now=label(home?'返回首页':'立即退出');
 const more=label('重新计时 {minutes} 分钟').replace('{minutes}',minutes);
 const deadline=performance.now()+3000;
 const finish=renew=>{
  clearInterval(ticker);
  if(!text.isConnected||!$('modal').open)return;
  closeModal();say('仅预览 · '+(renew&&performance.now()<deadline?more:now))
 };
 function tick(){
  if(!text.isConnected||!$('modal').open){clearInterval(ticker);return}
  const left=Math.ceil((deadline-performance.now())/1000);
  if(left<=0){finish(false);return}
  if(meter.value!==left){
   meter.value=left;text.textContent=hint.replace('{seconds}',String(left))
  }
 }
 const restart=B(more,()=>finish(true),'solid');
 modal(title,text,meter,B(now,()=>finish(false)),restart);
 const ticker=setInterval(tick,100);
 tick();restart.focus()
}
function preferencesAction(n){
 if(!n.closest('.preferences63'))return false;
 const page=n.closest('[data-pf-page]');
 if(page){previewTo(page.dataset.pfPage);return true}
 if(n.matches('.back')){backPreview();return true}
 if(n.matches('.pfFind')){prefSearchRequested=true;previewTo('route.Settings');return true}
 if(n.matches('.empty .btn')){previewTo('category.playback');return true}
 const row=n.closest('[data-pf]');if(!row)return false;
 const id=row.dataset.pf,v=prefDraft(),s=frame.preferenceState63(current.id,v),x=s.controls[id];
 if(row.dataset.pfLock){
  const dep=row.dataset.pfLock,found=iframeDoc.querySelector('[data-pf="'+dep+'"]');
  if(found)demoFocus(found);else previewTo(dep);
  return true
 }
 const set=(value,selector)=>{v[id]=value;paintPreferences(id,selector)};
 const origin=current.key;
 const accept=fn=>()=>{closeModal();if(present&&current.key===origin)fn()};
 switch(x.kind){
 case 'toggle':{
  const next=!s.read(id);
  if(current.profile.startsWith('ios')||current.profile==='ipad'){
   if(id==='setting.auto_pip'&&next)v['setting.system_pip']=true;
   if(id==='setting.system_pip'&&!next)v['setting.auto_pip']=false
  }
  set(next);break
 }
 case 'segments':{
  const i=n.dataset.pfOption;if(i!=null)set(x.options[+i],'[data-pf-option="'+i+'"]');break
 }
 case 'radio':
  for(const y of Object.values(s.controls))if(y.field===x.field)v[y.id]=id===y.id;
  paintPreferences(id);break;
 case 'order':
  if(n.dataset.pfStep){const i=+n.closest('[data-pf-item]').dataset.pfItem;movePref(s,id,i,i+Number(n.dataset.pfStep))}
  break;
 case 'choice':
  modal(frame.uiText63(x.title,id),
    ...(id==='setting.auto_exit_minutes'?[B(frame.uiText63('预览倒计时'),()=>previewExitRenewal63(s))]:[]),
    ...x.options.map(opt=>B(
    id==='setting.language'&&opt!=='跟随系统'?opt:frame.uiText63(opt),
    accept(()=>set(opt)),s.read(id)===opt?'solid':'')));break;
 case 'link':
  if(id.startsWith('search.'))lookupTarget={title:x.title,site:x.site,destination:x.to};
  previewTo(x.to);break;
 case 'confirm':
  modal(x.title,E('p','',x.help+'。预览操作只影响临时设置。'),B('取消',closeModal),B('确认',accept(()=>{
   for(const k of x.reset||[])delete v[k];
   paintPreferences(id);say(x.reset?'已恢复预览值':'已确认演示，未更改本地文件')
  }),'solid'));break;
 case 'action':{
  if(id==='setting.live_alert_tags'){
   previewAlertScope63(x,s.read(id),keys=>accept(()=>set(keys))());break
  }
  const more={'setting.audience_platforms':'ui.settings.audience-data','search.rec_directory':'route.RecordSettings','setting.room_switch_preferences':'ui.room.switch'};
  if(more[id])previewTo(more[id]);
  else modal(x.title,E('p','',x.help+'。这一步由客户端调用本机服务。'),B('返回',closeModal));break
 }
 case 'slider':if(!n.matches('input'))row.querySelector('input')?.focus();break
 }
 return true
}

// Keep the editor's real tag library untouched. The simulated alert scope
// belongs to this device draft and is committed only by Save.
function previewAlertScope63(spec,value,commit){
 const text=label=>frame.uiText63(label);
 const draft=new Set(Array.isArray(value)?value:[]);
 const before=frame.alertCoverage63(spec,value),choices=[];
 const tags=[...new Set(spec.sampleRooms.flatMap(row=>row.slice(1)))];
 const count=E('p');count.setAttribute('aria-live','polite');
 function refresh(){
  const covered=frame.alertCoverage63(spec,[...draft]);
  count.textContent=(draft.size?text('共 {count} 个房间').replace('{count}',covered.length):text('全部关注'))+
    ' · '+covered.join('、');
  for(const [key,item] of choices){
   item.setAttribute('aria-pressed',String(draft.has(key)));
   item.classList.toggle('solid',draft.has(key))
  }
 }
 function option(key,label){
  const item=B(label,()=>{
   if(draft.has(key))draft.delete(key);else draft.add(key);
   refresh()
  });
  item.type='button';choices.push([key,item]);return item
 }
 const items=[count,E('h4','',text('按标签选择')),
  ...tags.map(tag=>option('tag:'+tag,tag)),
  E('h4','',text('单独选择房间')),
  ...spec.sampleRooms.map(([name,...labels])=>option('room:'+name,name+' · '+labels.join(' / '))),
  B(text('清空'),()=>{draft.clear();refresh()}),B(text('取消'),closeModal),
  B(text('保存'),save,'solid')];
 function show(){modal(text('开播提醒'),...items);refresh();choices[0]?.[1].focus()}
 function save(){
  const keys=[...draft],after=frame.alertCoverage63(spec,keys);
  if(before.some(name=>!after.includes(name))||(!keys.length&&before.length!==after.length)){
   const message=text('当前 {before} 位，保存后 {after} 位。').replace('{before}',before.length).replace('{after}',after.length);
   const cancel=B(text('取消'),show);
   modal(text('开播提醒'),E('p','',message),cancel,B(text('保存选择'),()=>commit(keys),'solid'));
   cancel.focus()
  }else commit(keys)
 }
 show()
}
