'use strict';
// Source and inspection stay in the same project. All repository text is treated as plain data.
const atlas=lib.trace, fileMeta=atlas.files, recentCode=new Map();
const sourceCategories={astra:'Astra 应用源码',studio:'Studio 实现',view:'应用与视图',design:'共享视觉组件',logic:'应用逻辑与库',system:'原生宿主',strings:'界面文案',vendor:'第三方适配',tools:'开发工具',art:'图形资源',assets:'其他资源',spec:'设计文档',docs:'项目文档',test:'测试和样例',other:'工程与配置'};
const escapePath=p=>p.split('/').map(encodeURIComponent).join('/');
function sourceLink(label,p,line=0){
 const a=E('a','sourceLink',label+' ↗');a.target='_blank';a.rel='noopener noreferrer';
 a.href='https://github.com/wzgrx/PureLive/blob/'+atlas.summary.rev+'/'+escapePath(p)+(line?'#L'+line:'');return a
}
// Keep the source viewer bounded, including plain Astra and Studio files.
// Concurrent requests for the same Neon or Astra file share one decode.
const openingCode=new Map();
let cachedChars=0,studioFiles;
async function openText(path){
 const cached=recentCode.get(path);
 if(cached){
   recentCode.delete(path);recentCode.set(path,cached);
   return cached.lines;
 }
 if(openingCode.has(path))return openingCode.get(path);
 const read=(async()=>{
   const source=lib.translation.sources[path]??atlas.renderer[path]??fileMeta[path];
   let text=source;
   if(typeof text!=='string'){
     const compressed=source?.z;if(!compressed)return [];
     const raw=fromData('data:application/octet-stream;base64,'+compressed);
     text=await new Response(raw.stream().pipeThrough(new DecompressionStream('gzip'))).text();
   }
   const lines=text.split('\n'),cost=text.length+lines.length*16;
   if(cost<=2000000){
     while(recentCode.size>=20||cachedChars+cost>2000000){
       const first=recentCode.keys().next().value;
       cachedChars-=recentCode.get(first).cost;recentCode.delete(first);
     }
     recentCode.set(path,{lines,cost});cachedChars+=cost;
   }
   return lines;
 })();
 openingCode.set(path,read);
 try{return await read}finally{openingCode.delete(path)}
}
function clientLocations(b){
 const id=getRecord(b.id)?.base||b.id;
 return atlas.clientScreens?.[id]?.map(i=>atlas.clientLinkGroups[i])||atlas.clientSources?.[b.key]||[]
}
// Built-in profiles and source links are frozen with the offline catalogue.
// Do not include mutable project copies or review status in these indexes.
let coverageIndex, mappedBoardCount;
function coverageGroups(){
 if(coverageIndex)return coverageIndex;
 const devices=new Map(),ranges=new Map(
   ['translation','allNew','supplement','shared','os'].map(k=>[k,{first:null,count:0}]));
 for(const b of boards){
   if(!devices.has(b.profile))devices.set(b.profile,[]);
   devices.get(b.profile).push(b);
   for(const [kind,group] of ranges)if(inRange(b,kind)){
     group.first??=b;group.count++;
   }
 }
 return coverageIndex={devices,ranges}
}
function mappedBoards(){
 if(mappedBoardCount!==undefined)return mappedBoardCount;
 let count=0;
 for(const b of boards){
   const mapped=reviewLib.catalog[b.key]?.translation?translationBoards.refs(b).length:
     atlas.clientScreens?.[getRecord(b.id)?.base||b.id]?.length??atlas.clientSources?.[b.key]?.length;
   if(mapped)count++;
 }
 return mappedBoardCount=count
}
function showOriginal(initial){
 const key=entry.base||entry.id;const tr=translationBoards.info(current),refs=tr?translationBoards.refs(current):atlas.refs[key]||[],snap=current.key;
 const wrap=E('div','codeStation'),nav=E('div','codeTabs'),main=E('div','codeBody'),info=E('div','codeContext');
 const kinds=[['current',tr?'本图源码':'Neon 源码'],['binding','画布与代码'],['ledger','逐图进度'],['roadmap','接入方案'],['layout','Studio 实现'],['tree','项目索引'],['calls','提示与弹层'],['design','设计规范'],['art','视觉资源'],['map','覆盖情况']];
 if(!tr&&clientLocations(current).length)kinds.unshift(['client','应用源码']);
 const stats=atlas.summary,specs=Object.entries(atlas.specs).sort(([a],[b])=>a.localeCompare(b,'en',{numeric:true})),hit=(a,s)=>String(a).toLowerCase().includes(s.trim().toLowerCase());
 const traceDialog=$('modal');
 const sectionPicker=opts(E('select','codeSection'),kinds);
 sectionPicker.setAttribute('aria-label','选择代码与覆盖栏目');
 sectionPicker.onchange=()=>switchView(sectionPicker.value);
 nav.append(sectionPicker);
 let token=0;
 const listItem=(title,description,fn)=>{
  const n=B('',fn,'fileItem');n.append(E('b','',title),E('small','',description));n.title=description;return n
 };
 function jump(id,profile=current.profile,stage='main'){
  const item=getRecord(id);if(!item)return;
  const b=selectSpec(item,profile,stage);if(!b)return;
  closeModal();setReviewRange('');go(b)
 }
 const base=path=>path.split('/').pop(),stack=(...els)=>{const n=E('div','codeStack');n.append(...els);return n};
 const note=t=>E('div','codeNote',t);
 function split(){
  const side=E('div','traceLeft'),panel=E('div','traceRight');
  main.replaceChildren(side,panel);main.className='codeBody';return [side,panel]
 }
 function quickjump(host,ids,label='相关画布'){
  const ids2=[...new Set(ids.filter(id=>known.has(id)))];if(!ids2.length)return;
  const select=E('select','sourceJump');select.setAttribute('aria-label',label);
  opts(select,[['',label+' · '+ids2.length],...ids2.map(id=>[id,getRecord(id).title+' · '+id])],'');select.onchange=()=>{if(select.value)jump(select.value)};host.append(select)
 }
 async function inspect(panel,p,num=1,desc='',related=[]){
  const request=++token,meta=atlas.renderer[p]||Object.hasOwn(lib.translation.sources,p)?null:fileMeta[p];
  const header=E('div','fileDetail'),top=E('div','codeActions'),controls=E('div','codeControls'),slot=E('pre','sourceText');slot.tabIndex=0;
  if(panel.parentElement!==main) return;
  panel.replaceChildren(header,controls,slot);
  header.append(E('div','filePath',p),top);
  if(desc)top.append(E('span','codeTag',desc));
  if(Object.hasOwn(lib.translation.sources,p)||atlas.renderer[p]&&!p.startsWith('studio/'))top.append(E('span','codeTag','Astra 分支 · 离线源码'));
  else if(!atlas.renderer[p])top.append(sourceLink('原文件',p,num));
  if(!meta&&!atlas.renderer[p]&&!Object.hasOwn(lib.translation.sources,p)){controls.append(note('项目中有该路径。非运行时代码仅索引文件名，可查看固定版本原文件。'));slot.remove();return}
  let lines;
  try{lines=await openText(p)}catch{slot.textContent='浏览器无法解压此文件，请使用新版 Edge 或 Chrome。';return}
  if(request!==token||snap!==current.key||!panel.isConnected)return;
  if(meta?.why)header.append(note(meta.why));
  const jumpLine=E('input','lineBox');jumpLine.type='number';jumpLine.min=1;jumpLine.max=lines.length;jumpLine.setAttribute('aria-label','跳转到行');
  const find=E('input','codeFind');find.type='search';find.placeholder='在文件中查找';find.setAttribute('aria-label','在文件中查找');
  const sym=E('select','sourceJump');sym.setAttribute('aria-label','定位定义和条件');
  const where=[...(meta?.s||[]).map(v=>[v[1],v[0]]),...(meta?.c||[]).map(v=>[v[0],'分支 · '+v[1]]),...(meta?.a||[]).map(v=>[v[0],v[1]+' '+v[2]])].sort((a,b)=>a[0]-b[0]);
  if(!meta)lines.forEach((v,i)=>{let s=v.match(/^(?:function |const |async function |class |enum |abstract class |\s*(?:async )?def )(\w+)/);if(s)where.push([i+1,s[1]])});
  opts(sym,[['','定义、分支与调用 · '+where.length],...where.map(([n,t])=>[n,n+'  '+t.slice(0,84)])],'');
  if(where.length)controls.append(sym);controls.append(find,jumpLine);
  const count=E('span','codeCount','／'+lines.length);controls.append(count);quickjump(top,related.concat(meta?.ids||[]));
  let first=0,last=0,selected=1,activeLine;
  function reveal(line){
   slot.scrollTop=Math.max(0,line.getBoundingClientRect().top-slot.getBoundingClientRect().top-66);
  }
  function position(n){
   selected=Math.max(1,Math.min(lines.length,Math.round(Number(n)||1)));jumpLine.value=selected;
   count.textContent='／'+lines.length;
   if(activeLine&&selected>=first&&selected<=last){
     activeLine.removeAttribute('aria-current');
     activeLine=slot.children[selected-first+(first>1?1:0)];
     activeLine.setAttribute('aria-current','true');
     reveal(activeLine);return;
   }
   first=lines.length>500?Math.max(1,selected-130):1;
   last=lines.length>500?Math.min(lines.length,selected+240):lines.length;
   const content=document.createDocumentFragment();
   if(first>1)content.append(B('前一段',()=>position(first-1)));
   let el;
   for(let i=first;i<=last;i++){
    const n=E('span','codeLine');n.append(E('small','',String(i)),document.createTextNode(lines[i-1]||' '));
    content.append(n);if(i===selected)el=n
   }
   if(last<lines.length)content.append(B('后一段',()=>position(last+1)));
   slot.replaceChildren(content);
   activeLine=el;
   if(el){el.setAttribute('aria-current','true');reveal(el)}
  }
  function findNext(){
   const val=find.value.trim();if(!val)return;
   for(let j=0;j<lines.length;j++){const k=(selected+j)%lines.length;if(hit(lines[k],val)){position(k+1);return}}
   count.textContent='无匹配'
  }
  sym.onchange=()=>{if(sym.value)position(+sym.value)};jumpLine.onchange=()=>position(jumpLine.value);
  find.oninput=()=>{count.textContent='／'+lines.length};find.onkeydown=e=>{if(e.key==='Enter')findNext()};
  jumpLine.onkeydown=e=>{if(e.key==='Enter')position(jumpLine.value)};
  controls.append(B('查找',findNext));position(num)
 }
 function applicationCode(){
  const [side,panel]=split(),list=E('div','traceList'),q=E('input');
  q.type='search';q.placeholder='按功能或文件名筛选';q.setAttribute('aria-label',q.placeholder);
  side.append(E('b','traceTitle',entry.title),note('Astra · 功能相关源码，按入口共享，设备状态需另验。'),q,list);
  function fill(){
   const rows=document.createDocumentFragment();
   let first,shown=0;
   for(const group of clientLocations(current)){
     const found=group.locations.filter(([label,path])=>hit(label+' '+path+' '+group.note,q.value));
     if(!found.length)continue;
     rows.append(note(group.note));
     for(const [label,path,line] of found){
       const bt=listItem(label,base(path)+' · L'+line,()=>{
         list.querySelector('.on')?.classList.remove('on');bt.classList.add('on');inspect(panel,path,line,label)
       });
       rows.append(bt);first??=bt;shown++
     }
   }
   list.replaceChildren(rows);
   if(shown)first.click();else{++token;panel.replaceChildren(note('没有匹配的应用源码。'))}
  }
  q.oninput=fill;fill()
 }
 function localCode(start){
  const [side,panel]=split(),block=E('div','traceList'),r=lib.inventory.surfaces.concat(lib.inventory.searchOnly).find(u=>u.id===key);
  side.append(E('b','traceTitle',getRecord(key)?.title||'自建画布'),note([key,r?.route,r?.availability,r?.condition].filter(Boolean).join('  ·  ')),block);
  let first=null;
  for(const [p,n,t] of refs){
   const sym=fileMeta[p]?.s?.filter(s=>s[1]<=n&&s[2]>=n).sort((a,b)=>a[2]-a[1]-b[2]+b[1])[0];
   const bt=listItem(t+' · L'+n,base(p)+(sym?'  /  '+sym[0]:''),()=>{qa('button',block).forEach(t=>t.classList.remove('on'));bt.classList.add('on');inspect(panel,p,n,t)});block.append(bt);
   if(!first||start===p)first=bt
  }
  if(!first){panel.append(note('自建空白画布没有 Neon 来源。可切换到 Studio 实现或项目索引。'));return}
  const topics=specs.filter(([id,v])=>v[3].includes(key));if(topics.length){
   block.append(E('b','traceTitle','设计依据'));
   for(const [id,v] of topics)block.append(listItem(id+'  '+v[0],'查看设计目标和关联界面',()=>{switchView('design');const q=main.querySelector('.repoFilter');q.value=id+' '+v[0];q.oninput()}))
  }
  first.click();
  const other=atlas.flows[key]||[];quickjump(side,other,'补充状态');
  const more=atlas.scenes[key];if(more)side.append(B('查看宿主画布',()=>jump(more.parent)));
 }
 function renderer(){
  const [side,panel]=split(),items=E('div','traceList');
  const used=[...(frame.drawnBy||[])].filter(n=>atlas.functions[n]&&n!=='continuation').reverse();
  side.append(E('b','traceTitle','本次绘制调用'),note('按本图实际返回了界面的函数列出。图层样式可在右侧浏览，个人修改仍由项目保存。'),items);
  let first;
  function add(title,p,line,reason){
   const el=listItem(title,base(p)+' · L'+line,()=>{qa('button',items).forEach(n=>n.classList.remove('on'));el.classList.add('on');inspect(panel,p,line,reason)});items.append(el);first??=el
  }
  if(tr){
   add('原稿 HTML · 0'+(tr.ref+1),'studio/translation/originals/sheet_0'+(tr.ref+1)+'.html',1,tr.label);
   for(const [file,marker,label] of [['artboards.js','function translationArtwork','原稿与设备适配'],['clients.js','const groups=','翻译状态'],['boards.js','function paintTranslation(','画布与交互'],['artboards.css','html,body','翻译样式']]){
    const path='studio/translation/'+file;
    add(label,path,atlas.renderer[path].split('\n').findIndex(line=>line.startsWith(marker))+1,tr.label);
   }
  }
  const renderPath='studio/renderer/scenes.js',scene=atlas.scenes[key];
  if(scene){
   const num=atlas.renderer[renderPath].split('\n').findIndex(v=>v.includes("'"+key.split('.').at(-1)+"'"))+1;
   if(num)add('当前状态 · '+scene.mode,renderPath,num,'布局分支')
  }
  for(const n of used){const [p,i]=atlas.functions[n];
   const special=atlas.renderer[p].split('\n').findIndex(s=>s.includes("'"+key+"'"))+1;
   add(n+'()',p,special||i,'当前渲染路径')
  }
  const element=layerMap.get(selected)?.el||iframeDoc.querySelector('.panel,.picture,.card,.item,.titlebar,.btn')||iframeDoc.querySelector('#app');
  const cl=[...element.classList].find(t=>t!=='row'&&t!=='on'&&t!=='grow')||'row';
  items.append(E('b','traceTitle','图层样式 · .'+cl));
  for(const p of Object.keys(atlas.renderer)){
   if(p.startsWith('studio/')&&p.endsWith('.css')){
    const line=atlas.renderer[p].split('\n').findIndex(v=>v.includes('.'+cl))+1;
    if(line)add('样式检索 · .'+cl,p,line,'相关选择器')
   }
  }
  for(const p of ['studio/previews/preview.js','studio/editor/stage.js','studio/renderer/render.js','studio/editor/state.js',
     'studio/editor/main.js','studio/editor/inspector.js','studio/editor/review.js','studio/editor/io.js','studio/editor/trace.js']){
   if(!atlas.renderer[p])continue;
   let line=atlas.renderer[p].split('\n').findIndex(v=>v.includes("'"+key+"'"))+1;
   add(p==='studio/previews/preview.js'?'交互预览':base(p),p,line||1,'Studio 本地代码')
  }
  first?.click()
 }
 function searchable(side,ctx,items,filterFn,make,labels=[]){
  const q=E('input','repoFilter'),list=E('div','traceList'),count=E('div','codeCount'),select=E('select','repoClass');
  q.type='search';q.placeholder=ctx;q.setAttribute('aria-label',ctx);select.setAttribute('aria-label','筛选分类');
  side.append(q);if(labels.length){opts(select,[['','全部分类'],...labels],'');side.append(select)}
  side.classList.add('repoTools');
  const nav=E('div','repoPager'),page=E('input'),total=E('span');
  const previous=B('上页',()=>turn(offset-size,previous)),following=B('下页',()=>turn(offset+size,following));
  const size=65;
  let matched=[],offset=0,lastQuery,lastCategory;
  page.type='number';page.min=1;page.step=1;page.inputMode='numeric';
  page.setAttribute('aria-label','结果页码，回车跳转');
  count.setAttribute('role','status');count.setAttribute('aria-atomic','true');
  nav.append(previous,page,total,following);side.append(count,nav,list);
  function turn(at,trigger){
   ++token;dialogThumbs.reset();
   const pages=Math.ceil(matched.length/size);
   offset=Math.min(Math.max(0,at),Math.max(0,pages-1)*size);
   const end=Math.min(offset+size,matched.length);
   nav.hidden=pages<=1;page.max=Math.max(1,pages);page.value=offset/size+1;
   total.textContent='/ '+pages;previous.disabled=!offset;following.disabled=end>=matched.length;
   count.textContent=matched.length?(offset+1)+'–'+end+' / '+matched.length.toLocaleString()+' 项':'0 项';
   const fragment=document.createDocumentFragment();
   for(let i=offset;i<end;i++){
    const el=make(matched[i]);
    el.addEventListener('click',()=>{
     const prior=list.querySelector('button.on');
     prior?.classList.remove('on');prior?.removeAttribute('aria-current');
     el.classList.add('on');el.setAttribute('aria-current','true')
    });
    fragment.append(el)
   }
   list.replaceChildren(fragment);list.scrollTop=0;
   if(list.firstElementChild)list.firstElementChild.click();
   else if(side.nextElementSibling)side.nextElementSibling.replaceChildren(note('当前没有匹配，试试其他名称或文件路径。'));
   if(trigger?.disabled)page.focus({preventScroll:true})
  }
  function jumpPage(){
   const value=page.valueAsNumber;
   if(!Number.isInteger(value)||value<1||value>Number(page.max)){
    page.value=offset/size+1;return
   }
   if((value-1)*size!==offset)turn((value-1)*size)
  }
  page.onchange=jumpPage;
  page.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing){e.preventDefault();jumpPage()}};
  function fill(){
   const query=q.value.trim().toLowerCase(),category=select.value;
   if(query===lastQuery&&category===lastCategory)return;
   lastQuery=query;lastCategory=category;
   matched=items.filter(item=>filterFn(item,query,category));turn(0)
  }
  let pending=0;
  function refresh(){cancelAnimationFrame(pending);pending=0;if(side.isConnected)fill()}
  q.oninput=e=>{
    if(!e){refresh();return}
    if(e.isComposing)return;
    if(!pending)pending=requestAnimationFrame(refresh);
  };
  q.oncompositionend=select.onchange=refresh;fill()
 }
 function tree(){
  const [side,panel]=split();
  // Index the embedded material once. Never decompress file contents for a
  // directory search or convert a thumbnail into a data URL here.
  if(!studioFiles){
    const labels=new Map(),screens=new Map();
    function attach(path,id,label){
      if(!screens.has(path)){screens.set(path,new Set());labels.set(path,new Set())}
      screens.get(path).add(id);labels.get(path).add(label);
    }
    for(const [id,groups] of Object.entries(atlas.clientScreens||{})){
      for(const group of groups)for(const [label,path] of atlas.clientLinkGroups[group].locations)attach(path,id,label);
    }
    const seen=new Set();
    for(const rec of entries){
      if(rec.group!=='translation'||rec.custom)continue;
      for(const b of variants(rec)){
        const detail=translationBoards.info(b);
        if(!detail)continue;
        const signature=[rec.id,detail.ref,detail.scene].join('/');
        if(seen.has(signature))continue;
        seen.add(signature);
        for(const [path,,symbol] of translationBoards.refs(b))attach(path,rec.id,symbol);
      }
    }
    const paths=[...new Set([...Object.keys(atlas.renderer),...Object.keys(lib.translation.sources)])].sort();
    const rows=[];
    function add(path,kind,symbols,ids=[]){
      const terms=[path,sourceCategories[kind],...symbols,...ids.map(id=>known.get(id)?.title||id)];
      rows.push([path,kind,terms.join(' ').toLowerCase(),ids]);
    }
    for(const p of paths)add(p,p.startsWith('studio/')?'studio':'astra',labels.get(p)||[],[...(screens.get(p)||[])]);
    for(const [p,v] of Object.entries(fileMeta))add(p,v.f,v.s.map(r=>r[0]),v.ids);
    for(const p of Object.keys(atlas.images))add(p,'art',[]);
    for(const [p,f] of atlas.index)add(p,f,[]);
    studioFiles=rows;
  }
  searchable(side,'搜文件、入口、类或已标注的方法',studioFiles,([,kind,terms,ids],q,c)=>
    (!c||c===kind||(c==='loose'&&['view','system','design'].includes(kind)&&!ids.length))&&terms.includes(q),
    ([p,f,,ids])=>{
      const local=f==='astra'||f==='studio';
      const label=(local?'':'Neon · ')+(sourceCategories[f]||f);
      return listItem(base(p),label+' · '+p+(ids.length?' · '+ids.length+' 个关联入口':''),()=>{
        if(Object.hasOwn(atlas.images,p))imageView(panel,p);
        else inspect(panel,p,1,label,local?ids:[]);
      });
    },[...Object.entries(sourceCategories),['loose','Neon 非独立界面与待核对文件']]);
 }
 function calls(){
  const [side,panel]=split(),items=[];
  for(const [p,v] of Object.entries(fileMeta))for(const [n,name,t,end] of v.a)items.push([p,n,name,t,end,v.ids]);
  const types=name=>name.includes('toast')||name.includes('Toast')?'toast':name==='系统界面'?'native':/push|Navigator|Route/.test(name)?'route':'panel';
  searchable(side,'查提示原文、控件、路径',items,([p,n,f,t],q,c)=>(!c||c===types(f))&&hit(p+' '+f+' '+t,q),([p,n,f,t,end,ids])=>listItem(t||f,base(p)+' · L'+n+' · '+f,()=>inspect(panel,p,n,'静态调用 · L'+n+(end>n?'–'+end:''),ids)),[['toast','短提示'],['panel','弹层与菜单'],['route','路由'],['native','系统调用']]);
 }
 function specsPage(){
  const [side,panel]=split();
  searchable(side,'搜设计编号或标题',specs,([k,v],q,c)=>(!c||k.startsWith(c+'.'))&&hit(k+' '+v[0]+' '+v[2].join(' '),q),([k,[name,p,paths,pinned,adjacent]])=>listItem(k+'　'+name,pinned.length+' 个指定入口 · '+paths.length+' 个文件引用',()=>{
   ++token;panel.replaceChildren(E('h2','traceTitle',k+'　'+name),sourceLink('阅读设计文档',p),note('设计文档是历史依据。已实现行为以固定提交的运行代码为准。关联文件可能被多个页面共用。'));
   const sc=E('div','traceList');
   if(!pinned.length)sc.append(note('该条按文档中列出的实现文件反查，以下均为同文件候选。'));
   for(const id of [...new Set(pinned.concat(adjacent))]){
    const r=getRecord(id);if(r)sc.append(listItem(r.title,(pinned.includes(id)?'指定入口':'同文件关联')+' · '+r.id,()=>jump(id)))
   }
   for(const path of paths)if(fileMeta[path])sc.append(listItem(base(path),path,()=>inspect(panel,path,1,k)));
   panel.append(sc)
  }),[...new Set(specs.map(([k])=>k.split('.')[0]))].map(k=>[k,k]))
 }
 function imgUrl(p){let type=p.split('.').pop().toLowerCase();return 'data:image/'+(type==='jpg'?'jpeg':type)+';base64,'+atlas.images[p]}
 function imageView(panel,p){
  ++token;const el=E('img','assetLarge');el.alt=base(p);el.src=imgUrl(p);
  const inf=note(p);el.onload=()=>inf.textContent=el.naturalWidth+' × '+el.naturalHeight+'  ·  '+p;
  panel.replaceChildren(E('div','filePath',base(p)),inf,el,sourceLink('固定版本文件',p));
  quickjump(panel,p.includes('/emo/')?['detail.emote','ui.chat.conversation']:p.includes('webdav')?['ui.data.webdav-illustration']:p.includes('platforms')?['ui.discover.platforms','ui.search.platforms']:['route.Splash'])
 }
 function visuals(){
  if(lib.audit.sourceOnly){const [,panel]=split();panel.append(note('图像库在本地保存。使用 --evidence 载入含图片的设计目录。'));return}
  const [side,panel]=split(),paths=Object.keys(atlas.images),family=p=>p.includes('/emo/')?p.split('/').at(-2):p.includes('/platforms/')?'平台标志':p.includes('/webdav/')?'WebDAV':'客户端图标';
  paths.sort((a,b)=>Number(a.includes('/emo/'))-Number(b.includes('/emo/')));
  searchable(side,'按平台、表情或文件名查找',paths,(p,q,c)=>(!c||family(p)===c)&&hit(p+' '+family(p),q),p=>{
   const bt=listItem(base(p),family(p),()=>imageView(panel,p)),icon=E('img','assetIcon');icon.alt='';dialogThumbs.add(icon,()=>imgUrl(p));bt.classList.add('imageLink');bt.prepend(icon);return bt
  },[...new Set(paths.map(family))].map(k=>[k,k]))
 }
 // Render a bounded slice. Paging keeps keyboard focus inside the list,
 // but filtering never takes focus away from the search field.
 function variantPage(target,items,render,title){
  const size=48,selected=items.findIndex(b=>b.key===current.key);
  function draw(start,move=false){
   const end=Math.min(start+size,items.length),frag=document.createDocumentFragment();
   if(title)frag.append(E('b','traceTitle',title));
   if(!items.length)frag.append(note('没有符合条件的画布'));
   if(items.length>size){
    const status=note('第 '+(start+1)+'–'+end+' 张，共 '+items.length+' 张');
    status.setAttribute('role','status');frag.append(status);
   }
   if(start)frag.append(B('上一页画布',()=>draw(start-size,true),'moreTrace'));
   let active,first;
   for(let i=start;i<end;i++){
    const row=render(items[i]);
    if(i===selected){active=row;row.classList.add('on');row.setAttribute('aria-current','true')}
    first??=row;frag.append(row)
   }
   if(end<items.length)frag.append(B('下一页画布',()=>draw(end,true),'moreTrace'));
   target.replaceChildren(frag);target.scrollTop=0;
   target.onkeydown=e=>{
    if(e.defaultPrevented||e.isComposing||e.ctrlKey||e.metaKey||e.altKey)return;
    if(e.key!=='PageDown'&&e.key!=='PageUp')return;
    e.preventDefault();
    if(e.key==='PageDown'&&end<items.length)draw(end,true);
    if(e.key==='PageUp'&&start>0)draw(start-size,true)
   };
   if(move)first?.focus();
   else if(active&&target.clientHeight){
    const dy=active.getBoundingClientRect().top-target.getBoundingClientRect().top;
    if(dy+active.offsetHeight>target.clientHeight)target.scrollTop=Math.max(0,dy-28)
   }
  }
  draw(Math.floor(Math.max(0,selected)/size)*size)
 }
 function coverage(){
  const [side,panel]=split(),group=E('div','mapSwitch'),grid=E('div','mapContent');
  const totals=E('div','summaryRows');
  const counts=translationBoards.counts;
  const set=[['内置入口',entries.length],['内置画布',boards.length],['基线画布',counts.baseline],
   ['翻译原稿',counts.originals],['翻译适配稿',counts.adapted],['翻译状态',counts.scenes],
   ['设备预设',allProfiles.length],['自建画布',Object.keys(project.copies).length],
   ['Neon 原项目文件',stats.project],['可读源码文件',stats.sourceFiles],['Neon 图形资源',stats.pictures],
   ['已载入参照图',Object.keys(reviewLib.pictures).length],['翻译源码文件',Object.keys(lib.translation.sources).length]];
  for(const [t,n] of set)totals.append(E('span','',t),E('b','',n.toLocaleString()));
  side.append(E('b','traceTitle','PureLive Studio · 当前目录'),totals,
   note('基线 '+stats.allEntries+' 个入口，翻译新增 '+counts.pages+' 个。原稿按整张设计计数，不算设备。'),
   note('Neon 6.0.0 · '+stats.rev.slice(0,9)+' · '+deliveryLabel()),
   note('设计映射、组件测试和设备运行分开记录。'));
  panel.append(group,grid);
  const select=E('select');select.setAttribute('aria-label','查看设备布局');
  const {devices,ranges}=coverageGroups();
  opts(select,[['','当前入口的全部设备与状态'],...Object.keys(profiles).map(p=>[p,profiles[p].name])],'');
  group.append(select);
  function load(){
   const dev=select.value,which=dev?(devices.get(dev)||[]):variants(getRecord(key)||entry);
   const heading=E('h3','traceTitle',dev?(profiles[dev].name+' · '+which.length+' 张'):entry.title);
   grid.replaceChildren(heading,note('跨端尺寸与场景使用相关原图比较，未取得同设备画面时不标为实机。受设备、账号、权限或网络条件限制的项目需要运行验证。'));
   const jumpTools=E('div','traceTools');
   for(const [k,t] of [['translation','翻译设计'],['allNew',stats.addedScenes+' 个专项场景'],['supplement','直播间与弹幕'],['shared','画面相同的入口'],['os','待系统验证']]){
    const {first,count}=ranges.get(k);
    if(count)jumpTools.append(B(t+'　'+count+' 张',()=>{closeModal();setReviewRange(k);if(!auditActive)toggleReview(true);go(first);setAnalysis(true)}))
   }
   const items=E('div','traceList');grid.append(jumpTools,items);
   variantPage(items,which,b=>{
    const e=reviewLib.catalog[b.key];
    return listItem(dev?getRecord(b.id).title+' · '+boardLabel(b):variantLabel(b),
     profiles[b.profile].w+' × '+profiles[b.profile].h+'　'+(e?.shared?.length?'共享画面':'重画')+' · '+(e?.match||''),
     ()=>jump(b.id,b.profile,b.stage))
   })
  }
  select.onchange=load;load()
 }
 function binding(){
  const [side,panel]=split(),list=E('div','traceList'),n=verification.notes[snap],plan=lib.inventory.plans[snap],ev=evidence();
  let first;
  const group=t=>list.append(E('b','traceTitle',t));
  function location(label,p,line,hint){
   const el=listItem(label,base(p)+'  ·  L'+line,()=>{
    qa('button',list).forEach(x=>x.classList.remove('on'));el.classList.add('on');
    inspect(panel,p,line,hint)
   });
   list.append(el);first??=el
  }
  side.append(E('b','traceTitle',plan?'#'+plan.no+'  '+entry.title:entry.title),note(snap),list);
  if(n)list.append(note(n.active?'交付稿已逐图核对':reviewLib.sourceOnly?'交付稿记录 · 本机证据未载入':'记录已过期'),note(n.observation),note(n.decision));
  else list.append(note('尚待逐图对比，以下是可定位的源码。'));
  if(tr){
   group('Astra · '+tr.label);
   list.append(note(tr.sheet.review));
   for(const [path,line,label] of refs)location(label,path,line,'开发源码 · 待验收');
   first?.click();return
  }
  const linked=clientLocations(current);
  if(linked.length){
   group('应用源码 · 开发中');
   for(const area of linked){
    list.append(note(area.note));
    for(const [label,path,line] of area.locations)location(label,path,line,'应用源码 · 待验收')
   }
  }
  group('Astra 6.3 组件');
  if(n?.client.length){
   list.append(note((n.test?'Flutter '+verification.testedVersion+' 组件测试通过':'测试待更新')+(linked.length?' · 预览组件记录':' · 暂无应用源码定位')));
   for(const [sym,p,line] of n.client)location(sym,p,line,'Astra · '+sym);
   if(n.testLine)location('本图测试参数',verification.matrix,n.testLine,snap);
   location('测试实现',n.spec,1,'Flutter 组件测试');
   const affected=Object.keys(verification.notes).filter(k=>verification.notes[k].client.some(([sym])=>n.client.some(([a])=>sym===a)));
   const select=E('select','sourceJump');select.setAttribute('aria-label','共享组件的画布');
   opts(select,[['','共享组件的画布 · '+affected.length],...affected.map(k=>[k,'#'+verification.notes[k].no+'  '+k])],'');
   select.onchange=()=>{if(select.value){closeModal();setReviewRange('');go(lookup(select.value))}};list.append(select)
  }else list.append(note('尚未绑定 Flutter 实现'));
  group('Studio 绘图函数');
  if(!ev.layers)list.append(note('缺少本版渲染证据'));
  else for(const fn of [...(verification.drawn[snap]||[])].reverse()){
   const [path,line]=atlas.functions[fn];location(fn,path,line,'本图渲染时调用')
  }
  if(plan&&(['route.Favorite','route.Initial','route.Splash'].includes(plan.id)||(plan.id==='route.LivePlay'&&plan.stage==='pip'))){
   location('布局与样式','studio/renderer/following.css',1,'浏览器样式');
   location('预览操作','studio/previews/review-preview.js',1,'本地交互')
  }
  if(plan&&['route.FavoriteAreas','route.Popular','route.Areas','route.AreaRooms'].includes(plan.id)){
   location('布局与样式','studio/renderer/explore.css',1,'浏览器样式');
   location('预览操作','studio/previews/browse-preview.js',1,'本地交互')
  }
  if(plan?.id==='route.LivePlay'){
   location('控件与样式','studio/renderer/watch63.css',1,'播放画面和控制栏');
   location('预览操作','studio/previews/live-preview.js',1,'本地交互')
  }
  if(plan?.id==='route.Multiview'){
   location('多画面布局','studio/renderer/viewgrid.css',1,'格位与工具');
   location('选台和声音','studio/previews/multiview-preview.js',1,'本地交互')
  }
  if(plan?.id==='route.Search'){
   location('搜索排版','studio/renderer/find63.css',1,'输入、筛选和结果');
   location('关键词和分享链接','studio/previews/find-preview.js',1,'本地交互')
  }
  if(plan?.id==='route.Settings'){
   location('设置总览排版','studio/renderer/options63.css',1,'导航和设置内容');
   location('设置目录与搜索','studio/previews/options-preview.js',1,'本地预览')
  }
  if(plan?.id==='route.Backup'){
   location('备份目录布局','studio/renderer/vault63.css',1,'位置、操作和文件');
   location('备份与恢复','studio/previews/vault-preview.js',1,'本地预览')
  }
  if(['route.RemoteSync','route.PlaybackRemote','route.ScreenMirror'].includes(plan?.id)){
   location('局域网和镜像布局','studio/renderer/remote63.css',1,'收发设备与状态');
   location('设备交互','studio/previews/remote-preview.js',1,'本地预览')
  }
  if(lib.runtime?.items?.[snap]){
   group('Flutter 运行图');
   list.append(B('查看三图对照',()=>openRuntime(snap),'wide'));
   location('预览应用','studio/runtime/main.dart',1,'Flutter 运行图来源')
  }
  if(['route.About','route.VersionHistory'].includes(plan?.id)){
   location('版本与项目布局','studio/renderer/info63.css',1,'产品信息与历史说明');
   location('版本搜索和选择','studio/previews/info-preview.js',1,'离线历史记录')
  }
  if(['route.History','route.WatchJournal','detail.journal','detail.journalRange'].includes(plan?.id)){
   location('历史与日志','studio/renderer/history63.css',1,'按日期分组和观看事件');
   location('记录管理与筛选','studio/previews/history-preview.js',1,'本地示例状态')
  }
  if(['route.Mine','route.SignIn','route.UserManage','route.FollowBatch','detail.batchFile','detail.batchSkip'].includes(plan?.id)){
   location('账号和导入布局','studio/renderer/account63.css',1,'备份路径和批量核对');
   location('导入筛选与账号跳转','studio/previews/account-preview.js',1,'仅在本地操作示例数据')
  }
  if(['route.SettingsDanmuShield','route.SettingsHotAreas','route.DanmakuSettings'].includes(plan?.id)){
   location('弹幕与平台布局','studio/renderer/danmaku63.css',1,'屏蔽、预设和平台顺序');
   location('筛选与拖动','studio/previews/danmaku-preview.js',1,'预览设置和点击操作')
  }
  if(["route.SettingsAccount", "route.BiliBiliQRLogin", "route.BiliBiliWebLogin", "route.Toolbox", "route.HuyaCookie", "route.DouyuAccountCookie", "route.DouyinCookie", "route.TwitchCookie", "route.YyCookie", "route.Soop", "route.DouyuCookie", "route.KuaishouCookie"].includes(plan?.id)){
   location('账号与工具布局','studio/renderer/platforms63.css',1,'登录方式、有效平台与分享链接');
   location('账号与链接交互','studio/previews/platforms-preview.js',1,'本地示例与分享文字识别')
  }
  if(["route.VideoCatalog", "route.DouyuVod", "route.HuyaArchives", "route.ReplayArchives", "route.ArchivePlayer"].includes(plan?.id)){
   location('视频和回放布局','studio/renderer/archives63.css',1,'目录、进度、选集与播放器');
   location('视频和回放交互','studio/previews/archives-preview.js',1,'本地筛选、选集、拖动与倍速')
  }
  if(plan?.id.startsWith('site.')){
   location('直播间布局','studio/renderer/stations63.css',1,'宽窄屏、竖播、语音和频道节目单');
   location('直播间交互','studio/previews/stations-preview.js',1,'同房间重试、全屏、锁定和本地消息')
  }
  if(plan?.id.startsWith('search.')){
   location('同名选项和关键字','studio/renderer/locator63.js',1,'结果排序、同组入口');
   location('结果布局','studio/renderer/locator63.css',1,'窄屏与分栏');
   location('跳转与键盘','studio/previews/locator-preview.js',1,'查询、输入和返回')
  }
  if(/^(category|setting|subpage)\./.test(plan?.id||'')){
   location('控件和关联条件','studio/renderer/preferences63.js',1,'平台与前置项');
   location('外观和触控范围','studio/renderer/preferences63.css',1,'分类与设置单项');
   location('操作逻辑','studio/previews/preferences-preview.js',1,'临时设置、排序与恢复')
  }
  if(["route.QrScan", "route.WebDavPage", "route.VersionPage", "route.RecordPage", "route.Recorder", "route.RecordSettings", "route.WebSearch", "route.Iptv", "route.SettingsTags", "route.LocalInteraction", "route.Logs", "kit.type", "kit.control", "kit.media", "kit.nav", "kit.chat", "kit.notice"].includes(plan?.id)){
   location('工具和组件','studio/renderer/utilities63.js',1,'页面内容、状态和定位');
   location('布局与操作范围','studio/renderer/utilities63.css',1,'窄屏、宽屏和电视');
   location('操作逻辑','studio/previews/utilities-preview.js',1,'排序、筛选、回退和确认')
  }
  if(/^(tv\.|ui\.tv\.|detail\.tv)/.test(plan?.id||'')){
   location('电视布局与焦点','studio/renderer/television63.js',1,'卡片、选项和预览');
   location('配色与焦点边界','studio/renderer/television63.css',1,'电视与 Fire TV');
   location('遥控器操作','studio/previews/television-preview.js',1,'方向键、确认与返回')
  }
  if(["ui.home.phone", "ui.home.rail", "ui.home.actions", "ui.home.platforms", "ui.home.refresh", "ui.home.refresh-view", "ui.home.refresh-job", "ui.home.refresh-delete", "ui.home.refresh-range", "ui.home.refresh-tag", "ui.home.refresh-view-editor", "ui.home.refresh-job-editor", "ui.home.refresh-date", "ui.home.refresh-time", "ui.home.clear-history", "ui.home.history-menu", "ui.home.history-limit", "ui.home.tag-editor", "ui.home.tag-detail", "ui.home.tag-delete", "ui.home.batch", "ui.home.export", "ui.home.list-order", "ui.home.bind-special", "ui.home.create-special", "ui.home.organize", "ui.home.follow-and-tag", "ui.home.batch-tags", "ui.home.manual-order", "ui.home.edit-text", "ui.home.choose-tags", "ui.home.alert-limit", "ui.home.room-note", "ui.home.room-tags", "ui.home.cards", "ui.home.card-menu", "ui.home.unfollow", "ui.home.pre-follow", "ui.home.card-tags", "ui.home.related", "ui.home.relate-merge", "ui.home.relate-remove", "ui.home.paging", "ui.home.direct-quality", "ui.home.direct-line", "ui.home.presets", "ui.home.remove-presets", "ui.home.add-queue", "ui.home.preset-by-tag", "ui.home.preset-actions", "ui.home.preset-delete", "ui.home.edit-targets", "ui.home.queue", "ui.home.queue-confirm", "ui.home.live-policy", "ui.home.fallback", "ui.home.fallback-scope", "ui.home.fallback-followed", "ui.home.fallback-platform", "ui.home.fallback-area", "ui.home.appointment-remove", "ui.home.appointment-type", "ui.home.appointment-time", "ui.home.appointment", "ui.home.remove-one", "ui.home.history-filter", "ui.home.live-notice", "ui.home.jump", "ui.home.cellular", "ui.home.login-required", "detail.refresh", "detail.refreshStop", "detail.longName", "detail.cardFallback", "detail.batchFile", "detail.batchSkip", "detail.undoDelete", "detail.foldHome", "detail.split", "detail.safe", "ui.discover.platforms", "ui.discover.area-platforms", "ui.discover.area-platform", "ui.discover.area-actions", "ui.discover.custom-area", "ui.discover.custom-name", "ui.discover.custom-follow", "ui.discover.default-platform", "detail.areaSafe", "detail.platformCold", "ui.search.scope", "ui.search.missing-webview", "ui.search.platforms", "ui.search.history", "ui.search.options", "ui.search.rooms", "ui.search.anchors", "ui.search.sort", "ui.search.coverage", "ui.search.link", "ui.search.room-banner", "ui.search.web-error", "detail.picarto", "detail.searchPartial", "detail.searchEmpty", "detail.shareSelect", "detail.clipboardCancel"].includes(plan?.id)){
   location('首页、分区与搜索','studio/renderer/shelves63.js',1,'页面和导航');
   location('多选、弹窗与日期','studio/renderer/scene_panel.js',1,'交互控件');
   location('尺寸与颜色','studio/renderer/scene_panel.css',1,'响应式布局');
   location('预览操作','studio/previews/shelves-preview.js',1,'筛选和路由')
  }
  if(["ui.settings.two-pane", "ui.settings.one-pane", "ui.settings.search", "ui.settings.color", "ui.settings.language", "ui.settings.spacing", "ui.settings.typography", "ui.settings.font-reset", "ui.settings.loaders", "ui.settings.loader-reset", "ui.settings.loader-color", "ui.settings.room-cards", "ui.settings.card-reset", "ui.settings.page-size", "ui.settings.audience-data", "ui.settings.background-guide", "ui.settings.background", "ui.settings.background-clear", "ui.settings.background-color", "ui.settings.background-fit", "ui.settings.cache", "ui.settings.config", "ui.settings.fonts", "ui.settings.font-delete", "ui.settings.font-style", "ui.settings.font-menu", "ui.settings.danmaku-fonts", "ui.settings.hud", "ui.settings.hud-choice", "ui.settings.hud-reset", "ui.settings.mini-size", "ui.settings.mpv", "ui.settings.playback-reset", "ui.settings.pip", "ui.settings.room-defaults", "ui.settings.separate-window", "ui.settings.reset-window", "ui.settings.prefer-platform", "ui.settings.platform-search", "ui.settings.twitch", "ui.settings.proxy", "ui.settings.window-size", "ui.settings.close", "ui.settings.value-choice", "ui.settings.value-number", "ui.settings.value-color", "ui.settings.templates", "detail.scale", "detail.contrast", "detail.reduce", "detail.wallpaperPane", "detail.transient", "ui.system.download-dir", "ui.system.release", "ui.system.download-confirm", "ui.system.progress", "ui.system.new-version", "ui.system.download-source", "ui.system.close", "ui.system.quit-record", "ui.system.desktop-title", "ui.system.mac-title", "ui.system.tray", "ui.system.mini-window", "ui.system.mac-app", "ui.system.mac-file", "ui.system.mac-edit", "ui.system.mac-view", "ui.system.mac-play", "ui.system.mac-window", "ui.system.mac-help", "ui.system.open-link", "ui.system.failure", "ui.system.browser", "ui.system.battery", "ui.system.notification", "ui.system.notification-disabled", "ui.system.record-notice", "ui.system.all-files", "ui.system.remote-input", "ui.system.pip", "ui.system.android-float", "ui.system.installer-permission", "ui.system.lan-permission", "ui.system.native-notice", "ui.system.native-battery", "ui.system.notification-system", "ui.system.native-storage", "ui.system.ios-keys", "ui.system.ios-share", "ui.system.windows-install", "ui.system.windows-blocked", "ui.system.licenses", "ui.system.details", "ui.system.native-window", "ui.system.share", "ui.system.files", "ui.system.save", "ui.system.directory", "detail.updateError", "detail.updateComplete", "detail.desktopHide", "detail.winKey", "detail.iosBars", "detail.iosRemote", "detail.androidPermission", "detail.dragFile", "detail.macControls", "detail.shortcuts", "detail.restoreWindow", "ui.data.clear-session", "ui.data.clear-journal", "ui.data.backup-delete", "ui.data.restore-mode", "ui.data.files", "ui.data.contents", "ui.data.overwrite", "ui.data.logs-clear", "ui.data.log-level", "ui.data.tv-address", "ui.data.tv-scan", "ui.data.auto", "ui.data.auto-interval", "ui.data.auto-content", "ui.data.auto-count", "ui.data.webdav-config", "ui.data.webdav-help", "ui.data.webdav-illustration", "ui.data.webdav-delete", "ui.data.webdav-restore", "ui.data.webdav-actions", "ui.data.preview", "detail.journal", "detail.journalRange", "detail.restoreAsk", "detail.webdavConflict", "ui.account.sign-out", "ui.account.douyu-editor", "ui.account.web", "ui.account.xhs", "ui.account.manual", "ui.account.douyu-renew", "ui.account.bili-accounts", "ui.account.qr-status", "detail.qrExpired", "detail.qrWait", "detail.cookieBad", "detail.loginCloud", "ui.remote.address", "ui.remote.pair-code", "ui.remote.send-parts", "ui.remote.receive-preview", "ui.remote.allow", "ui.remote.mode", "ui.remote.capture-hint", "ui.remote.receiver", "ui.remote.sender", "ui.remote.dpad", "ui.remote.push", "ui.remote.screen", "ui.remote.choose-screen", "ui.remote.capture", "ui.remote.cast", "ui.remote.phone-form", "ui.remote.phone-result", "ui.remote.phone-read", "ui.remote.web-pair", "ui.remote.web-remote", "ui.remote.web-mirror", "ui.remote.screen-notice", "ui.remote.manual", "detail.remoteRefuse", "ui.iptv.channels", "ui.iptv.source-action", "ui.iptv.origin", "ui.iptv.path", "ui.iptv.replace", "ui.iptv.url", "ui.iptv.text", "ui.iptv.guide", "ui.iptv.delete", "ui.iptv.popular", "ui.iptv.interval", "ui.iptv.ua", "ui.iptv.epg", "ui.iptv.epg-wide", "ui.iptv.catchup", "detail.iptvEmpty", "detail.iptvSync", "detail.iptvRtp", "ui.record.badge", "ui.record.panel", "ui.record.filters", "ui.record.polling", "ui.record.delete", "ui.record.task", "ui.record.reason", "ui.record.player", "ui.record.speed", "ui.record.erase", "ui.record.directory", "ui.record.max-size", "ui.record.quality", "ui.record.timeout", "ui.record.buffer", "ui.record.stop-alert", "ui.record.running", "detail.recWait", "detail.recFinish", "detail.recFail", "detail.recLimit"].includes(plan?.id)){
   location('设置、设备与录制','studio/renderer/tools63.js',1,'页面及状态');
   location('响应布局','studio/renderer/tools63.css',1,'视觉规则');
   location('操作预览','studio/previews/tools-preview.js',1,'输入与跳转');
   location('控件','studio/renderer/scene_panel.js',1,'弹窗和选择')
  }
  if(["ui.room.rotation", "ui.room.switch-pref", "ui.room.pick", "ui.room.pick-many", "ui.room.clipboard-room", "ui.room.portrait", "ui.room.details", "ui.room.top", "ui.room.bottom", "ui.room.playback-status", "ui.room.failure", "ui.room.audio-only", "ui.room.catch-up", "ui.room.portrait-fit", "ui.room.lock", "ui.room.portrait-tip", "ui.room.portrait-diagnostics", "ui.room.swipe", "ui.room.zoom", "ui.room.hud", "ui.room.mini", "ui.room.mini-player", "ui.room.jump-denied", "ui.room.menu", "ui.room.menu-panel", "ui.room.stream", "ui.room.external", "ui.room.info", "ui.room.orientation", "ui.room.sleep", "ui.room.volume", "ui.room.direct", "ui.room.fit", "ui.room.gain", "ui.room.switch", "ui.room.rotation-list", "ui.room.media-notice", "ui.room.rewind", "ui.room.quality-menu", "ui.room.line-menu", "ui.room.merged-menu", "ui.room.float-tip", "detail.foldRoom", "detail.switchIme", "detail.switchEmpty", "detail.switchEdge", "detail.qualityTight", "detail.portraitInfo", "detail.voice", "detail.portraitStream", "detail.buffer", "detail.offline", "detail.network", "detail.gainRail", "detail.hudLeft", "detail.hudStyle", "detail.unreadOff", "detail.grab", "detail.floating", "detail.shot", "detail.handOff", "detail.desktopNew", "ui.chat.mini-chat", "ui.chat.chat-wide", "ui.chat.chat-full", "ui.chat.conversation", "ui.chat.drawer", "ui.chat.look", "ui.chat.filter", "ui.chat.more", "ui.chat.message", "ui.chat.keyword", "ui.chat.super", "ui.chat.running", "ui.chat.portrait", "ui.chat.blocks", "ui.chat.connection-number", "ui.chat.connection-time", "ui.chat.marks", "ui.chat.mark-style", "ui.chat.mark-note", "ui.chat.mark-actions", "ui.chat.composer", "ui.chat.local", "ui.chat.top-up", "ui.chat.gifts", "ui.chat.nickname", "ui.chat.local-history", "ui.chat.phrase", "ui.chat.local-style", "ui.chat.gift-effect", "ui.chat.preview", "ui.chat.gift-banner", "ui.chat.diagnostics", "ui.chat.reconnect", "detail.toast", "detail.verticalChat", "detail.guest", "detail.chatMixed", "detail.giftCombo", "detail.superUnread", "detail.superEmpty", "detail.chatBackoff", "detail.messagePlus", "detail.localSend", "detail.emote", "detail.miniColor", "ui.multi.mode", "ui.multi.portrait", "ui.multi.landscape", "ui.multi.wide", "ui.multi.projection", "ui.multi.chrome", "ui.multi.chat", "ui.multi.restore", "ui.multi.selected", "ui.multi.picker", "ui.multi.options", "ui.multi.settings", "ui.multi.frame", "ui.multi.aspect", "ui.multi.area", "ui.multi.overlay", "ui.multi.presets", "ui.multi.style", "ui.multi.danmaku", "ui.multi.number", "ui.multi.border", "ui.multi.focus", "detail.multiMute", "detail.multiSwap", "detail.wallDetach", "ui.replay.collection", "ui.replay.date", "ui.replay.douyu", "ui.replay.clear", "ui.replay.speed", "ui.replay.speed-panel", "ui.replay.scenes", "ui.replay.seek", "ui.replay.controls", "ui.replay.creator", "ui.replay.date-range", "detail.archiveFind", "detail.archiveEmpty", "detail.archiveMore", "detail.archiveEnd", "detail.seek", "ui.media.filter", "ui.media.author-order", "ui.media.platforms", "detail.videoBrowser"].includes(plan?.id)){
   location('直播间、弹幕、多画面与回放','studio/renderer/theater63.js',1,'页面及状态');
   location('控制栏与侧栏','studio/renderer/theater63.css',1,'视觉规则');
   location('操作预览','studio/previews/theater-preview.js',1,'输入与跳转');
   location('控件','studio/renderer/scene_panel.js',1,'弹窗和选择')
  }
  group('Neon 6.0 原版');
  if(plan){list.append(note(ev.match+' · '+plan.ref));location(plan.method||'入口',plan.source,plan.line,'Neon 6.0')}
  if(plan?.id==='route.FavoriteAreas')for(const [p,line]of refs)if(p.endsWith('/favorite_areas_view.dart'))location('关注分区视图',p,line,'Neon 6.0 · 具体页面');
  if(!first)panel.append(note('自建画布还没有代码记录。'));else first.click()
 }
 function ledger(){
  const [side,panel]=split(),search=E('input'),list=E('div','traceList'),target=E('div','traceList'),filter=E('select','sourceJump');
  side.classList.add('ledgerTools');panel.classList.add('ledgerDetail');
  list.setAttribute('role','group');target.setAttribute('role','group');
  target.setAttribute('aria-label','当前入口的画布');
  const verified=k=>verification.notes[k]?.active;
  const tally=bs=>bs.filter(localReviewed).length;
  const sources=bs=>new Set(bs.filter(b=>verified(b.key)).map(b=>reviewLib.catalog[b.key].image)
    .filter(id=>id&&reviewLib.pictures[id])).size;
  const names={android:'Android 模拟器',windows:'Windows 组件图',linux:'Linux 组件图',layout:'桌面模拟目标尺寸',pending:reviewLib.sourceOnly?'未加载本地实图':'实图待采集'};
  const proof=reviewProof;
  const {totalOnOS,layout}=reviewEvidenceCounts();
  const title=E('b','traceTitle','本机复核 '+localTotal()+' / '+boards.length+' 张');
  const status=note(deliveryLabel()+'。当前版本有效记录 '+verifiedTotal+' 张，组件测试记录 '+verification.componentCases+' 张。目标平台预览 '+totalOnOS+' 张，模拟尺寸 '+layout+' 张。');
  function selectBoard(b){
   closeModal();setReviewRange(filter.value,search.value);go(b);if(!auditActive)toggleReview(true);else setAnalysis(true)
  }
  const resume=B('继续查看',()=>{},'solid');
  side.append(resume);
  search.type='search';search.placeholder='搜索编号、入口、设备或状态';search.setAttribute('aria-label','搜索审核进度');
  const counts={host:totalOnOS,layout,pending:boards.length-totalOnOS-layout};
  opts(filter,reviewFilters.map(([k,t])=>[k,Object.hasOwn(counts,k)?t+' · '+counts[k]:t]),reviewRange);
  filter.setAttribute('aria-label','进度范围');
  side.append(search,filter,list);
  panel.append(title,status,note('本机进度只统计手动标记为“已复核”的内置画布。'),target);
  search.value=reviewQuery;
  let results=new Map(),page=0,activeId,displayed;
  const pageSize=80;
  function open(id){
   activeId=id;
   const bs=results.get(id);target.onkeydown=null;target.replaceChildren();
   if(!bs){target.append(note('没有符合条件的入口'));return}
   const heading=getRecord(id).title+'　'+tally(bs)+' / '+bs.length+' 张已复核 · '+sources(bs)+' 张有效 Neon 参照';
   variantPage(target,bs,b=>{
    const key=b.key,n=verification.notes[key],ev=reviewLib.catalog[key];
    const item=listItem('#'+(reviewSet.get(key)+1)+'　'+variantLabel(b),
     (reviewStatus(key)||'未标记')+'　'+(n?.active?'记录有效':n?'历史记录':'新稿')+'　'+ev.match+'　'+(n?.test?'Flutter 已测':'组件待验收')+'　'+names[proof(b)]+(n?.active?'　'+n.decision:''),()=>selectBoard(b));
    item.dataset.key=key;item.dataset.proof=proof(b);return item
   },heading)
   for(const btn of list.querySelectorAll('[data-id]')){
    btn.classList.toggle('on',btn.dataset.id===id);
    btn.setAttribute('aria-pressed',String(btn.dataset.id===id));
   }
  }
  function drawPage(ids,at,chosen,move=false){
   page=at;
   const fragment=document.createDocumentFragment(),last=Math.min(page+pageSize,ids.length);
   list.setAttribute('aria-label',ids.length?'入口 '+(page+1)+' 到 '+last+'，共 '+ids.length+' 个':'未找到入口');
   if(page>0)fragment.append(B('上一页入口',()=>drawPage(ids,page-pageSize,ids[page-pageSize],true),'moreTrace'));
   for(const id of ids.slice(page,last)){
    const items=results.get(id);
    const item=listItem(getRecord(id).title+'　'+tally(items)+' / '+items.length,id,()=>open(id));
    item.dataset.id=id;fragment.append(item);
   }
   if(last<ids.length)fragment.append(B('下一页入口 · '+last+' / '+ids.length,()=>drawPage(ids,last,ids[last],true),'moreTrace'));
   list.replaceChildren(fragment);open(chosen);
   const active=list.querySelector('button.on');
   list.scrollTop=active?Math.max(0,active.offsetTop-list.offsetTop-40):0;
   if(move)active?.focus({preventScroll:true});
   list.onkeydown=e=>{
    if(e.defaultPrevented||e.isComposing||e.ctrlKey||e.metaKey||e.altKey)return;
    if(e.key!=='PageDown'&&e.key!=='PageUp')return;
    e.preventDefault();
    if(e.key==='PageDown'&&last<ids.length)drawPage(ids,last,ids[last],true);
    if(e.key==='PageUp'&&at>0)drawPage(ids,at-pageSize,ids[at-pageSize],true)
   }
  }
  function refresh(){
   const {items}=filteredReviews(filter.value,search.value);
   if(displayed===items)return;
   displayed=items;
   results=new Map();
   let first,next;
   const position=reviewSet.get(current.key)??-1;
   for(const b of items){
    if(!results.has(b.id))results.set(b.id,[]);
    results.get(b.id).push(b);
    if(!next&&!localReviewed(b)){
     first??=b;
     if(reviewSet.get(b.key)>=position)next=b
    }
   }
   next??=first;
   resume.hidden=!next;
   if(next){
    resume.textContent='继续查看 #'+(reviewSet.get(next.key)+1)+'　'+getRecord(next.id).title;
    resume.title=resume.textContent;
    resume.onclick=()=>selectBoard(next)
   }
   const ids=[...results.keys()];
   const chosen=results.has(activeId)?activeId:results.has(key)?key:ids[0];
   const offset=Math.max(0,ids.indexOf(chosen));
   drawPage(ids,Math.floor(offset/pageSize)*pageSize,chosen);
  }
  search.oninput=e=>{if(!e.isComposing)refresh()};
  search.onkeydown=e=>{
   if(e.isComposing)return;
   if(e.key==='ArrowDown'){e.preventDefault();list.querySelector('button.on')?.focus()}
   if(e.key==='Enter'&&displayed?.length===1){e.preventDefault();selectBoard(displayed[0])}
  };
  search.oncompositionend=filter.onchange=refresh;refresh()
 }
 function roadmap(){
  const [side,panel]=split(),nav=E('div','traceList'),body=E('div','roadmapText');
  side.append(E('b','traceTitle','项目维护'),note('已接入 astra-6.3-max 开发分支'),nav);
  const mapped=mappedBoards();
  panel.append(body);body.append(E('h2','','从设计稿追溯到代码'),
   E('p','',deliveryLabel()+'。本机复核 '+localTotal()+' / '+boards.length+' 张。当前版本有效记录 '+verifiedTotal+' 张，组件测试记录 '+verification.componentCases+' 张。'),
   E('p','',mapped+' 张画布可定位到相关应用源码。共享入口的设备与状态分别验收。'));
  if(lib.runtime?.previews)body.append(E('p','','本机另有 '+Object.keys(lib.runtime.previews).length+' 张 Flutter 渲染预览，待核对，未计入三图对照。'));
  if(lib.runtime?.counts)body.append(E('p','','三图对照已关联 '+lib.runtime.counts.all+' 张画布，其中包含 '+lib.runtime.counts.android+' 张 Android 模拟器系统截图，另有 '+lib.runtime.counts.windows+' 张 Windows 组件运行图。点击画布下的 Flutter 实图可查看原图。'));
  verification.summary.forEach(([heading,description],i)=>{
   const h=E('h3','',heading);body.append(h,E('p','',description));
   const link=B(String(i+1).padStart(2,'0')+'　'+heading,()=>{body.scrollTop+=h.getBoundingClientRect().top-body.getBoundingClientRect().top-8});
   nav.append(link)
  })
 }
 function switchView(tab){
  dialogThumbs.reset();
  ++token;sectionPicker.value=tab;
  qa('button',nav).forEach(b=>{b.classList.toggle('on',b.dataset.tab===tab);b.setAttribute('aria-pressed',b.dataset.tab===tab?'true':'false')});
  const active=nav.querySelector('button.on');
  if(active&&active.offsetWidth)active.scrollIntoView({inline:'nearest',block:'nearest'});
  ({current:localCode,client:applicationCode,binding,ledger,roadmap,layout:renderer,tree,calls,design:specsPage,art:visuals,map:coverage})[tab]()
 }
 for(const [tab,title] of kinds){const bt=B(title,()=>switchView(tab));bt.dataset.tab=tab;nav.append(bt)}
 info.append(E('span','',getRecord(key)?.title||entry.title),E('small','',prof.name+'  /  '+(tr?.label||stateName[current.stage]||current.stage)+'  ·  '+key));
 wrap.append(info,nav,main);bigModal('代码与覆盖',wrap);traceDialog.classList.add('traceDialog');
 traceDialog.addEventListener('close',()=>{++token;traceDialog.classList.remove('traceDialog')},{once:true});
 switchView(kinds.some(([id])=>id===initial)?initial:kinds[0][0])
}
