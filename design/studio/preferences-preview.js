// One draft per device profile, shared between its category and search links.
const prefSessions=new Map();
let prefSearchRequested=false;
function prefDraft(){
 const pr=current.profile;
 if(!prefSessions.has(pr))prefSessions.set(pr,{});
 return prefSessions.get(pr)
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
 prefScheme(v);app.innerHTML=frame.preferences63(v);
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
 case 'toggle':set(!s.read(id));break;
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
  modal(x.title,...x.options.map(opt=>B(opt,accept(()=>set(opt)),s.read(id)===opt?'solid':'')));break;
 case 'link':
  if(id.startsWith('search.'))lookupTarget={title:x.title,site:x.site,destination:x.to};
  previewTo(x.to);break;
 case 'confirm':
  modal(x.title,E('p','',x.help+'。预览操作只影响临时设置。'),B('取消',closeModal),B('确认',accept(()=>{
   for(const k of x.reset||[])delete v[k];
   paintPreferences(id);say(x.reset?'已恢复预览值':'已确认演示，未更改本地文件')
  }),'solid'));break;
 case 'action':{
  const more={'setting.live_alert_tags':'route.SettingsTags','setting.audience_platforms':'ui.settings.audience-data','search.rec_directory':'route.RecordSettings','setting.room_switch_preferences':'ui.room.switch'};
  if(more[id])previewTo(more[id]);
  else modal(x.title,E('p','',x.help+'。这一步由客户端调用本机服务。'),B('返回',closeModal));break
 }
 case 'slider':if(!n.matches('input'))row.querySelector('input')?.focus();break
 }
 return true
}
