let photoAction='replace';
function download(data,name,type='application/octet-stream'){
 const url=URL.createObjectURL(data instanceof Blob?data:new Blob([data],{type})),a=E('a');a.download=name;a.href=url;document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000)
}
const cleanName=s=>s.replace(/[\\/:*?"<>|]+/g,'_').slice(0,84);
function saveProject(){
 closeModal();persist();download(JSON.stringify({project,where:current.key,format},null,2),cleanName(project.label)+'-设计项目.json','application/json');say('已导出项目文件，可在其他版本的编辑器里导入。')
}
function saveHTML(){
 closeModal();
 const copy={...project,project:uid()};const data=JSON.stringify({project:copy,where:current.key}).replaceAll('<','\\u003c');
 const begin='<script id="seed" type="application/json">', i=FILE_SOURCE.indexOf(begin)+begin.length, end=FILE_SOURCE.indexOf('<'+'/script>',i);
 if(i<begin.length||end<i)throw Error('找不到项目区块');
 download(new Blob([FILE_SOURCE.slice(0,i),data,FILE_SOURCE.slice(end)],{type:'text/html;charset=utf-8'}),cleanName(project.label)+'-离线编辑版.html');say('已导出含全部画布和修改的独立 HTML。')
}
function materializeCss(){return mainCSS(frameCSS,lib.assets)+'\n'+tokenSheet.textContent+'\n'+patchSheet.textContent}
function svgText(){
 const {w,h}=vSize(),root=iframeDoc.querySelector('#app'),node=root.cloneNode(true);
 for(const el of node.querySelectorAll('img')){
  const key=el.dataset.media;el.src=project.images[key]||lib.assets[key]||lib.assets['fly_2.jpg'];el.removeAttribute('draggable')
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
  await iframeDoc.fonts.ready;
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
function exportMenu(){
 const row=(a,b,fn)=>{const x=B('',fn,'menuItem');x.append(E('strong','',a),E('small','',b));return x};
 modal('导出与保存',row('可编辑网页 · HTML','包含画布、当前素材和修改。Flutter 运行图需另存，跨设备请同时保存项目 JSON。',saveHTML),row('项目数据 · JSON','只保存各项修改与自选图片，可导入更新后的编辑器。',saveProject),row('当前画面 · PNG','以画布实际尺寸输出，不包含编辑选框。',()=>exportPicture('png')),row('当前画面 · SVG','用于浏览器查看，使用内嵌的 HTML 图层、图片与字体。',()=>exportPicture('svg')),row('全局设计变量 · JSON','导出浅色、深色及共享组件样式。',()=>{closeModal();download(JSON.stringify({light:{...defaultThemes.light,...project.tokens.light},dark:{...defaultThemes.dark,...project.tokens.dark},components:project.components},null,2),'PureLive-tokens.json','application/json')}))
}
function validate(data){
 const p=data?.project;
 if(p?.format!==format||typeof p.label!=='string'||!p.project)throw Error('请选择从 PureLive Studio 导出的项目 JSON');
 for(const k of ['canvas','tokens','components','copies','notes','images'])if(!p[k]||typeof p[k]!=='object'||Array.isArray(p[k]))throw Error('缺少项目字段 '+k);
 function inspect(o,depth=0){if(depth>18)throw Error('项目数据层级过深');if(o&&typeof o==='object')for(const k of Object.keys(o)){
   if(['__proto__','prototype','constructor'].includes(k)||k.includes('\x00'))throw Error('无效字段');inspect(o[k],depth+1)
 }}
 inspect(p);
 p.reviews??={};
 if(typeof p.reviews!=='object'||Array.isArray(p.reviews))throw Error('对照资料格式错误');
 for(const r of Object.values(p.reviews)){
  if(!r||typeof r!=='object'||(r.photo&&!Object.hasOwn(p.images,r.photo))||(r.status&&!['未标记','需改进','待真机','已复核'].includes(r.status))||r.ref&&typeof r.ref!=='string')throw Error('无效的对照记录');
 }
 for(const [k,v] of Object.entries(p.images))if(!/^image_[\w-]+$/.test(k)||typeof v!=='string'||!/^data:image\/(png|webp|jpeg);base64,[a-zA-Z0-9+/=]+$/.test(v))throw Error('图片内容无效');
 for(const [id,c] of Object.entries(p.copies)){
  if(id!==c.id||!/^custom\.[\w-]+$/.test(id)||c.spec?.id!==id||typeof c.title!=='string'||!Object.hasOwn(profiles,c.spec.profile)||!c.custom||c.spec.key!==id+'--'+c.spec.profile||!Object.hasOwn(stateName,c.spec.stage)||![c.w,c.h].every(v=>v>=240&&v<=4096))throw Error('自建画布格式不符')
 }
 for(const o of Object.values(p.canvas)){
  if(!o||typeof o!=='object'||o.w&&(!Number.isInteger(o.w)||o.w>4096||o.w<240)||o.h&&(!Number.isInteger(o.h)||o.h>4096||o.h<240))throw Error('画布尺寸不符');
  for(const n of Object.values(o.added||{}))if(!['text','box','image','icon'].includes(n.kind))throw Error('未知图层类型');
  for(const layer of [...Object.values(o.added||{}),...Object.values(o.layers||{})]){
   if(!layer||typeof layer!=='object')throw Error('图层内容有误');
   if(layer.icon&&!(typeof layer.icon==='string'&&/^(mi|ri):[a-z0-9_-]+$/i.test(layer.icon)))throw Error('无效的图标名');
   if(layer.src&&!Object.hasOwn(lib.assets,layer.src)&&!Object.hasOwn(p.images,layer.src))throw Error('图片来源不在项目中');
   for(const styles of [layer.style,layer.before,layer.after])for(const [k,v] of Object.entries(styles||{}))if(!valOK(k,v))throw Error('样式不兼容 · '+k)
  }
 }
 return data
}
async function importProject(file){
 if(!file)return;
 try{
  if(file.size>150*1024*1024)throw Error('项目文件过大');
  const candidate=validate(JSON.parse(await file.text()));
  ask('载入项目','即将载入“'+candidate.project.label+'”。当前项目会被替换。需要保留时可先取消并另存。',()=>{
   const previous=project,old=current;
   try{
    project=candidate.project;reviewKey='';compare=false;historyUndo=[];historyRedo=[];selected='';theme='default';left='boards';
    Object.assign(search,{boards:'',group:'',type:'',changed:false});
    go(lookup(candidate.where)||lookup('route.Favorite--android'));pending();say('项目已载入。'+(project.revision!==lib.catalog.revision?'来源版本不同，请检查图层关联。':''))
   }catch{project=previous;go(old);say('项目无法显示，已恢复原有数据。')}
  },'载入项目')
 }catch(e){say(e.message||'无法读取项目文件')}
}
function pickPhoto(action){photoAction=action;closeModal();$('replace').click()}
async function usePhoto(file){
 if(!file)return;
 try{
  if(!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>24*1024*1024)throw Error('请选择 24 MB 内的 PNG、JPEG 或 WebP 图片');
  const bitmap=await createImageBitmap(file);const s=Math.min(1,2400/Math.max(bitmap.width,bitmap.height));
  const canvas=E('canvas');canvas.width=Math.max(1,Math.round(bitmap.width*s));canvas.height=Math.max(1,Math.round(bitmap.height*s));canvas.getContext('2d').drawImage(bitmap,0,0,canvas.width,canvas.height);bitmap.close();
  const value=canvas.toDataURL('image/webp',.94);const key='image_'+uid();
  const apply=photoAction==='replace'&&layerMap.get(selected)?.el.tagName==='IMG';
  if(apply){
    commit([[['images',key],value],[['canvas',current.key,'layers',selected,'src'],key]],'替换图片');
    render()
  }else{
    project.images[key]=value;insert('image',key)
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
 tip('Ctrl Z 撤销，Ctrl Y 重做，Ctrl S 导出项目。浏览器自动保存仅对当前文件和浏览器有效。换电脑、升级编辑器或清理浏览器前，请导出 JSON 或可编辑 HTML。自选图片会一起保存。'),
 tip('编辑器内有 '+entries.length+' 个条目，'+boards.length+' 个设计状态。默认同时显示 Neon 与 Astra。点序号按设备和证据筛选。点“单图编辑”单独修改 Astra，点“双图对比”返回。点“分析”查源码、审阅结论和备注。旧图层路径如有变动，会显示待重新关联的数量。'),
 tip('预览提供直播间、画质、弹幕、部分菜单的本地演示。按 Esc 返回，无登录和业务请求。“隐藏修改”可查看本轮还未编辑时的效果。'),
 B('素材与许可',()=>modal('素材与许可',...Object.entries(lib.licenses).map(([file,v])=>E('pre','',file+'\n'+v))),'solid wide'),B('知道了',closeModal,'ok wide'))
}
