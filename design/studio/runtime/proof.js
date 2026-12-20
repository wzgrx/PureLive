// Source captures live next to the offline HTML, so the full-resolution PNGs
// are only decoded for the currently visible comparison.
function openRuntime(requested=current.key,backend='android'){
 const state=lib.runtime;
 if(!state?.items?.[requested]){
   const issue=reviewLib.catalog[requested]?.translation?'这是翻译设计稿，尚未关联 Flutter 运行截图。':lib.audit.sourceOnly?'请用 --evidence 加载本机图像库以查看运行截图。':state?.stale?'组件或预览应用已经变化，原截图待重取。':'这张画布还没有绑定 Flutter 实图。';
   bigModal('Flutter 实图',E('p','eNote',issue),B('查看逐图进度',()=>showOriginal('ledger')));
   return
 }
 const all=Object.keys(state.items).sort((a,b)=>state.items[a].no-state.items[b].no);
 const section=E('div','proofRoot'),controls=E('div','proofControls'),gallery=E('div','proofGallery');
 const status=E('p','proofMeta'),explain=E('p','proofMeta proofNotice');
 const prev=B('上一张',()=>move(-1)),next=B('下一张',()=>move(1)),index=E('select','proofIndex'),pick=E('select','proofHost');
 const kind=E('select','proofFilter');
 kind.setAttribute('aria-label','实图范围');pick.setAttribute('aria-label','运行环境');index.setAttribute('aria-label','实图编号');
 const a=state.counts;
 const setOptions=(el,rows)=>el.replaceChildren(...rows.map(([id,text])=>{let opt=E('option','',text);opt.value=id;return opt}));
 setOptions(kind,[['all','全部 '+a.all],['android','Android 模拟器 '+a.android],['windows','Windows '+a.windows],['linux','Linux 桌面 '+a.linuxTarget],['route','相同入口']]);
 let currentKey=requested,filtered=all,isolated=false;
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
   const rec=state.items[currentKey],n=verification.notes[currentKey],pic=reviewLib.pictures[n.reference],active=backend!=='linux'&&rec.windows?'windows':backend!=='linux'&&rec.android?'android':'linux';
   index.value=currentKey;const i=filtered.indexOf(currentKey);
   prev.disabled=i===0;next.disabled=i===filtered.length-1;
   setOptions(pick,[(rec.android?['android','Android 模拟器']:null),(rec.windows?['windows','Windows 桌面']:null),['linux','Linux 组件渲染']].filter(Boolean));pick.value=active;
   gallery.replaceChildren();gallery.classList.toggle('wideProof',rec.w>rec.h);
   const profile=currentKey.split('--')[1],dims=rec.w+' × '+rec.h,ref=reviewLib.catalog[currentKey];
   inspect('Neon 6.0',ref.match+' · '+pic.from,pic.data,pic.sha256);
   inspect('Astra 6.3',profiles[profile].name+' · '+dims,rec.studio.src,rec.studio.sha);
   inspect(active==='android'?(rec.android.environment==='android-tv'?'Android TV 16 · 系统截图':'Android 16 · 系统截图'):active==='windows'?'Flutter · Windows 运行图':'Flutter · Linux 运行图',(active==='android'?'模拟器 · API 36':active==='windows'?'Windows 桌面组件':profile==='linux'?'Linux 桌面组件':'Linux 模拟目标尺寸')+' · '+dims,rec[active].src,rec[active].sha);
   status.textContent='第 '+(i+1)+' / '+filtered.length+' 张　·　'+n.client.map(([symbol])=>symbol).join('、')+'　·　Flutter '+state.sdk;
   explain.textContent='交付版设计和本地样例，未包含个人图层修改。'+(n.limit||'')+
     (active==='android'?'右图取自独立预览应用，非实体设备。':active==='windows'?'右图取自 Windows 预览应用的组件画面，不含系统窗口边框。':'右图取自 Linux 应用的组件画面，其他平台的原生外壳待验。');
 }
 function list(){
   filtered=all.filter(k=>kind.value==='all'||kind.value==='windows'&&state.items[k].windows||kind.value==='android'&&state.items[k].android||kind.value==='linux'&&k.split('--')[1]==='linux'||kind.value==='route'&&k.split('--')[0]===requested.split('--')[0]);
   if(!filtered.length){kind.value='all';filtered=all}
   if(!filtered.includes(currentKey))currentKey=filtered[0];
   setOptions(index,filtered.map(k=>[k,'#'+state.items[k].no+' · '+k]));
   update()
 }
 kind.onchange=()=>{if(kind.value==='android'||kind.value==='windows')backend=kind.value;list()};
 index.onchange=()=>{currentKey=index.value;update()};
 pick.onchange=()=>{backend=pick.value;update()};
 list();show()
}
