let photoAction='replace';
function download(data,name,type='application/octet-stream'){
 const url=URL.createObjectURL(data instanceof Blob?data:new Blob([data],{type})),a=E('a');a.download=name;a.href=url;document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000)
}
const cleanName=s=>s.replace(/[\\/:*?"<>|]+/g,'_').slice(0,84);
function saveProject(){
 closeModal();download(JSON.stringify({project,where:current.key,format},null,2),cleanName(project.label)+'-设计项目.json','application/json');exportedVersion=version;say('已请求下载项目文件，请保留下载的 JSON。')
}
function saveHTML(){
 closeModal();
 const copy={...project,project:uid()};const data=JSON.stringify({project:copy,where:current.key}).replaceAll('<','\\u003c');
 const {head,tail,payload,media}=offlineShell;
 const begin='<script id="seed" type="application/json">', i=head.indexOf(begin)+begin.length, end=head.indexOf('<'+'/script>',i);
 if(i<begin.length||end<i)throw Error('找不到项目区块');
 const parts=[head.slice(0,i),data,head.slice(end),'<script id="atlasData" type="application/json">'];
 for(const child of payload.childNodes)parts.push(child.textContent);
 parts.push('<'+'/script>');
 if(media){
   parts.push('<div id="atlasMedia" hidden>');
   for(const block of media.children){
     parts.push('<script type="application/octet-stream">',block.textContent,'<'+'/script>');
   }
   parts.push('</div>');
 }
 parts.push(tail);
 download(new Blob(parts,{type:'text/html;charset=utf-8'}),cleanName(project.label)+'-离线编辑版.html');exportedVersion=version;say('已请求下载独立 HTML，请保留下载的文件。')
}
function materializeCss(){return mainCSS(frameCSS,lib.assets)+'\n'+tokenSheet.textContent+'\n'+patchSheet.textContent}
function svgText(){
 const {w,h}=vSize(),root=iframeDoc.querySelector('#app'),node=root.cloneNode(true);
 for(const el of node.querySelectorAll('img')){
  const key=el.dataset.media;if(key)el.src=project.images[key]||lib.assets[key]||lib.assets['fly_2.jpg'];el.removeAttribute('draggable')
 }
 const old=qa('*',root),fresh=qa('*',node);
 old.forEach((n,i)=>{if(n.scrollTop>0&&fresh[i]){const v=fresh[i].firstElementChild;if(v){const margin=parseFloat(frame.getComputedStyle(n.firstElementChild).marginTop)||0;v.style.setProperty('margin-top',margin-n.scrollTop+'px','important')}}});
 const holder=E('div',iframeDoc.body.className);holder.style.cssText='margin:0;width:'+w+'px;height:'+h+'px;overflow:hidden';
 const st=E('style');st.textContent=materializeCss().replace(/(^|[\s,}])body(?=[:\s.,{])/gm,'$1.artRoot').replaceAll('html,','.artDoc,');
 holder.classList.add('artRoot');holder.append(st,node);
 return '<svg xmlns="http://www.w3.org/2000/svg" width="'+w+'" height="'+h+'" viewBox="0 0 '+w+' '+h+'"><foreignObject width="100%" height="100%">'+new XMLSerializer().serializeToString(holder)+'</foreignObject></svg>'
}
async function exportPicture(mode='png'){
 if(busy)return;
 busy=true;closeModal();say('正在生成原尺寸设计图…');
 try{
  const original=current.key,sequence=latestRender;
   await iframeDoc.fonts.ready;
   if(original!==current.key||sequence!==latestRender){say('画布已变化，请重新导出。');return}
  const name=cleanName(entry.title+'-'+current.profile+'-'+current.stage);
  const svg=svgText();
  if(mode==='svg'){download(svg,name+'.svg','image/svg+xml;charset=utf-8');say('已导出 SVG，内含完整字体和图片。');return}
  const url=await new Promise((ok,no)=>{const r=new FileReader();r.onload=()=>ok(r.result);r.onerror=no;r.readAsDataURL(new Blob([svg],{type:'image/svg+xml;charset=utf-8'}))});
  const img=new Image();img.src=url;await img.decode();
  const c=E('canvas');c.width=img.naturalWidth;c.height=img.naturalHeight;const ctx=c.getContext('2d');
  ctx.drawImage(img,0,0,c.width,c.height);
  const blob=await new Promise(ok=>c.toBlob(ok,'image/png'));if(!blob)throw new Error('图像为空');
  download(blob,name+'.png');say('已导出 '+c.width+' × '+c.height+' PNG')
 }catch(err){say('此浏览器无法生成 PNG，可改用浏览器版 SVG。');console.error(err)}
 finally{busy=false}
}
// A portable index of the current built-in catalogue, separate from both the
// historical CSV and the private project (notes, uploaded photos, local drafts).
function exportIndex(){
 const links=[],ids=new Map();
 function link(path,line,label){
   const key=JSON.stringify([path,line,label]);
   if(!ids.has(key)){ids.set(key,links.length);links.push({path,line,label})}
   return ids.get(key)
 }
 const clients=new Map();
 const catalog=boards.map((b,i)=>{
   const tr=translationBoards.info(b),rec=known.get(b.id);
   if(!tr&&!clients.has(b.id)){
     clients.set(b.id,[...new Set(clientLocations(b).flatMap(group=>
       group.locations.map(([label,path,line])=>link(path,line,label))))])
   }
   const code=tr?translationBoards.refs(b).map(row=>link(...row)):clients.get(b.id);
   return {number:i+1,key:b.key,entry:rec.title,group:groups[rec.group],profile:b.profile,
     stage:b.stage,state:boardLabel(b),reference:tr?tr.sheet.file:reviewLib.catalog[b.key].image,
     code,validReview:!!verification.notes[b.key]?.active,componentRecord:!!verification.notes[b.key]?.test,
     evidence:lib.runtime?.evidence?.[b.key]||null}
 });
 const index={format:'purelive-studio/index-1',baseline:lib.catalog.revision,links,catalog};
 closeModal();download(JSON.stringify(index),'PureLive-Studio-'+catalog.length+'-index.json','application/json')
}
function exportMenu(){
 const row=(a,b,fn)=>{const x=B('',fn,'menuItem');x.append(E('strong','',a),E('small','',b));return x};
 modal('导出与保存',row('可编辑网页 · HTML','包含画布、当前素材和修改。Flutter 运行图需另存，跨设备请同时保存项目 JSON。',saveHTML),row('项目数据 · JSON','只保存各项修改与自选图片，可导入更新后的编辑器。',saveProject),row('画布与源码索引 · JSON',boards.length+' 张内置画布，含编号、状态、参照和源码位置，不包含个人批注。',exportIndex),row('当前画面 · PNG','以画布实际尺寸输出，不包含编辑选框。',()=>exportPicture('png')),row('当前画面 · SVG','用于浏览器查看，使用内嵌的 HTML 图层、图片与字体。',()=>exportPicture('svg')),row('全局设计变量 · JSON','导出浅色、深色及共享组件样式。',()=>{closeModal();download(JSON.stringify({light:{...defaultThemes.light,...project.tokens.light},dark:{...defaultThemes.dark,...project.tokens.dark},components:project.components},null,2),'PureLive-tokens.json','application/json')}))
}
function validate(data){
 const p=data?.project;
 if(p?.format!==format||typeof p.label!=='string'||typeof p.project!=='string'||!p.project)throw Error('请选择从 PureLive Studio 导出的项目 JSON');
 for(const k of ['canvas','tokens','components','copies','notes','images'])if(!p[k]||typeof p[k]!=='object'||Array.isArray(p[k]))throw Error('缺少项目字段 '+k);
 function inspect(o,depth=0){if(depth>18)throw Error('项目数据层级过深');if(o&&typeof o==='object')for(const k of Object.keys(o)){
   if(['__proto__','prototype','constructor'].includes(k)||k.includes('\x00'))throw Error('无效字段');inspect(o[k],depth+1)
 }}
 inspect(p);
 const dict=x=>!!x&&typeof x==='object'&&!Array.isArray(x);
 if(Object.values(p.notes).some(x=>typeof x!=='string'))throw Error('批注应为文字');
 for(const mode of ['light','dark']){
   p.tokens[mode]??={};
   if(!dict(p.tokens[mode]))throw Error('主题颜色格式错误');
 }
 for(const style of Object.values(p.components)){
   if(!dict(style)||Object.entries(style).some(([k,v])=>!valOK(k,v)))throw Error('共享样式格式错误')
 }
 p.reviews??={};
 if(typeof p.reviews!=='object'||Array.isArray(p.reviews))throw Error('对照资料格式错误');
 const validRevision=v=>v===undefined||typeof v==='string'&&v.length>0&&v.length<=128;
 if(!validRevision(p.styleRevision))throw Error('共享样式版本格式错误');
 for(const r of Object.values(p.reviews)){
  if(!validRevision(r?.styleRevision))throw Error('审阅样式版本格式错误');
  if(!dict(r)||(r.photo&&!Object.hasOwn(p.images,r.photo))||(r.status&&!['未标记','需改进','待真机','已复核'].includes(r.status))||r.ref&&typeof r.ref!=='string')throw Error('无效的对照记录');
 }
 for(const [k,v] of Object.entries(p.images))if(!/^image_[\w-]+$/.test(k)||typeof v!=='string'||!/^data:image\/(png|webp|jpeg);base64,[a-zA-Z0-9+/=]+$/.test(v))throw Error('图片内容无效');
 for(const [id,c] of Object.entries(p.copies)){
  // Older copies of a blank page pointed to another custom ID, sometimes
  // already deleted. Their independent layers are stored under their own key.
  if(dict(c)&&c.special==='blank'&&typeof c.base==='string'&&/^custom\.[\w-]+$/.test(c.base))c.base='';
  if(!dict(c)||!dict(c.spec)||id!==c.id||!/^custom\.[\w-]+$/.test(id)||c.spec?.id!==id||typeof c.title!=='string'||!Object.hasOwn(profiles,c.spec.profile)||c.custom!==true||c.base&&!known.has(c.base)||c.spec.key!==id+'--'+c.spec.profile||!Object.hasOwn(stateName,c.spec.stage)||![c.w,c.h].every(v=>v>=240&&v<=4096))throw Error('自建画布格式不符');
   if(!Array.isArray(c.parts))c.parts=[];
   c.group=c.type='custom';
   if(c.base)c.special=known.get(c.base).special;else c.special='blank';
 }
 for(const o of Object.values(p.canvas)){
  if(!dict(o)||o.theme!=null&&!['default','dark','light','oled'].includes(o.theme)||o.w!=null&&(!Number.isInteger(o.w)||o.w>4096||o.w<240)||o.h!=null&&(!Number.isInteger(o.h)||o.h>4096||o.h<240))throw Error('画布尺寸不符');
  if(o.layers!=null&&!dict(o.layers)||o.added!=null&&!dict(o.added))throw Error('画布图层格式错误');
   for(const n of Object.values(o.added||{}))if(!dict(n)||!['text','box','image','icon'].includes(n.kind))throw Error('未知图层类型');
  for(const layer of [...Object.values(o.added||{}),...Object.values(o.layers||{})]){
   if(!dict(layer))throw Error('图层内容有误');
   if(layer.icon&&!(typeof layer.icon==='string'&&/^(mi|ri):[a-z0-9_-]+$/i.test(layer.icon)))throw Error('无效的图标名');
   if(layer.src&&!Object.hasOwn(lib.assets,layer.src)&&!Object.hasOwn(p.images,layer.src))throw Error('图片来源不在项目中');
   for(const styles of [layer.style,layer.before,layer.after]){
     if(styles!=null&&!dict(styles))throw Error('图层样式格式错误');
     for(const [k,v] of Object.entries(styles||{}))if(!valOK(k,v))throw Error('样式不兼容 · '+k)
   }
  }
 }
 return data
}
async function importProject(file){
 if(!file)return;
 try{
  if(file.size>150*1024*1024)throw Error('项目文件过大');
  const candidate=validate(JSON.parse(await file.text()));
  ask('载入项目','即将载入“'+candidate.project.label+'”。当前项目会被替换。需要保留时可先取消并另存。',async()=>{
   const previous=project,old=current,undo=historyUndo,redo=historyRedo,wasSelected=selected;
    const filters={...search},panel=left,oldCompare=compare;
    clearTimeout(saveTimer);
   try{
    project=candidate.project;directoryCache='';reviewKey='';compare=false;historyUndo=[];historyRedo=[];selected='';theme='default';left='boards';
    Object.assign(search,{boards:'',group:'',type:'',changed:false});
    await go(lookup(candidate.where)||lookup('route.Favorite--android'));pending();say('项目已载入。'+(project.revision!==lib.catalog.revision?'来源版本不同，请检查图层关联。':''))
   }catch{
     project=previous;directoryCache='';historyUndo=undo;historyRedo=redo;left=panel;compare=oldCompare;
     Object.assign(search,filters);go(old,{layer:wasSelected});if(dirty)persist();
     say('项目显示失败，已恢复原有数据与撤销记录。')
    }
  },'载入项目')
 }catch(e){say(e.message||'无法读取项目文件')}
}
function pickPhoto(action){photoAction=action;closeModal();$('replace').click()}
async function usePhoto(file){
 if(!file)return;
 try{
  if(!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>24*1024*1024)throw Error('请选择 24 MB 内的 PNG、JPEG 或 WebP 图片');
  const target=current.key,layer=selected,owner=project;
  const bitmap=await createImageBitmap(file);const s=Math.min(1,2400/Math.max(bitmap.width,bitmap.height));
  const canvas=E('canvas');canvas.width=Math.max(1,Math.round(bitmap.width*s));canvas.height=Math.max(1,Math.round(bitmap.height*s));canvas.getContext('2d').drawImage(bitmap,0,0,canvas.width,canvas.height);bitmap.close();
  const value=canvas.toDataURL('image/webp',.94);const key='image_'+uid();
  if(owner!==project||current.key!==target||layer!==selected||compare||present){say('目标画布已变化，请重新选择图片。');return}
  const apply=photoAction==='replace'&&layerMap.get(selected)?.el.tagName==='IMG';
  if(apply){
    commit([[['images',key],value],[['canvas',current.key,'layers',selected,'src'],key]],'替换图片');
    render()
  }else{
    insert('image',key,[[['images',key],value]])
  }
  if(left==='library')renderList();say('图片已嵌入当前项目。')
 }catch(e){say(e.message||'无法读取图片')}
}
function insertMenu(){
 const add=(t,fn)=>B(t,()=>{closeModal();fn()},'menuItem');
 modal('添加图层',add('T　文字',()=>insert('text')),add('▭　圆角矩形',()=>insert('box')),add('☆　图标',()=>{insert('icon');search.asset='icons';showLeft('library');mobile('left')}),add('▧　内置图片',()=>{insert('image');search.asset='images';showLeft('library');mobile('left')}),add('＋　从本机添加图片',()=>pickPhoto('add')))
}
function usage(){
 modal('PureLive Studio',tip('所有画布和示例素材都在当前 HTML 内，不访问直播平台。可通过复制画布选择另一种客户端试排。界面按原始设计清单定位。平台模板使用演示数据，不能证明真实服务端能力。'),
 tip('单击选择，双击改文字。Alt 点击选父层。选中后拖动或用方向键移动，Shift 加速。拖动四角缩放。按 Delete 隐藏原始元素或移除新增图层。隐藏后可在图层列表重新显示。'),
 tip('属性只影响当前画布。选中按钮等通用组件后可同步外观，全局样式影响所有使用对应变量的界面。支持图标库、图片、文字、装饰层与局部 CSS。'),
 tip('Ctrl Z 撤销，Ctrl Y 重做，Ctrl S 导出项目。同一浏览器同源的标签页共享自动保存。出现版本冲突时请先导出当前项目，再刷新查看已保存版本。换电脑、升级编辑器或清理浏览器前，请导出 JSON 或可编辑 HTML。自选图片会一起保存。'),
 tip('编辑器内有 '+entries.length+' 个条目，'+boards.length+' 个设计状态。翻译设计以六张原图为参照。支持在目录输入 #编号 或完整画布 ID 直达。点序号按设备和证据筛选。点“单图编辑”单独修改 Astra，点“双图对比”返回。点“分析”查源码、审阅结论和备注。旧图层路径如有变动，会显示待重新关联的数量。'),
 tip('预览提供直播间、画质、弹幕、部分菜单的本地演示。按 Esc 返回，无登录和业务请求。“隐藏修改”可查看本轮还未编辑时的效果。'),
 B('素材与许可',()=>modal('素材与许可',...Object.entries(lib.licenses).map(([file,v])=>E('pre','',file+'\n'+v))),'solid wide'),B('知道了',closeModal,'ok wide'))
}
