let drawerTrigger;
function mobileOff(){
 const trigger=drawerTrigger;
 drawerTrigger=null;
 document.body.classList.remove('leftOpen','rightOpen');
 if(trigger?.isConnected){
  trigger.setAttribute('aria-expanded','false');
  if(trigger.getClientRects().length)trigger.focus({preventScroll:true})
 }
}
function mobile(side,trigger){
 const name=side+'Open';mobileOff();
 if(innerWidth<=920||side==='left'&&document.body.classList.contains('auditLarge')){
  document.body.classList.add(name);
  drawerTrigger=trigger;
  trigger?.setAttribute('aria-expanded','true');
  const drawer=$(side);
  // A hidden drawer has no scrollable geometry during renderList().
  if(side==='left'&&left==='boards'&&!document.body.classList.contains('analysis')){
   listRows.get(entry.id)?.scrollIntoView({block:'nearest'})
  }
  drawer.querySelector('.switch button.on')?.focus({preventScroll:true})
 }
}
function showLeft(t){setAnalysis(false);left=t;renderSidebar()}
function glyph(key){const el=E('i','glyph'+(key.startsWith('mi:')?' material':''),iconText(key));return el}
const groupGlyph={home:'heart_3',discover:'fire',search:'search',room:'live',chat:'chat_3',replay:'history',multi:'layout_grid',record:'record_circle',iptv:'tv_2',media:'movie',account:'user_3',settings:'settings_3',data:'cloud',remote:'cast',system:'information',tv:'tv_2',find:'search',providers:'broadcast',components:'palette',custom:'pencil'};
const listRows=new Map(),directoryText=new WeakMap();
const caseFoldedBoards=new Map();
function boardKey(value){
 const folded=value.toLowerCase();
 if(!caseFoldedBoards.size){
   for(const b of boards){
     const key=b.key.toLowerCase();
     if(!caseFoldedBoards.has(key))caseFoldedBoards.set(key,b)
   }
 }
 return caseFoldedBoards.get(folded)
}
function directoryTarget(r,exact){
 if(exact?.id===r.id&&(!search.changed||r.custom||editedCanvas(exact)))return exact;
 if(!search.changed||r.custom)return selectSpec(r,current.profile);
 const edits=variants(r).filter(editedCanvas);
 return edits.find(b=>b.profile===current.profile&&b.stage===current.stage)||
   edits.find(b=>b.profile===current.profile)||edits[0]||selectSpec(r,current.profile)
}
function directoryButton(r,direct){
 const b=B('',()=>{
   const target=directBoard(search.boards);
   go(directoryTarget(r,target));mobileOff()
 },'itemBtn');
 b.dataset.id=r.id;
 const tag=E('div','tag'),d=E('div','desc');
 tag.append(glyph(r.group==='translation'?'ri:translate_2':'ri:'+groupGlyph[r.group]+'_line'));
 d.append(E('b','',r.title),E('small','',groups[r.group]+' · '+kinds[r.type]+' · '+(r.custom?1:r.variants.length)));
 b.append(tag,d);
 const selectedRow=entry.id===r.id;
 b.classList.toggle('on',selectedRow);
 b.classList.toggle('changed',!!matchEdited(r));
 if(selectedRow)b.setAttribute('aria-current','page');else b.removeAttribute('aria-current');
 if(direct?.id===r.id)d.append(E('small','directHit',variantLabel(direct)));
 return b
}
let directoryCache='';
function directorySignature(){
 return JSON.stringify([version,search.boards,search.type,search.group,search.changed])
}
function markRows(){
 if(left==='boards'){
  if(search.changed){
   const hit=directBoard(search.boards);
   if(hit||activeList.includes(entry)!==!!matchEdited(entry)){renderList(true);return}
  }
  const n=listRows.get(entry.id);if(n)n.classList.toggle('changed',!!matchEdited(entry))
 }else if(left==='layers'){
  for(const [id,n] of listRows){n.classList.toggle('on',id===selected);n.classList.toggle('changed',!!boardData().layers?.[id])}
  const row=listRows.get(selected);if(row)row.scrollIntoView({block:'nearest'})
 }
}
function renderSidebar(reuse=false){
 if(reuse&&left==='boards'&&directoryCache===directorySignature()){
   const old=$('list').querySelector('[aria-current="page"]'),next=listRows.get(entry.id);
   if(!next&&activeList.includes(entry)){renderList(true);return}
   if(old!==next){
     old?.removeAttribute('aria-current');old?.classList.remove('on');
     next?.setAttribute('aria-current','page');next?.classList.add('on');
     next?.scrollIntoView({block:'nearest'})
   }
   return
 }
 for(const b of qa('[data-left]'))b.classList.toggle('on',b.dataset.left===left);
 const box=$('filters'),find=input(search[left],()=>{},'search','搜索');
 find.id='query';find.placeholder=left==='boards'?'搜索名称、画布 ID 或 #编号':left==='layers'?'搜索图层、文字或类名':search.asset==='icons'?'搜索图标，例如 play、heart':'搜索本地图片';
 find.setAttribute('aria-label',find.placeholder);
  find.oninput=find.oncompositionend=e=>{
    if(e.isComposing||search[left]===find.value)return;
    search[left]=find.value;
    if(left==='boards'&&directBoard(find.value)){
      Object.assign(search,{group:'',type:'',changed:false});
      $('groupFilter').value='';$('typeFilter').value='';
      $('changedOnly').classList.remove('on');$('changedOnly').setAttribute('aria-pressed','false');
    }
    renderList(false)
  };
  find.onkeydown=e=>{
   if(e.isComposing)return;
   if(e.key==='ArrowDown'&&left==='boards'&&activeList.length){
     e.preventDefault();focusDirectory(0);return
   }
   if(e.key==='Enter'&&left==='boards'&&activeList.length===1){
     e.preventDefault();listRows.get(activeList[0].id)?.click()
   }
  };
 box.replaceChildren(find);
 if(left==='boards'){
  const g=dropdown([['','全部功能'],['translation',groups.translation],['custom',groups.custom],['providers',groups.providers],['components',groups.components],...Object.entries(groups).filter(([k])=>!['translation','custom','providers','components'].includes(k))],search.group,v=>{search.group=v;search.type='';search.boards='';search.changed=false;renderSidebar()});
  const t=dropdown([['','全部类型'],...Object.entries(kinds)],search.type,v=>{search.type=v;renderList(false)});
  g.id='groupFilter';t.id='typeFilter';g.setAttribute('aria-label','功能分类');t.setAttribute('aria-label','界面类型');
  const changed=B('已修改',()=>{search.changed=!search.changed;renderSidebar()},search.changed?'on':'');
   changed.id='changedOnly';changed.setAttribute('aria-pressed',String(search.changed));
   box.append(pair(g,t),pair(changed,B('重置筛选',()=>{Object.assign(search,{group:'',type:'',boards:'',changed:false});renderSidebar()})))
 }else if(left==='library'){
  box.append(pair(...[['icons','图标'],['images','图片']].map(([k,v])=>B(v,()=>{search.library='';search.asset=k;renderSidebar()},search.asset===k?'on':''))));
  if(search.asset==='images')box.append(B('选择本地图片',()=>pickPhoto('replace'),'solid'));
  box.append(E('small','',search.asset==='icons'?'选中图标时替换，否则加入新图层。':'选中图片时替换，否则加入新图层。'))
 }else box.append(pair(B('上一层',()=>chooseLayer(layerMap.get(selected)?.parent)),B('清除选择',()=>chooseLayer(''))));
 renderList(true)
}
function directBoard(query){
 const value=query.trim().replace(/^#/,''),byNumber=/^\d+$/.test(value)&&boards[Number(value)-1];
 if(byNumber)return byNumber;
 if(!value.includes('--'))return;
 return lookup(value)||boardKey(value)
}
function availableList(){
 const exact=directBoard(search.boards);
 if(exact){
  const r=getRecord(exact.id);
  if(!r||(search.type&&r.type!==search.type)||(search.group&&r.group!==search.group))return [];
  return search.changed&&!r.custom&&!editedCanvas(exact)?[]:[r]
 }
 const query=search.boards.trim().toLowerCase().split(/\s+/).filter(Boolean);
 return records().filter(r=>{
  if(search.group&&search.group!==r.group||search.type&&search.type!==r.type||search.changed&&!matchEdited(r))return false;
  if(!query.length)return true;
  let str=r.custom?null:directoryText.get(r);
  if(!str){
   str=[r.title,r.id,r.origin,r.route,...r.parts,groups[r.group],kinds[r.type]].join(' ').toLowerCase();
   if(!r.custom)directoryText.set(r,str)
  }
  return query.every(t=>str.includes(t))
 })
}
// Build just the region around the requested entry. The ordered data stays
// complete, including off-screen entries used by search and next/previous.
const directoryBatch=48;
let directoryObserver;
function directoryWindow(list,fragment,active,startAt){
 const rows=activeList,direct=directBoard(search.boards);
 const pos=startAt??(active?rows.indexOf(entry):-1);
 let lo=Math.max(0,Math.min(pos-Math.floor(directoryBatch/2),rows.length-directoryBatch));
 let hi=Math.min(rows.length,lo+directoryBatch);
 function addRange(root,first,last){
  for(let i=first;i<last;i++){
   const row=directoryButton(rows[i],direct);
   row.dataset.index=i;
   row.setAttribute('aria-description','第 '+(i+1)+' 项，共 '+rows.length+' 项');
   listRows.set(rows[i].id,row);root.append(row)
  }
 }
 function edge(root,before){
  const rest=before?lo:rows.length-hi;
  if(!rest)return;
  const label=before?'加载前面的条目':'加载后面的条目';
  const button=B(label+' · '+rest,()=>extend(button,before,true),'directoryMore');
  button.dataset.edge=before?'before':'after';
  root.append(button);directoryObserver?.observe(button);return button
 }
 function extend(button,before,manual){
  if(left!=='boards'||activeList!==rows||button.parentNode!==list)return;
  const first=before?Math.max(0,lo-directoryBatch):hi;
  const last=before?lo:Math.min(rows.length,hi+directoryBatch);
  const chunk=document.createDocumentFragment();
  // Keep the row beside the loading edge stationary, including when
  // pruning earlier variable-height rows. Do not retain detached buttons.
  const anchor=before?button.nextElementSibling:button.previousElementSibling;
  const y=anchor.getBoundingClientRect().top;
  directoryObserver?.unobserve(button);
  if(before){lo=first;edge(chunk,true)}
  addRange(chunk,first,last);
  if(!before){hi=last;edge(chunk,false)}
  button.replaceWith(chunk);
  const limit=Math.max(3*directoryBatch,2*Math.ceil((list.clientHeight+720)/47)+directoryBatch);
  if(hi-lo>limit){
   const removed=hi-lo-limit,cut=before?hi-removed:lo;
   const previous=list.querySelector(before?'[data-edge="after"]':'[data-edge="before"]');
   let lostFocus=previous===document.activeElement;
   if(previous){directoryObserver?.unobserve(previous);previous.remove()}
   for(let i=cut;i<cut+removed;i++){
    const id=rows[i].id,row=listRows.get(id);
    if(row===document.activeElement)lostFocus=true;
    row.remove();listRows.delete(id)
   }
   if(before)hi-=removed;else lo+=removed;
   const replacement=edge(chunk,!before);
   if(before)list.append(chunk);else list.prepend(chunk);
   if(lostFocus&&!manual)replacement.focus({preventScroll:true})
  }
  list.scrollTop+=anchor.getBoundingClientRect().top-y;
  if(manual){
   const next=listRows.get(rows[before?last-1:first].id);
   next.focus({preventScroll:true});next.scrollIntoView({block:'nearest'})
  }
 }
 if(rows.length>directoryBatch&&typeof IntersectionObserver==='function'){
  directoryObserver=new IntersectionObserver(changes=>{
   for(const {target,isIntersecting} of changes){
    if(isIntersecting&&target!==document.activeElement&&list.clientHeight)
     extend(target,target.dataset.edge==='before',false)
   }
  },{root:list,rootMargin:'360px 0px'})
 }
 edge(fragment,true);addRange(fragment,lo,hi);edge(fragment,false)
}
// Keep the sorted catalogue independent of the visible page. Reading an
// offline image value materializes its base64 payload, so index names only.
let assetBank,assetIcons,assetPhotos;
const assetPage={icons:{},images:{}};
function assetNames(isIcon,q){
 if(isIcon&&assetBank!==icons){
   const names=[];
   for(const [family,bank] of [['ri',icons.ri],['mi',icons.mi]]){
     for(const id of Object.keys(bank))names.push(family+':'+id);
   }
   const order=new Intl.Collator('en');
   assetIcons=names.sort((a,b)=>order.compare(a.slice(3),b.slice(3)));
   assetBank=icons;
 }
 if(!isIcon)assetPhotos??=Object.keys(lib.assets).filter(k=>/\.(?:jpg|webp)$/i.test(k));
 const names=isIcon?assetIcons:[...new Set([...Object.keys(project.images),...assetPhotos])];
 return q?names.filter(k=>k.toLowerCase().includes(q)):names;
}
function renderAssets(list,fragment,q){
 const isIcon=search.asset==='icons',names=assetNames(isIcon,q);
 const size=isIcon?120:40,pages=Math.ceil(names.length/size);
 if(!pages)return 0;
 const grid=E('div',isIcon?'icons':'media'),nav=E('nav','assetPages');
 const position=assetPage[search.asset];
 const page=E('input'),total=E('span','', '/ '+pages);
 let index=1;
 const back=B('上一页',()=>show(index-1)),next=B('下一页',()=>show(index+1));
 nav.setAttribute('aria-label','素材翻页');
 page.type='text';page.inputMode='numeric';page.autocomplete='off';
 page.setAttribute('aria-label','素材页码，共 '+pages+' 页');
 total.setAttribute('role','status');
 page.onfocus=()=>page.select();
 page.onkeydown=e=>{
   if(e.isComposing||e.key!=='Enter')return;
   e.preventDefault();jump();page.select();
 };
 const jump=()=>show(/^\d+$/.test(page.value.trim())?Number(page.value):index);
 page.onchange=jump;
 nav.append(back,page,total,next);
 if(pages>1)fragment.append(nav);
 fragment.append(grid);
 function show(request){
   index=Math.max(1,Math.min(pages,request));
   position.query=q;position.index=index;
   page.value=String(index);
   total.setAttribute('aria-label','第 '+index+' 页，共 '+pages+' 页');
   const atEdge=(index===1&&document.activeElement===back)||(index===pages&&document.activeElement===next);
   back.disabled=index===1;next.disabled=index===pages;
   if(atEdge)page.focus({preventScroll:true});
   sidebarThumbs.reset();
   const batch=document.createDocumentFragment();
   for(const k of names.slice((index-1)*size,index*size)){
     const b=B('',()=>{
       if(compare)return;
       const node=layerMap.get(selected)?.el;
       if(node?.tagName===(isIcon?'I':'IMG')){
         editLayer(p=>{p[isIcon?'icon':'src']=k},isIcon?'更换图标':'替换图片');mobileOff();
       }else insert(isIcon?'icon':'image',k);
     });
     b.title=k;b.setAttribute('aria-label',k);
     if(isIcon)b.append(glyph(k));
     else{
       const img=E('img');img.alt='';
       sidebarThumbs.add(img,()=>project.images[k]||lib.assets[k]);
       b.append(img,document.createTextNode(k.replace(/\.(?:jpg|webp)$/i,'')));
     }
     batch.append(b);
   }
   grid.replaceChildren(batch);list.scrollTop=0;
 }
 // Keep navigation inside the library so arrows never nudge a selected
 // canvas layer while browsing assets. Read grid geometry only on keydown.
 grid.onkeydown=e=>{
   if(e.ctrlKey||e.metaKey||e.altKey||e.isComposing)return;
   const key=e.key;
   if(!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown','PageUp','PageDown','Home','End'].includes(key))return;
   const cell=e.target.closest('button'),cells=grid.children;
   if(!cell)return;
   e.preventDefault();
   const i=Array.prototype.indexOf.call(cells,cell);
   const cols=getComputedStyle(grid).gridTemplateColumns.split(' ').length;
   let target=i;
   if(key==='Home')target=0;
   else if(key==='End')target=cells.length-1;
   else if(key==='PageUp'||key==='PageDown')show(index+(key==='PageUp'?-1:1));
   else target+=({ArrowLeft:-1,ArrowRight:1,ArrowUp:-cols,ArrowDown:cols})[key];
   cells[Math.max(0,Math.min(target,cells.length-1))].focus();
 };
 show(position.query===q?position.index:1);return names.length;
}
function focusDirectory(index){
 const item=activeList[Math.max(0,Math.min(index,activeList.length-1))];
 if(!item)return;
 const list=$('list');
 if(!listRows.has(item.id)){
  directoryObserver?.disconnect();directoryObserver=undefined;
  const fragment=document.createDocumentFragment();
  listRows.clear();directoryWindow(list,fragment,false,activeList.indexOf(item));
  list.replaceChildren(fragment)
 }
 const row=listRows.get(item.id);
 row.focus({preventScroll:true});row.scrollIntoView({block:'nearest'})
}
function moveDirectory(e){
 if(left!=='boards'||e.defaultPrevented||e.ctrlKey||e.metaKey||e.altKey||e.isComposing)return;
 const button=e.target.closest('button[data-index]');
 if(!button)return;
 const index=Number(button.dataset.index);
 const step=Math.max(1,Math.floor($('list').clientHeight/Math.max(1,button.offsetHeight))-1);
 const target={ArrowUp:index-1,ArrowDown:index+1,PageUp:index-step,PageDown:index+step,Home:0,End:activeList.length-1}[e.key];
 if(!Number.isInteger(target))return;
 e.preventDefault();focusDirectory(target)
}
function renderList(active){
 directoryObserver?.disconnect();directoryObserver=undefined;
 sidebarThumbs.reset();
 const list=$('list'),fragment=document.createDocumentFragment();listRows.clear();
 directoryCache=left==='boards'?directorySignature():'';
 const q=search[left].trim().toLowerCase();
 let count=0;
 if(left==='boards'){
  activeList=availableList();count=activeList.length;
  directoryWindow(list,fragment,active)
 }else if(left==='layers'){
  for(const o of viewNodes){
   const name=labelNode(o.el),label=shortLabel(o.el);
   if(q&&!(name+label+o.el.className).toLowerCase().includes(q))continue;
   const b=B('',()=>{chooseLayer(o.id,true);if(innerWidth<921)mobile('right')},'layer'+(selected===o.id?' on':'')+(patch(o.id).hidden?' dim':'')+(boardData().layers?.[o.id]?' changed':''));
   b.style.paddingLeft=Math.min(8+o.depth*9,83)+'px';b.title=name+' '+label+' · '+o.el.className;
   b.append(E('i','',patch(o.id).hidden?'◌':o.el.tagName==='IMG'?'▧':o.el.tagName==='I'?'☆':ownText(o.el).length?'T':'◇'),E('span','',name+(label?'　'+label:'')));
   b.onpointerenter=()=>boxAt($('highlight'),o.el);b.onpointerleave=hideHighlight;
   listRows.set(o.id,b);fragment.append(b);count++
  }
 }else count=renderAssets(list,fragment,q);
 if(!count){fragment.append(E('div','empty','没有匹配项，试试其他筛选。'));if(left==='boards'&&(search.group||search.type||search.changed))fragment.append(B('在全部界面中搜索',()=>{Object.assign(search,{group:'',type:'',changed:false});renderSidebar()},'solid wide'))}
 list.classList.toggle('directory',left==='boards');
 list.replaceChildren(fragment);$('summary').textContent=count.toLocaleString('zh-CN')+(left==='boards'?' 个条目':left==='layers'?' 个图层':' 个素材');
 const sel=listRows.get(left==='boards'?entry.id:selected);
 if(sel&&active)sel.scrollIntoView({block:'nearest'});else list.scrollTop=0;
}
function navigate(delta){
 const a=left==='boards'&&directoryCache===directorySignature()?activeList:availableList(),i=a.indexOf(entry);
 if(!a.length)return;
 const r=a[i<0?(delta>0?0:a.length-1):(i+delta+a.length)%a.length];
 const exact=directBoard(search.boards);
 go(directoryTarget(r,exact))
}
function linkedBoard(){
 try{return lookup(decodeURIComponent(location.hash.slice(1)))}catch{return undefined}
}
function bind(){
 for(const [id,side] of Object.entries({mobileList:'left',mobileLayers:'left',mobileEdit:'right',mobileSkin:'right',auditNotes:'left'})){
  $(id).setAttribute('aria-controls',side);
  if(id!=='auditNotes')$(id).setAttribute('aria-expanded','false')
 }
 matchMedia('(max-width:920px)').addEventListener('change',()=>mobileOff());
 $('list').addEventListener('keydown',moveDirectory);
 bindReview();bindPreview();$('proofView').onclick=()=>openRuntime();$('traceOpen').onclick=()=>showOriginal();
 for(const b of qa('[data-left]'))b.onclick=()=>showLeft(b.dataset.left);
 for(const b of qa('[data-right]'))b.onclick=()=>{right=b.dataset.right;renderRight()};
 $('device').onchange=e=>go(selectSpec(entry,e.target.value,current.stage));
 $('state').onchange=e=>go(selectSpec(entry,current.profile,e.target.value));
 $('themeMode').onchange=e=>{theme=e.target.value;changeSetting('theme',theme==='default'?undefined:theme,'改变主题')};
 $('prev').onclick=()=>navigate(-1);$('next').onclick=()=>navigate(1);
 $('clone').onclick=()=>createBoard(true);$('new').onclick=()=>createBoard(false);
 $('up').onclick=()=>chooseLayer(layerMap.get(selected)?.parent);$('hide').onclick=removeOrHide;
 $('restore').onclick=()=>{selectedPseudo='';writeLayer({},'还原图层')};
 $('output').onclick=exportMenu;$('save').onclick=saveProject;$('open').onclick=()=>$('upload').click();$('help').onclick=usage;
 $('insert').onclick=insertMenu;
 $('undo').onclick=()=>stepUndo();$('redo').onclick=()=>stepUndo(true);
 $('compare').onclick=()=>{compare=!compare;if(compare)selected='';theme=compare?'default':themeForKey();viewSelect();render({full:true})};
 let backToPair=false;
 $('viewOnly').onclick=()=>{if(!present){backToPair=auditActive;if(auditActive)toggleReview(false)}if(!present&&compare)$('compare').click();trail=[];demoRoom={translationTheme:theme};previewBase="";followAt='';followSession=null;resetBrowse();multiStates.clear();findSessions.clear();optionSessions.clear();vaultSessions.clear();peerSessions.clear();archiveSessions.clear();pastSessions.clear();importSessions.clear();dmSessions.clear();plSessions.clear();arReset63();tvDropSeek63();archiveDemo.clear();pendingArchive=null;pendingReplaySite=null;nextBaiduPreview=false;nextYouTubeCard=null;stationSessions.clear();lookupSessions.clear();lookupTarget=null;prefSessions.clear();prefSearchRequested=false;utilitySessions.clear();tvDrafts.clear();sceneSessions.clear();clearTimeout(bootTimer);present=!present;mobileOff();selected='';document.body.classList.toggle('present',present);render({full:true});if(!present&&backToPair){backToPair=false;toggleReview(true)}};
 $('close').onclick=closeModal;
 $('upload').onchange=e=>{importProject(e.target.files[0]);e.target.value=''};
 $('replace').onchange=e=>{usePhoto(e.target.files[0]);e.target.value=''};
 $('fit').onclick=()=>{zoom=0;fitBoard()};
 function adjust(v,pointer){
  const view=$('viewport'),box=view.getBoundingClientRect(),paper=$('hit');
  const x=pointer?.clientX??(box.left+view.clientWidth/2);
  const y=pointer?.clientY??(box.top+view.clientHeight/2);
  const before=paper.getBoundingClientRect(),scale=zoomValue;
  zoom=Math.max(.01,Math.min(4,scale*v));fitBoard();
  const after=paper.getBoundingClientRect(),ratio=zoomValue/scale;
  view.scrollLeft+=after.left+(x-before.left)*ratio-x;
  view.scrollTop+=after.top+(y-before.top)*ratio-y
 }
 $('less').onclick=()=>adjust(.8);$('more').onclick=()=>adjust(1.25);
 $('viewport').onwheel=e=>{if(e.metaKey||e.ctrlKey){e.preventDefault();adjust(e.deltaY<0?1.1:.9,e)}};
 $('hit').onclick=e=>{
  if(e.pointerType==='touch'&&$('viewport').classList.contains('scrollCanvas'))chooseLayer(targetAt(e))
 };
 $('hit').onpointerdown=dragStart;$('selectBox').onpointerdown=dragStart;
 for(const n of [$('hit'),$('selectBox')]){n.onpointermove=dragMove;n.onpointerup=dragEnd;n.onpointercancel=dragEnd}
 $('hit').onpointerleave=hideHighlight;
 $('hit').ondblclick=()=>{mobile('right');const x=document.querySelector('.contentText');if(x){x.focus();x.select()}};
 $('mobileList').onclick=e=>{showLeft('boards');mobile('left',e.currentTarget)};
 $('mobileLayers').onclick=e=>{showLeft('layers');mobile('left',e.currentTarget)};
 $('mobileSkin').onclick=e=>{right='tokens';renderRight();mobile('right',e.currentTarget)};
 $('mobileEdit').onclick=e=>{right='props';renderRight();mobile('right',e.currentTarget)};
 const translationDialog=$('translationStudio');
 const sheetUrls=new Map();
 function releaseSheetUrls(){
   for(const url of sheetUrls.values())URL.revokeObjectURL(url);
   sheetUrls.clear();
 }
 function openTranslations(index){
   closeModal();
   const frame=translationDialog.querySelector('iframe');
   const book=lib.translation;
   releaseSheetUrls();
   frame.onload=()=>{
     if(!translationDialog.open)return;
     const viewer=frame.contentWindow;
     viewer.studioReview={
       sheets:book.sheets, spec:book.spec, profiles:lib.catalog.profiles, photos:lib.assets,
       sheetUrl:i=>{
         if(!sheetUrls.has(i))sheetUrls.set(i,URL.createObjectURL(fromData(book.images[i])));
         return sheetUrls.get(i);
       },
       close:()=>translationDialog.close(),
       edit:i=>{
         translationDialog.close();if(auditActive)toggleReview(false);
         Object.assign(search,{group:'translation',type:'',boards:'',changed:false});left='boards';
         go(variants(known.get('translation.original'))[i]);mobileOff();
       },
       note:i=>project.notes['translation.'+i]||'',
       update:(i,value)=>commit([[['notes','translation.'+i],value||undefined]],'编辑翻译设计批注',true)
     };
     viewer.selectSheet(index);
   };
   // The viewer asks for the selected sheet after the bridge is ready.
   frame.srcdoc=book.html.replace('<html ', '<html data-studio-embed ');
   translationDialog.showModal();
 }
 translationDialog.onclose=()=>{
   if(translationDialog.open)return;
   releaseSheetUrls();
   const frame=translationDialog.querySelector('iframe');
   frame.onload=null;frame.removeAttribute('srcdoc');
   if(right==='history')renderRight();
 };
 $('translationOpen').onclick=openTranslationBoards;
 translationDialog.openSheet=openTranslations;
 $('mobileFiles').onclick=()=>{mobileOff();modal('项目文件',
  E('p','quiet',project.label+' · '+$('saveState').textContent),
  B('代码与覆盖',()=>showOriginal(),'menuItem'),
  B('复制当前画布',()=>{closeModal();createBoard(true)},'menuItem'),
  B('项目修改记录',()=>{closeModal();right='history';renderRight();mobile('right')},'menuItem'),
  B('实时字幕与翻译',()=>{closeModal();openTranslationBoards();mobile('left')},'menuItem'),B('保存项目 JSON',saveProject,'menuItem'),B('导入项目 JSON',()=>{closeModal();$('upload').click()},'menuItem'),B('导出与保存',exportMenu,'menuItem'),B('操作说明',usage,'menuItem'))};
 $('center').addEventListener('pointerdown',e=>{
   if(!document.body.matches('.leftOpen,.rightOpen'))return;
   mobileOff();e.preventDefault();e.stopPropagation();
   // A pointerdown on the uncovered edge must not also activate a tool.
   const swallow=event=>{event.preventDefault();event.stopImmediatePropagation()};
   $('center').addEventListener('click',swallow,{capture:true,once:true});
   window.addEventListener('pointerdown',()=>$('center').removeEventListener('click',swallow,true),{capture:true,once:true})
  },true);
 window.addEventListener('keydown',e=>{
  if(document.querySelector('dialog[open]')||e.defaultPrevented||e.isComposing)return;
  const key=e.key.toLowerCase(),mod=e.metaKey||e.ctrlKey;
  if(mod&&key==='s'){e.preventDefault();saveProject();return}
  if(e.key==='Escape'&&document.body.matches('.leftOpen,.rightOpen')){
   e.preventDefault();mobileOff();return
  }
  if(e.key==='Escape'){if(present&&collapseSoftKeys())return;if(present&&trail.length){return backPreview()}if(auditActive&&!document.body.matches('.leftOpen,.rightOpen')&&!selected){toggleReview(false);return}mobileOff();if(present)$('viewOnly').click();else if(compare)$('compare').click();else chooseLayer('');return}
  if(/INPUT|TEXTAREA|SELECT/.test(e.target.tagName)||e.target.isContentEditable||compare||present)return;
  if(mod&&(key==='z'||key==='y')){e.preventDefault();stepUndo(key==='y'||e.shiftKey);return}
  if(mod||e.altKey)return;
  if($('left').contains(e.target)||$('right').contains(e.target))return;
  if(key==='delete'||key==='backspace'){e.preventDefault();removeOrHide();return}
  if(key.startsWith('arrow')&&selected&&selected!=='root'){
   e.preventDefault();const factor=e.shiftKey?10:1;let dx=key==='arrowleft'?-1:key==='arrowright'?1:0,dy=key==='arrowup'?-1:key==='arrowdown'?1:0;offsetXY((patch().x||0)+dx*factor,(patch().y||0)+dy*factor,true)
  }else if(!selected&&(key==='arrowleft'||key==='arrowright')){e.preventDefault();auditActive?stepReview(key==='arrowleft'?-1:1):navigate(key==='arrowleft'?-1:1)}
 });
 window.addEventListener('hashchange',()=>{const b=linkedBoard();if(b)go(b);else say('未找到链接对应的画布，已保留当前画面。')});
 window.addEventListener('pagehide',()=>{if(dirty)persist()});
 document.addEventListener('visibilitychange',()=>{if(document.hidden&&dirty)persist()});
 window.addEventListener('beforeunload',e=>{if(dirty&&version!==exportedVersion){e.preventDefault();e.returnValue=true}});
 resizeObs=new ResizeObserver(fitBoard);resizeObs.observe($('viewport'))
}
async function start(){
 let restored;
 try{const cached=await storeOpen();if(cached)restored=validate(cached)}catch(err){saveBlocked=true;console.warn('当前存储不可读',err.message)}
 if(!restored&&seed)restored=validate(seed);
 if(restored)project=restored.project;
 initFrame();bind();
 const query=new URLSearchParams(location.search);
 const trLink=query.get('translation')==='lab';
 const linked=linkedBoard(),unknownLink=location.hash&&!linked;
 const redirect=translationBoards.byScene.get(query.get('scene'));
 const client=allProfiles.includes(query.get('client'))?query.get('client'):'androidDark';
 const place=trLink&&!translationBoards.info(linked||{})?
   selectSpec(known.get(redirect?.id||'translation.live'),client,redirect?.stage):
   linked||lookup(recover())||lookup(restored?.where)||lookup('route.LivePlay--androidDark');
 if(translationBoards.info(place))search.group=getRecord(place.id).custom?'custom':'translation';
 await go(place,{replace:true});
 if(unknownLink&&!trLink)say('画布链接无效，已打开最近使用的画布。');
  if(trLink&&!linked&&['light','dark','oled'].includes(query.get('theme'))){
   theme=query.get('theme');viewSelect();render()
 }
 if(lib.audit&&(!lib.audit.sourceOnly||query.has('review'))&&query.get('edit')!=='1'&&query.get('review')!=='0'&&(evidence().image||currentReview().photo||query.has('review'))){
  toggleReview(true);
  if($('refPic').hasAttribute('src'))await $('refPic').decode().catch(()=>{});
  fitBoard()
 }
 status(saveBlocked?'本机数据读取失败':db?restored?'已恢复本机项目':'本机自动保存':'请手动导出项目',!db||saveBlocked);
 if(saveBlocked)say('本机项目读取失败，已暂停自动写入。请将新修改另存为 JSON。');
 $('loading').hidden=true;
 window.studioReady=true;
 if(query.get('runtime')==='1')openRuntime()
 else if(lib.audit?.sourceOnly)say('源码工作区 · 交付稿已核对 '+lib.audit.delivery.reviewed+' 张。导入本机证据可查看原图和运行图。')
}
start().catch(err=>{console.error(err);$('loading').textContent='载入遇到问题 · '+err.message})
