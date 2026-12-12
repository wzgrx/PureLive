const importSessions=new Map();
function enterAccount(){
 if(!present||current.id!=='route.FollowBatch')return;
 const s=importSessions.get(current.key);
 if(s)paintBatch(s);
 else{const model=frame.batchFlow63();importSessions.set(current.key,model);attachBatch(model)}
}
function paintBatch(s,reset=false){
 const app=iframeDoc.querySelector('#app'),y=app.querySelector('.batchScroll')?.scrollTop||0;
 app.innerHTML=frame.batchSheet63(s);
 app.querySelector('.batchScroll').scrollTop=reset?0:y;attachBatch(s)
}
function attachBatch(s){
 const doc=iframeDoc,field=doc.querySelector('.batchFilter');
 const setup=()=>{
  for(const image of doc.querySelectorAll('.batchList img[data-media]'))image.src=images(image.dataset.media);
  for(const el of demoTargets()){
   const check=el.classList.contains('batchChoice')&&!el.querySelector('.fixSite');
   el.tabIndex=0;el.style.cursor='pointer';el.setAttribute('role',check?'checkbox':'button');
   if(check)el.setAttribute('aria-checked',el.classList.contains('chosen')?'true':'false')
  }
 };
 field.contentEditable='plaintext-only';field.setAttribute('role','searchbox');field.setAttribute('aria-label','筛选批量关注');field.classList.remove('muted');field.textContent=s.query;
 const apply=()=>{
  s.query=field.textContent.slice(0,128);if(s.query!==field.textContent)field.textContent=s.query;
  const rows=doc.querySelector('.batchScroll');rows.innerHTML=frame.batchRows63(s);rows.scrollTop=0;
  doc.querySelector('.batchTally').innerHTML=frame.batchTally63(s);
  doc.querySelector('.batchQuery .resetBatch').classList.toggle('disabled',!s.query);
  setup()
 };
 field.oninput=e=>{if(!e.isComposing)apply()};field.oncompositionend=apply;
 field.onkeydown=e=>{
  if(e.isComposing)return;
  if(e.key==='Escape'&&s.query){e.preventDefault();e.stopPropagation();field.textContent='';apply()}
  if(e.key==='Enter'){e.preventDefault();e.stopPropagation();doc.querySelector('.batchChoice:not(.disabled)')?.focus()}
 };
 setup()
}
function accountAction(n){
 if(n.matches('.hubAction')){
  const target=n.matches('.hubBackup')?'route.Backup':n.matches('.hubPlatform')?'route.SettingsAccount':n.matches('.hubSync')?'route.RemoteSync':'route.WebDavPage';
  previewTo(target);return true
 }
 const s=importSessions.get(current.key);
 if(!s||!n.closest('.bulk63'))return false;
 const flip=i=>{if(!s.selected.delete(i))s.selected.add(i)};
 const visible=frame.batchVisible63(s).filter(r=>r.state==='可关注');
 const action=(label,callback)=>B(label,()=>{closeModal();callback()},'wide');
 const choices=['哔哩哔哩','斗鱼','虎牙','抖音'];
 const redraw=(focus='')=>{
  paintBatch(s);
  if(focus)iframeDoc.querySelector(focus)?.focus({preventScroll:true})
 };
 if(n.matches('.batchChoice')){
  const i=Number(n.dataset.batchId),r=s.rows.find(e=>e.i===i);
  if(r.state==='待选平台'){
   modal('选择直播平台',E('p','',r.name+' · '+r.code),...choices.map(site=>action(site,()=>{
    const used=s.rows.some(x=>x!==r&&x.site===site&&String(x.code)===String(r.code)&&['已关注','可关注'].includes(x.state));
    r.site=site;r.state=used?'重复':'可关注';if(!used)s.selected.add(i);redraw()
   })));return true
  }
  if(r.state==='可关注')flip(i);
  redraw('[data-batch-id="'+i+'"]');return true
 }
 if(n.matches('.batchSource')){
  const input=E('textarea','wide');input.rows=4;input.value=s.text;input.placeholder='每行填写一个示例房间号';input.setAttribute('aria-label','示例房间号');
  const site=E('select','wide');opts(site,['自动识别',...choices].map(v=>[v,v]),s.platform);
  site.setAttribute('aria-label','批量指定平台');
  const hint=E('p','','离线预览仅使用示例数字。实际文件与链接识别由客户端处理。');
  modal('修改来源',input,site,hint,action('恢复示例文件',()=>{const original=frame.batchFlow63();importSessions.set(current.key,original);paintBatch(original,true)}),
   B('预览房间',()=>{
    const values=input.value.split(/\r?\n/).map(v=>v.trim()).filter(Boolean);
    if(!values.length||values.length>100||values.some(v=>!/^\d{1,12}$/.test(v))){hint.textContent='请输入 1 到 100 行房间号，每行最多 12 位数字。';return}
    const memo=new Set();s.query='';s.selected.clear();s.text=input.value;s.platform=site.value;s.file='手动输入';
    s.rows=values.map((code,i)=>{
     const needs=site.value==='自动识别',state=needs?'待选平台':memo.has(code)?'重复':'可关注';
     memo.add(code);if(state==='可关注')s.selected.add(i);
     return {i,code,name:'房间',state,site:needs?'':site.value}
    });
    closeModal();paintBatch(s,true)
   }));return true
 }
 if(n.matches('.batchAll,.batchFlip')){
  for(const r of visible)if(n.matches('.batchAll'))s.selected.add(r.i);else flip(r.i);
  redraw(n.matches('.batchAll')?'.batchAll':'.batchFlip');return true
 }
 if(n.matches('.resetBatch')){s.query='';paintBatch(s,true);iframeDoc.querySelector('.batchFilter').focus();return true}
 if(n.matches('.batchSave')){
  const count=s.selected.size,hidden=count-visible.filter(e=>s.selected.has(e.i)).length;
  modal('合并关注',E('p','','已选 '+count+' 项'+(hidden?'，含未显示的 '+hidden+' 项':'')+'。仅在本地预览中生效。'),B('取消',closeModal),
   action('确认合并',()=>{for(const r of s.rows)if(s.selected.has(r.i))r.state='已关注';s.selected.clear();redraw();say('已模拟合并 '+count+' 项。')}));
  return true
 }
 return false
}
