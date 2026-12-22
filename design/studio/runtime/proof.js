// Source captures live next to the offline HTML, so the full-resolution PNGs
// are only decoded for the currently visible comparison.
const runtimeHosts=['android','windows','linux'];
function runtimePlatforms(item){
 return runtimeHosts.filter(host=>item?.[host]?.src);
}
function openFramePreview(requested,run=null){
 const frames=run?run.frames:lib.runtime.previews,keys=Object.keys(frames);
 let pos=keys.indexOf(requested);
 if(pos<0)return;
 const bar=E('div','proofControls'),info=E('p','proofMeta'),full=E('img','evidenceFull'),warn=E('p','proofMeta proofNotice');
 const prev=B('上一张',()=>move(-1)),next=B('下一张',()=>move(1));
 const locate=B('定位画布',()=>{closeModal();reviewRange='';reviewKey='';go(lookup(frames[keys[pos]].board||keys[pos]))},'solid');
 const panel=E('section','proofRoot'),viewport=E('div','frameViewport');
 const picker=run?E('select','proofIndex'):null;
 bar.append(prev,next);
 if(picker){
   picker.setAttribute('aria-label','播放场景');
   for(const key of keys)picker.add(new Option(frames[key].title,key));
   picker.onchange=()=>move(picker.selectedIndex-pos);
   bar.append(picker)
 }
 bar.append(locate,info);viewport.append(full);panel.append(bar,viewport,warn);
 full.tabIndex=0;full.setAttribute('role','button');full.setAttribute('aria-label','切换适应窗口与原始大小');
 function zoom(active){
  full.classList.toggle('actual',active);full.setAttribute('aria-pressed',String(active));
  viewport.scrollTop=0;viewport.scrollLeft=0
 }
 full.onclick=()=>zoom(!full.classList.contains('actual'));
 full.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();full.click()}};
 const note='桌面预览宿主按目标尺寸渲染，使用本地样例。未核对设计稿，不计入平台验收。点击图片切换原始大小。';
 full.onerror=()=>{warn.textContent='未找到运行图。请检查本地预览目录与页面的相对位置。'};
 function move(step){
  if(pos+step<0||pos+step>=keys.length)return;
  pos+=step;prev.disabled=pos===0;next.disabled=pos===keys.length-1;
  const key=keys[pos],rec=frames[key],host=run?.platform||{windows:'Windows',macos:'macOS',linux:'Linux'}[rec.os];
  info.textContent=(pos+1)+' / '+keys.length+'　·　'+(rec.title||key)+'　·　'+host+'　'+rec.w+' × '+rec.h;
  if(picker)picker.value=key;
  warn.textContent=run?((run.stale?'历史截图，组件已变化。':'')+rec.note+' '+run.scope):note;
  zoom(false);full.alt=rec.title||key;full.title='采集时 SHA-256 '+rec.sha;
  full.src=rec.src;
 }
 move(0);bigModal(run?run.title:'Flutter 渲染预览 · 待核对',panel)
}
function openRuntime(requested=current.key,backend=''){
 const state=lib.runtime;
 if(!runtimePlatforms(state?.items?.[requested]).length){
   if(state?.previews?.[requested])return openFramePreview(requested);
   const issue=reviewLib.catalog[requested]?.translation?'这是翻译设计稿，尚未关联 Flutter 运行截图。':lib.audit.sourceOnly?'请用 --evidence 加载本机图像库以查看运行截图。':state?.stale?'组件或预览应用已经变化，原截图待重取。':'这张画布还没有绑定 Flutter 实图。';
   bigModal('Flutter 实图',E('p','eNote',issue),B('查看逐图进度',()=>showOriginal('ledger')));
   return
 }
 const all=Object.keys(state.items).filter(k=>runtimePlatforms(state.items[k]).length).sort((a,b)=>state.items[a].no-state.items[b].no);
 const section=E('div','proofRoot'),controls=E('div','proofControls'),gallery=E('div','proofGallery');
 const status=E('p','proofMeta'),explain=E('p','proofMeta proofNotice');
 const prev=B('上一张',()=>move(-1)),next=B('下一张',()=>move(1)),index=E('select','proofIndex'),pick=E('select','proofHost');
 const kind=E('select','proofFilter');
 kind.setAttribute('aria-label','实图范围');pick.setAttribute('aria-label','运行环境');index.setAttribute('aria-label','实图编号');
 const platforms={android:'Android 模拟器',windows:'Windows 桌面',linux:'Linux 组件渲染'};
 const counts=runtimeHosts.map(id=>[id,all.filter(k=>state.items[k][id]?.src).length]).filter(([,count])=>count);
 const setOptions=(el,rows)=>el.replaceChildren(...rows.map(([id,text])=>{let opt=E('option','',text);opt.value=id;return opt}));
 setOptions(kind,[['all','全部 '+all.length],...counts.map(([id,count])=>[id,platforms[id]+' '+count]),['route','相同入口']]);
 let currentKey=requested,filtered=all,isolated=false;
 // Keep a bounded set of options. A full catalogue has thousands of rows.
 const windowSize=64;
 let start=-1;
 function showOptions(i){
   const offset=Math.floor(i/windowSize)*windowSize;
   if(offset===start)return;
   start=offset;
   const end=Math.min(filtered.length,start+windowSize);
   const rows=filtered.slice(start,end).map(k=>[k,'#'+state.items[k].no+' · '+k]);
   if(start)rows.unshift(['@previous','上一组']);
   if(end<filtered.length)rows.push(['@next','下一组']);
   setOptions(index,rows)
 }
 const open=B('定位画布',()=>{closeModal();reviewRange='';reviewKey='';go(lookup(currentKey))},'solid');
 const focus=B('隐藏原版',()=>{isolated=!isolated;gallery.classList.toggle('pairOnly',isolated);focus.textContent=isolated?'显示原版':'隐藏原版'});
 controls.append(prev,index,next,kind,pick,focus,open);
 const remote=B('遥控器实测',()=>{
  if(!state.tvRemote)return;
  const nav=E('div','proofControls'),full=E('img','evidenceFull'),info=E('p','proofMeta');const seq=state.tvRemote.steps;
  function step(i){
   const v=seq[i];full.src=v.src;full.alt=v.title;
   info.textContent=state.tvRemote.source+'　·　'+v.title+'　·　按键 '+v.code+'　·　SHA-256 '+v.sha.slice(0,16);
   Array.from(nav.children).forEach((n,j)=>n.classList.toggle('solid',j===i+1));
  }
  nav.append(B('返回对照',show),...seq.map((v,i)=>B((i+1)+' '+['右','右','确认','返回','返回'][i],()=>step(i))));
  step(0);full.onclick=()=>full.classList.toggle('actual');
  bigModal('电视遥控器 · 进入直播再返回',nav,info,full)
 });
 controls.append(remote);
 section.append(controls,gallery,status,explain);
 function move(step){
   const i=filtered.indexOf(currentKey)+step;
   if(i>=0&&i<filtered.length){currentKey=filtered[i];update()}
 }
 function inspect(label,sub,src,sha){
  const col=E('section','proofCol'),h=E('b','',label),frame=B('',()=>{},'proofPhoto'),img=E('img','');
  frame.setAttribute('aria-label','放大'+label);frame.title='查看原图';
  const caption=E('div','proofCaption',sub),sum=E('code','',sha?'SHA-256  '+sha.slice(0,14)+'…':'');
  sum.title=sha||'';img.alt=label+' · '+sub;
  img.onerror=()=>{frame.replaceChildren(E('span','proofError','缺少本地图像，请将 audit/runtime 文件夹和 Studio 放在同一目录。'));frame.disabled=true};
  img.onload=()=>{frame.dataset.size=img.naturalWidth+'×'+img.naturalHeight};
  img.src=src;frame.append(img);
  frame.onclick=()=>{
    const full=E('img','evidenceFull'),row=E('div','proofControls');
    full.src=src;full.alt=img.alt;full.onclick=()=>full.classList.toggle('actual');
    row.append(B('返回对照',()=>show()),E('span','proofMeta',sub+' · 点击图片切换原始大小'));
    bigModal(label,row,full);
  };
  col.append(h,caption,frame,sum);gallery.append(col);
 }
 function show(){bigModal('Neon · 设计稿 · Flutter 实图',section)}
 function update(){
   remote.hidden=!state.tvRemote||!['tv','tvwide','fire'].includes(currentKey.split('--')[1]);
   const rec=state.items[currentKey],n=verification.notes[currentKey],pic=reviewLib.pictures[n.reference],hosts=runtimePlatforms(rec);
   const target=state.evidence?.[currentKey];
   const active=hosts.includes(backend)?backend:hosts.includes(target)?target:hosts[0];
   const i=filtered.indexOf(currentKey);showOptions(i);index.value=currentKey;
   prev.disabled=i===0;next.disabled=i===filtered.length-1;
   setOptions(pick,hosts.map(id=>[id,platforms[id]]));pick.value=active;pick.disabled=hosts.length===1;
   gallery.replaceChildren();gallery.classList.toggle('wideProof',rec.w>rec.h);
   const profile=currentKey.split('--')[1],dims=rec.w+' × '+rec.h,ref=reviewLib.catalog[currentKey];
   inspect('Neon 6.0',ref.match+' · '+pic.from,pic.data,pic.sha256);
   inspect('Astra 6.3',profiles[profile].name+' · '+dims,rec.studio.src,rec.studio.sha);
   inspect(active==='android'?(rec.android.environment==='android-tv'?'Android TV 16 · 系统截图':'Android 16 · 系统截图'):active==='windows'?'Flutter · Windows 运行图':'Flutter · Linux 运行图',(active==='android'?'模拟器 · API 36':active==='windows'?(['windows','miniwin'].includes(profile)?'Windows 桌面组件':'Windows 模拟目标尺寸'):profile==='linux'?'Linux 桌面组件':'Linux 模拟目标尺寸')+' · '+dims,rec[active].src,rec[active].sha);
   status.textContent='第 '+(i+1)+' / '+filtered.length+' 张　·　'+n.client.map(([symbol])=>symbol).join('、')+'　·　Flutter '+state.sdk;
   explain.textContent='交付版设计和本地样例，未包含个人图层修改。'+(n.limit||'')+
     (active==='android'?'右图取自独立预览应用，非实体设备。':active==='windows'?'右图取自 Windows 预览应用的组件画面，不含系统窗口边框。':'右图取自 Linux 应用的组件画面，其他平台的原生外壳待验。');
 }
 function list(){
   filtered=all.filter(k=>kind.value==='all'||runtimeHosts.includes(kind.value)&&state.items[k][kind.value]?.src||kind.value==='route'&&k.split('--')[0]===requested.split('--')[0]);
   if(!filtered.length){kind.value='all';filtered=all}
   if(!filtered.includes(currentKey))currentKey=filtered[0];
   start=-1;
   update()
 }
 kind.onchange=()=>{backend=runtimeHosts.includes(kind.value)?kind.value:'';list()};
 index.onchange=()=>{
   const id=index.value;
   currentKey=id==='@previous'?filtered[start-1]:id==='@next'?filtered[start+windowSize]:id;
   update()
 };
 pick.onchange=()=>{
   backend=pick.value;
   if(runtimeHosts.includes(kind.value)){kind.value=backend;list()}else update()
 };
 list();show()
}
