const importSessions=new Map();
function enterAccount(){
 if(!present||!['route.FollowBatch','detail.batchFile','detail.batchSkip'].includes(current.id))return;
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
// Local migration examples share the desktop, mobile and TV entry.
// The examples have no native file picker and never read visitor files.
function directoryImport63(){
 const profile=current.key.split('--')[1];
 const support=profile==='mac'?'Library/Application Support/com.mystyle.pureLive/':
   profile==='linux'?'.local/share/com.mystyle.purelive/':'AppData/Roaming/com.mystyle/纯粹直播 Pure Live/';
 const samples=[['UserData/pure_live.db',0],[support+'pure_live.db',0],['AppData/HIVE_DB/app_settings.hive',1],
   ['AppData/IPTV_CACHE/pure_live_tv/pure_live_tv.db',3]];
 const picks=samples.map(([path,index])=>{
  const button=B(path,()=>{closeModal();classicImport63(index)},'wide');
  button.style.overflowWrap='anywhere';
  return button
 });
 modal('选择旧版资料目录',E('p','','Studio 目录示例 · 请先关闭旧客户端。一次只预览一份文件，确认后才导入。'),
  ...picks,B('示例 · 旧版仍在使用',()=>{closeModal();say('旧版资料仍在使用或已变化。请关闭旧客户端后重新选择。')}),
  B('取消',closeModal))
}
// In-place Android and Apple upgrades can find an existing database.
function installedImport63(){
 modal('旧版数据迁移',E('p','','导入时先查看预览，再选择合并范围。'),
  B('预览本机旧版资料',()=>{closeModal();studioLegacySongs63()},'wide'),
  B('选择其他文件',()=>{closeModal();classicImport63()},'wide'),
  B('取消',closeModal,'wide'))
}
function classicImport63(initial){
 const names=['SQLite · 旧版主库','app_settings.hive · 完整','app_settings.hive · 尾部不完整','pure_live_tv.db · 网络电视','v4 · 完整备份'];
 function review(index){
  if(index===0){studioLegacySongs63();return}
  if(index<1)return;
  const tv=index===3,partial=index===2;
  const text=E('p','',tv?'2 个列表 · 38 个频道 · 1 个节目源':
    '关注 12 间 · 观看历史 8 间 · 3 个标签');
  const note=E('p','',tv?'已有频道优先保留。合并时，1 个同名列表或节目源会加上序号。订阅同步默认暂停。':
    partial?'部分旧记录损坏或不兼容，仅合并可读取的内容。':'旧版普通数据可合并，登录资料留在原设备。');
  const status=E('p','');status.setAttribute('aria-live','polite');
  const select=E('div','wide');select.style.maxHeight='39vh';select.style.overflowY='auto';
  const options=tv?[]:['关注与分区','观看历史','标签及房间关联','关键词与用户屏蔽','可迁移设置'];
  const chosen=new Set(options);
  const optional=tv?[]:index===4?['恢复 3 条搜索记录','导入 2 个 WebDAV 服务器地址']:
    ['导入 2 项录制任务，合并后暂停'];
  const extra=E('p','wide',index===4?'WebDAV 只导入地址和名称，稍后手动填写登录信息。保留本机当前服务器和自动备份安排。':
     '可选资料默认不导入。较新的观看记录同时更新节目和观看时间。');
  if(tv)select.append(E('p','','有 2 条网络电视记录缺失、重复或无效，只能合并。'));
  const apply=B('预览合并',()=>{
   if(!tv&&!chosen.size)return;
   closeModal();say((tv?'已预览网络电视合并':'已预览 '+chosen.size+' 个分组的合并')+'，未访问实际文件。')
  },'solid');
  const update=()=>{
   apply.disabled=!tv&&!chosen.size;
   status.textContent=tv?'Studio 示例 · 不会写入本机':chosen.size?'已选择 '+chosen.size+' 项 · 本机已有内容优先':'请选择要恢复的分组';
   if(chosen.has('可迁移设置'))status.textContent+='。合并设置时保留本机开播提醒开关和范围。'
  };
  for(const name of [...options,...optional]){
   const line=E('label','wide'),input=E('input','');input.type='checkbox';input.checked=chosen.has(name);
   line.style.display='block';line.style.padding='8px 0';
   input.onchange=()=>{if(input.checked)chosen.add(name);else chosen.delete(name);update()};
   line.append(input,E('span','',' '+name));select.append(line)
  }
  if(optional.length)select.append(extra);
  update();
  modal(tv?'3.x 网络电视导入预览':'导入预览 · '+names[index],text,note,select,status,B('取消',closeModal),apply)
 }
 if(Number.isInteger(initial))review(initial);
 else modal('选择示例副本',
  ...names.map((name,index)=>B(name,()=>{closeModal();review(index)},'wide')),
  B('取消',closeModal,'wide'))
}

function studioLegacySongs63(){
 const title=E('p','','旧版数据库副本 · 仅预览示例资料');
 const choices=[
  ['导入 2 个 WebDAV 服务器地址','只导入地址和名称，稍后手动填写登录信息。当前服务器不变。'],
  ['恢复 3 条搜索记录','仅在没有本机记录或清空选择时可选，排除链接。'],
  ['导入 2 项录制任务','合并后暂停，保留本机已有任务。'],
  ['导入 8 条本地观看事件','仅保留最近 10,000 条，将移除本机最早的 2 条事件。'],
  ['本地互动记录 · +16','将移除本机最早的 3 条互动记录。只合并记录，保留最近 2000 条，不重放、不重复结算。'],
  ['合并视频观看进度 · 8 条','保留本机进度，续播时核对分集和时间。'],
  ['补充视频搜索记录 · 3 条','已有关键词优先，最多保留 20 条。'],
  ['恢复视频播放器偏好 · 4 项','只填补未设置的画质、字幕、视频弹幕和自动连播选项。'],
  ['合并直播回放进度 · 12 条','仅补充缺失的回放编号和进度，保留本机记录。'],
  ['合并音乐资料 · 新增 32 首','3 个歌单、2 位歌手、6 首喜欢、4 条最近播放。同名歌单保留本机顺序，旧队列另存为歌单。']
 ];
 const status=E('p','','尚未选择要导入的资料');
 status.setAttribute('aria-live','polite');
 const selected=new Set();
 const submit=B('预览合并',()=>{
  if(!selected.size)return;
  closeModal();say('示例已合并 '+selected.size+' 类资料，本机数据保持原样。')
 },'solid');
 submit.disabled=true;
 const entries=choices.map(([name,note],i)=>{
  const row=E('label','wide'),box=E('input',''),caption=E('strong','',' '+name);
  box.type='checkbox';box.checked=false;
  row.style.display='block';row.style.cursor='pointer';row.style.padding='6px 0';
  row.append(box,caption,E('p','',note));
  box.onchange=()=>{
   if(box.checked)selected.add(i);else selected.delete(i);
   submit.disabled=!selected.size;
   status.textContent=selected.size?'已选择 '+selected.size+' 类资料':'尚未选择要导入的资料'
  };
  return row
 });
 const group=E('div','wide');group.style.maxHeight='46vh';group.style.overflowY='auto';group.append(...entries);
 const warning=E('p','','观看历史 · 场次返回的主播资料有冲突 · 已跳过 1');
 warning.title='同一个房号对应两位主播，保留本机观看时间与次数。';
 modal('导入预览',title,warning,group,status,B('取消',closeModal),submit)
}
function accountAction(n){
 if(n.matches('.hubLegacyDirectory')){directoryImport63();return true}
 if(n.matches('.hubLegacy')){if(n.matches('.hubInstalled'))installedImport63();else classicImport63();return true}
 if(n.matches('.hubAction')){
  const target=n.matches('.hubMigration')?'route.UserManage':n.matches('.hubBackup')?'route.Backup':n.matches('.hubPlatform')?'route.SettingsAccount':n.matches('.hubSync')?'route.RemoteSync':'route.WebDavPage';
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
   modal(frame.uiText63('为此房号选择平台'),E('p','',r.name+' · '+r.code),...choices.map(site=>action(site,()=>{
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
  const prefix=E('input','wide');prefix.type='url';prefix.value=s.prefix;
  prefix.placeholder=frame.uiText63('直播间链接前缀（可选）');prefix.setAttribute('aria-label',prefix.placeholder);
  const hint=E('p','','此处只演示房号和平台选择。示例文件不读取本机内容。');
  hint.setAttribute('role','status');
  const sample=(label,gzip)=>action(label,()=>{
   const original=frame.batchFlow63();original.file=gzip?'我的关注.json.gz':'我的关注.json';
   original.text=input.value;original.prefix=prefix.value;original.platform=site.value;
   importSessions.set(current.key,original);paintBatch(original,true)
  });
  modal('修改来源',input,site,prefix,E('p','',frame.uiText63('只用于没有平台的房号，例如 https://www.huya.com/')),
   hint,E('p','',frame.uiText63('TXT、JSON 或 gzip，解压前后均不超过 4 MiB。')),
   sample('选择 JSON 示例文件',false),sample('选择 gzip 示例文件',true),
   B('预览房间',()=>{
    const values=input.value.split(/\r?\n/).map(v=>v.trim()).filter(Boolean);
    if(!values.length||values.length>100||values.some(v=>!/^\d{1,12}$/.test(v))){hint.textContent='请输入 1 到 100 行房间号，每行最多 12 位数字。';return}
    const base=prefix.value.trim();
    const hosts={'live.bilibili.com':'哔哩哔哩','douyu.com':'斗鱼','www.douyu.com':'斗鱼',
      'huya.com':'虎牙','www.huya.com':'虎牙','live.douyin.com':'抖音'};
    let resolved=site.value;
    if(base){
     let u;try{u=new URL(base)}catch{}
     const provider=u&&hosts[u.hostname];
     if(!provider||!['http:','https:'].includes(u.protocol)||u.port||u.username||u.password||
         u.pathname!=='/'||u.search||u.hash||resolved!=='自动识别'&&resolved!==provider){
      hint.textContent=frame.uiText63('请检查直播间链接前缀');return
     }
     resolved=provider
    }
    const memo=new Set();s.query='';s.selected.clear();s.text=input.value;s.platform=site.value;s.prefix=base;s.file='手动输入';
    s.rows=values.map((code,i)=>{
     const needs=resolved==='自动识别',state=needs?'待选平台':memo.has(code)?'重复':'可关注';
     memo.add(code);if(state==='可关注')s.selected.add(i);
     return {i,code,name:'房间',state,site:needs?'':resolved}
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
