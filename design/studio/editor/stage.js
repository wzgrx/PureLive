const pretty={
 'sheet-wrap':'翻译原稿','sheet-panel':'翻译抽屉','studio-row':'设置项','studio-card':'设置卡片','sw':'开关','seg-item':'选项',
 'sysbar':'系统状态栏','cap-zh':'字幕译文','cap-src':'字幕原文','cap-overlay':'双语字幕','tr-item':'字幕记录','sc-card':'醒目留言','mv-cell':'直播格','tv-modal':'电视菜单','rec-card':'录制文件','tr-screen':'翻译界面','tr-media':'播放器','tr-film':'直播画面','tr-strip':'播放工具栏','tr-caption':'双语字幕',
 'tr-panel':'侧栏','tr-guard':'服务状态','tr-chat':'弹幕消息','tr-quote':'译文','tr-demo':'字幕预览',
 'tr-row':'信息行','tr-card':'设置卡片','tr-settings':'设置内容','tr-multi':'多画面','tr-tvbox':'电视翻译菜单',
 'tr-note':'辅助说明','tr-author':'标题','tr-kbd':'键盘','tr-desktop':'窗口标题栏',
shell:'应用外壳',work:'工作区',titlebar:'标题栏',vtop:'上方工具栏',vbot:'播放工具栏',quality:'画质按钮',film:'视频画面',canvas:'内容区域',btn:'按钮',act:'操作按钮',card:'房间卡片',cards:'房间网格',feed:'浏览列表',label:'分组标题',cover:'封面',current:'当前项目',profile:'用户',chats:'消息列表',chatBox:'弹幕区',roomWrap:'直播视图',picture:'播放器',bottom:'底部导航',rail:'侧栏',nav:'导航项',logo:'标志',brand:'品牌',deskbar:'窗口栏',chatHead:'聊天标签栏',composer:'弹幕输入栏',send:'发送按钮',input:'输入框',panel:'弹层',sheetHead:'弹层标题',shade:'遮罩',rhead:'主播栏',line:'消息',fly:'画面弹幕',badge:'状态标签',byline:'主播信息',feedtitle:'房间标题',cardinfo:'卡片信息',site:'平台',hot:'热度',ava:'头像',item:'列表行',col:'文字组',identity:'个人信息',hint:'提示',empty:'空状态',liveDot:'直播指示灯',toggle:'开关',slide:'滑块',tabs:'标签栏',chips:'筛选',list:'列表',body:'页面主体',systemline:'手机状态栏',cell:'画面分格',wall:'多画面',searchbox:'搜索框',mediaRow:'媒体行',thumb:'缩略图',swatch:'色块',choice:'选项',meta:'说明文字',progress:'进度',contents:'内容'};
const tags={I:'图标',H1:'标题',H2:'小标题',H3:'副标题',B:'文字',STRONG:'文字',IMG:'图像',P:'文本',SPAN:'元素',DIV:'容器',ARTICLE:'卡片',ASIDE:'侧栏',MAIN:'画布',EM:'标记',S:'状态点',SECTION:'区域',BR:'换行'};
const componentClasses=['btn','titlebar','act','quality','rhead','nav','rail','bottom','systemline','toggle','slide','chips','tabs','panel','sheetHead','list','item','card','cover','byline','feedtitle','ava','badge','composer','send','chatBox','line','searchbox','mediaRow','choice','vbot','vtop','label','hint','site','meta','picture','ic'];
let frameCSS='',frameBlobs=Object.create(null),patchSheet,tokenSheet;
function fromData(data){const [hdr,s]=data.split(',');if(Uint8Array.fromBase64)return new Blob([Uint8Array.fromBase64(s)],{type:hdr.slice(5).split(';')[0]});const raw=atob(s);let u=new Uint8Array(raw.length);for(let i=0;i<raw.length;i++)u[i]=raw.charCodeAt(i);return new Blob([u],{type:hdr.slice(5).split(';')[0]})}
function images(key){return frameBlobs[key]||project.images[key]||frameBlobs['fly_2.jpg']}
function mainCSS(source,assets){return source.replace(/url\(assets\/([^)]+)\)/g,(all,key)=>'url("'+assets[key]+'")')}
const cssExtra='.blankBoard{width:100%;height:100%;background:var(--canvas)}.components{overflow:hidden}.components .chatBox{width:100%;margin-top:15px}.components .cards{gap:14px;padding-block:8px}.components .bottom{margin-top:12px}.components .uiShelf{background:var(--canvas);border-radius:14px;gap:0;padding:3px}.providerLabel{position:absolute;right:5%;top:24%;background:#041218a6;color:white;border-radius:7px;padding:4px 11px;font-weight:600}.studio-layer{position:absolute;display:flex;align-items:center;justify-content:center;min-width:1px;min-height:1px;white-space:pre-wrap;overflow-wrap:anywhere;z-index:62}.studio-layer.image{object-fit:cover}*{user-select:none}';
let canvasStyle,standardCSS;
function useCanvasStyles(css){
 if(frameCSS===css)return;
 frameCSS=css;canvasStyle.textContent=mainCSS(css,frameBlobs);
}
function initFrame(){
 // Decode only the images and fonts a canvas uses. Duplicate names share a URL.
 for(const name of Object.keys(lib.assets)){
   Object.defineProperty(frameBlobs,name,{configurable:true,get(){
     const alias=lib.assetAliases?.[name];
     const value=alias?frameBlobs[alias]:URL.createObjectURL(fromData(lib.assets[name]));
     Object.defineProperty(frameBlobs,name,{value});
     return value
   }})
 }
 const injection=E('style');injection.textContent=['remix.ttf','material.otf'].map((f,i)=>'@font-face{font-family:'+(i?'MI':'RI')+';src:url("'+frameBlobs[f]+'")}').join('');document.head.appendChild(injection);
 frame=$('surface').contentWindow;iframeDoc=frame.document;
 iframeDoc.open();iframeDoc.write('<!doctype html><html lang="zh"><head><meta charset="utf-8"></head><body><main id="app"></main></body></html>');iframeDoc.close();
 const st=canvasStyle=iframeDoc.createElement('style');standardCSS=frameCSS=lib.styles+cssExtra;st.textContent=mainCSS(frameCSS,frameBlobs);iframeDoc.head.appendChild(st);
 tokenSheet=iframeDoc.createElement('style');patchSheet=iframeDoc.createElement('style');iframeDoc.head.append(tokenSheet,patchSheet);
 const scr=iframeDoc.createElement('script');scr.textContent=lib.source.replaceAll('src="assets/','data-media="')+dmPreviewBridge+plBridge;iframeDoc.body.appendChild(scr);
 icons=frame.studioInit(lib.inventory);icons.reverse={};for(const [t,d] of [['ri',icons.ri],['mi',icons.mi]])for(const [k,v] of Object.entries(d))icons.reverse[t+':'+parseInt(v,16)]=t+':'+k;
}
function iconText(key){const [t,k]=key.split(':');const v=icons[t]?.[k];return v?String.fromCodePoint(parseInt(v,16)):'+'}
function iconName(n){return icons.reverse[(n.classList.contains('mat')?'mi':'ri')+':'+n.textContent.codePointAt(0)]||'ri:add_line'}
function ownText(n){return [...n.childNodes].map((node,i)=>node.nodeType===3&&node.textContent.trim()&&n.tagName!=='I'?{i,text:node.textContent}:null).filter(Boolean)}
function shortLabel(n){let t=n.tagName==='I'?iconName(n).split(':')[1]:ownText(n).map(o=>o.text).join('').slice(0,27);return t||''}
function labelNode(n){
 let key=[...n.classList].reverse().find(v=>pretty[v]);
 return n.dataset.layer==='root'?'画布':n.dataset.added?({image:'自选图片',icon:'图标',text:'文字',box:'形状'}[n.dataset.kind]||'新增图层'):pretty[key]||tags[n.tagName]||'元素'
}
function positionLayers(root){
 layerMap=new Map();keysByEl=new WeakMap();viewNodes=[];
 function push(el,id,depth,parent){
  el.dataset.layer=id;el.dataset.idx=String(viewNodes.length);
  keysByEl.set(el,id);const o={el,id,depth,parent};viewNodes.push(o);layerMap.set(id,o);
  let cnt={};
  for(const e of el.children){
   let name=e.tagName.toLowerCase()+'-'+([...e.classList].find(x=>!['row','grow','single','on','accent','dark','selected','current','tvfocus','theater'].includes(x))||'n');
   let number=cnt[name]||0;cnt[name]=number+1;
   push(e,e.dataset.added?'new:'+e.dataset.added:id+'/'+name+number,depth+1,id)
  }
 }
 push(root,'root',0,'')
}
function decl(obj,important=''){let out='';for(const [k,v] of Object.entries(obj||{})){if(valOK(k,v))out+=k+':'+v+important+';'}return out}
function tokenRules(){
 if(compare)return '';
 let s='';
 for(let t of ['light','dark']){
  const vals=project.tokens[t]||{};
  const d=Object.entries(vals).map(([key,v])=>Object.hasOwn(paletteNames,key)&&/^#[a-fA-F0-9]{6}$/.test(v)?'--'+key+':'+v+'!important;':'').join('');
  s+=(t==='light'?'body:not(.dark):not(.tv)':'body.dark,.tv,.theater')+'{'+d+'}';
 }
 for(const [name,v] of Object.entries(project.components||{}))if(componentClasses.includes(name))s+='#app .'+name+'{'+decl(v,'!important')+'}';
 return s
}
function setStyle(el,style){
 for(const [k,v] of Object.entries(style||{}))if(valOK(k,v))el.style.setProperty(k,v,'important')
}
function placePatch(o,p,pseudos){
 const n=o.el;
 if(p.texts)for(const [i,v] of Object.entries(p.texts))if(n.childNodes[i]?.nodeType===3)n.childNodes[i].textContent=v;
 if(p.icon&&n.tagName==='I'){n.classList.toggle('mat',p.icon.startsWith('mi:'));n.textContent=iconText(p.icon)}
 if(p.src&&n.tagName==='IMG')n.dataset.media=p.src;
 if(p.flag!==undefined&&n.classList.contains('toggle'))n.classList.toggle('checked',p.flag);
 if(p.x||p.y)n.style.translate=(p.x||0)+'px '+(p.y||0)+'px';
 if(p.hidden)n.style.setProperty('display','none','important');
 setStyle(n,p.style);
 for(const pseudo of ['before','after']){
  if(p[pseudo])pseudos.push('#app [data-idx="'+n.dataset.idx+'"]::'+pseudo+'{'+decl(p[pseudo],'!important')+'}')
 }
}
function addCustom(root,id,layer){
 const n=iframeDoc.createElement(layer.kind==='image'?'img':layer.kind==='icon'?'i':'div');
 n.dataset.added=id;n.dataset.kind=layer.kind;n.className='studio-layer '+layer.kind;
 if(layer.kind==='text')n.textContent=layer.text||'新文字';
 if(layer.kind==='image')n.dataset.media=layer.src||'fly_2.jpg';
 if(layer.kind==='icon'){n.classList.add('ic');n.classList.toggle('mat',layer.icon?.startsWith('mi:')||false);n.textContent=iconText(layer.icon||'ri:heart_3_line')}
 setStyle(n,layer.style);root.appendChild(n)
}
function applyContent(){
 const root=iframeDoc.getElementById('app'),data=compare?{}:boardData(),pseudos=[];
 for(const [id,x] of Object.entries(data.added||{}))addCustom(root,id,x);
 positionLayers(root);
 let orphans=0;
 for(const [id,p] of Object.entries(data.layers||{})){
  const ref=layerMap.get(id);if(ref)placePatch(ref,p,pseudos);else orphans++
 }
 for(const n of root.querySelectorAll('img[data-media]'))n.src=images(n.dataset.media);
 tokenSheet.textContent=tokenRules();patchSheet.textContent=pseudos.join('');
 if(!translationBoards.info(current))frame.reflowPage();
 if(orphans)$('info').textContent='有 '+orphans+' 个图层待重新关联'
}
function fitBoard(){
 if(!current)return;
 const v=$('viewport'),{w,h}=vSize();
 const css=getComputedStyle($('board'));
 const available=Math.min(
   (v.clientWidth-parseFloat(css.paddingLeft)-parseFloat(css.paddingRight))/w,
   (v.clientHeight-parseFloat(css.paddingTop)-parseFloat(css.paddingBottom))/h
 );
 zoomValue=zoom||Math.max(.01,Math.min(available,1.75));
 v.classList.toggle('scrollCanvas',zoomValue>available+.001);
 const paper=document.querySelector('.paper');
 Object.assign(paper.style,{width:w*zoomValue+'px',height:h*zoomValue+'px'});
 $('surface').style.transform='scale('+zoomValue+')';$('fit').textContent=Math.round(zoomValue*100)+'%';
 if(!zoom){v.scrollLeft=0;v.scrollTop=0}
 $('dim').textContent=w+' × '+h;markBox()
}
function render({inspector=true,full=false}={}){
 const token=++latestRender, sz=vSize(),spec=specFor(entry,current);$('surface').width=String(sz.w);$('surface').height=String(sz.h);
 void $('surface').offsetWidth;
 $('info').textContent=compare?'正在对照原稿':entry.custom?'自建画布':entry.group==='providers'?(lib.trace.sourceProgress?.[entry.provider.source_id]?.status||entry.provider.chat_factory)+' · 示例数据':entry.parts.slice(0,4).join(' · ')||entry.id;
 usePreviewLanguage();
 const tr=translationBoards.info(current);
 if(!tr)useCanvasStyles(standardCSS);
 const missing=tr?paintTranslation(tr,sz):frame.studioPaint(spec);
 if(missing.length)$('info').textContent='待匹配图标 '+missing.join(', ');
 applyContent();
 if(selected&&!layerMap.has(selected))selected='';
 if(compare||present)selected='';
 fitBoard();updateBar();
 if(full||left==='layers')renderSidebar(true);
 if(auditActive)renderReview();
 if(present)afterPreview();
 if(inspector)renderRight();
 else $('restore').disabled=!selected||!Object.keys(patch()).length;
 const pending=[iframeDoc.fonts.ready,...qa('img',iframeDoc).map(n=>n.decode().catch(()=>null))];
 return Promise.all(pending).then(()=>{if(latestRender!==token)return;if(!tr)frame.reflowPage();markBox()})
}
function viewSelect(){
 const a=variants(entry),devices=[...new Set(a.map(v=>v.profile))];
 opts($('device'),devices.map(id=>[id,profiles[id].name+' · '+profiles[id].w]),prof.id);
 const states=a.filter(b=>b.profile===prof.id);
 opts($('state'),states.map(s=>[s.stage,translationBoards.info(s)?.label||stateName[s.stage]||s.stage]),current.stage);
 $('state').disabled=states.length<2;
 const translation=translationBoards.info(current);
 $('themeMode').querySelector('[value="oled"]').hidden=!translation;
 $('themeMode').value=theme;
 $('title').textContent=entry.title;$('crumb').textContent=groups[entry.group]+'　/　'+kinds[entry.type]+(entry.custom?'':'　·　'+a.length+' 组');
 document.title=entry.title+' · PureLive Studio';
}
function go(b,{retain=false,layer='',replace=false}={}){
 if(!b||!getRecord(b.id))return;
 if(current?.key!==b.key){clearTimeout(msgTimer);$('toast').hidden=true}
 mouse=null;
 current=b;entry=getRecord(b.id);
 if(!present&&left==='boards'&&search.group&&search.group!==entry.group){
   Object.assign(search,{boards:'',group:'',type:'',changed:false})
 }
 prof=profiles[b.profile];selected=layer;selectedPseudo='';theme=compare?'default':themeForKey();
 if(!retain){zoom=0;right='props'}
 hideHighlight();
 if(auditActive)$('viewport').scrollTo(0,0);
 if(location.hash.slice(1)!==b.key){try{history[replace?'replaceState':'pushState'](null,'','#'+b.key)}catch{}}
 remember();viewSelect();return render({full:true})
}
function rectFor(n){
 const r=n.getBoundingClientRect();
 return {left:r.left*zoomValue,top:r.top*zoomValue,width:r.width*zoomValue,height:r.height*zoomValue}
}
function boxAt(box,n){
 if(!n||compare||present){box.hidden=true;return}
 const r=rectFor(n);if(r.width<.4||r.height<.4||r.left+r.width<0||r.top+r.height<0||r.left>=vSize().w*zoomValue||r.top>=vSize().h*zoomValue){box.hidden=true;return}
 box.hidden=false;for(const [k,v] of Object.entries(r))box.style[k]=v+'px'
}
function markBox(){
 const n=layerMap.get(selected)?.el,box=$('selectBox');boxAt(box,n);
 if(n&&!box.hidden){const r=n.getBoundingClientRect();box.firstElementChild.textContent=labelNode(n)+'　'+Math.round(r.width)+' × '+Math.round(r.height);box.firstElementChild.style.left=r.left*zoomValue+118>vSize().w*zoomValue?'auto':'-1px';box.firstElementChild.style.right=r.left*zoomValue+118>vSize().w*zoomValue?'-1px':'auto'}
}
function hideHighlight(){$('highlight').hidden=true}
function chooseLayer(id,bring=false){
 if(compare||present)return;
 if(!layerMap.has(id))id='';
 selected=id;selectedPseudo='';right='props';hideHighlight();
 if(bring&&selected){
  const n=layerMap.get(selected).el;
  n.scrollIntoView({block:'nearest',inline:'nearest',behavior:'instant'})
 }
 markBox();renderRight();markRows();
}
function targetAt(e){
 const r=$('hit').getBoundingClientRect();
 const n=iframeDoc.elementFromPoint((e.clientX-r.left)/zoomValue,(e.clientY-r.top)/zoomValue);
 const id=keysByEl.get(n);if(e.altKey)return layerMap.get(id)?.parent||id;
 return id||'root'
}
function shownStyle(n,pseudo=selectedPseudo){return frame.getComputedStyle(n,pseudo?'::'+pseudo:null)}
function patch(id=selected){return boardData().layers?.[id]||{}}
function writeLayer(p,title='调整图层',refresh=true,merge=false){
 if(!selected||compare)return;
 const path=['canvas',current.key,'layers',selected];
 if(commit([[path,Object.keys(p).length?p:undefined]],title,merge))return render({inspector:refresh})
}
function editLayer(change,title,refresh=true,merge=false){
 const p=clone(patch());change(p);return writeLayer(p,title,refresh,merge)
}
function setLayerCss(k,v,refresh=false){
 if(v&&!valOK(k,v)){say('当前属性值不可使用');return}
 editLayer(p=>{let a=p[selectedPseudo||'style']??={};if(v)a[k]=v;else delete a[k]},'修改 '+labelNode(layerMap.get(selected).el),refresh,true)
}
function offsetXY(x,y,merge=false){
 editLayer(p=>{p.x=Math.round(x);p.y=Math.round(y)},'移动图层',true,merge)
}
function dragStart(e){
 if(compare||present||mouse||e.button!==0||!e.isPrimary)return;
 // A scroll gesture must not select, move or commit a layer. A clean tap
 // produces a click after the browser has ruled out native scrolling.
 if(e.pointerType==='touch'&&e.target===$('hit')&&$('viewport').classList.contains('scrollCanvas'))return;
 const grip=e.target.dataset.grip||'',id=e.currentTarget===$('selectBox')?selected:targetAt(e);
 if(id!==selected||right!=='props')chooseLayer(id);
 if(!id||id==='root')return;
 const n=layerMap.get(id).el,r=n.getBoundingClientRect(),p=patch();
 mouse={id,n,pointer:e.pointerId,canvas:current.key,x:e.clientX,y:e.clientY,sx:p.x||0,sy:p.y||0,width:r.width,height:r.height,grip,element:e.target,changed:false};
 e.target.setPointerCapture(e.pointerId);e.preventDefault()
}
function dragMove(e){
 if(compare||present)return;
 if(!mouse){const o=layerMap.get(targetAt(e));boxAt($('highlight'),o&&o.id!==selected?o.el:null);return}
 if(mouse.pointer!==e.pointerId||mouse.canvas!==current.key||mouse.id!==selected)return;
 const m=mouse,dx=Math.round((e.clientX-m.x)/zoomValue),dy=Math.round((e.clientY-m.y)/zoomValue);
 if(!m.changed&&Math.abs(dx)+Math.abs(dy)<3)return;
 m.changed=true;m.tx=m.sx+dx;m.ty=m.sy+dy;
 if(m.grip){
  m.w=Math.max(3,Math.round(m.width)+(m.grip.includes('e')?dx:-dx));m.h=Math.max(3,Math.round(m.height)+(m.grip.includes('s')?dy:-dy));
  if(m.grip.includes('e'))m.tx=m.sx;if(m.grip.includes('s'))m.ty=m.sy;
  setStyle(m.n,{width:m.w+'px',height:m.h+'px','flex-grow':'0','flex-shrink':'0','flex-basis':'auto'})
 }
 m.n.style.translate=m.tx+'px '+m.ty+'px';markBox()
}
function dragEnd(e){
 const m=mouse;if(!m||m.pointer!==e.pointerId)return;
 mouse=null;
 if(m.element.hasPointerCapture(e.pointerId))m.element.releasePointerCapture(e.pointerId);
 if(m.canvas!==current.key||m.id!==selected||layerMap.get(m.id)?.el!==m.n)return;
 if(e.type==='pointercancel'){if(m.changed)render();return}
 if(m.changed)editLayer(p=>{p.x=m.tx;p.y=m.ty;if(m.grip)Object.assign(p.style??={},{width:m.w+'px',height:m.h+'px','flex-grow':'0','flex-shrink':'0','flex-basis':'auto'})},m.grip?'缩放图层':'移动图层')
}
function insert(kind,specific,extras=[]){
 if(compare||present)return;
 const id=uid(),sz=vSize(),w=kind==='icon'?48:Math.min(178,sz.w-30),h=kind==='image'||kind==='box'?104:48;
 const style={width:w+'px',height:h+'px',left:Math.round((sz.w-w)/2)+'px',top:Math.round((sz.h-h)/2)+'px','font-size':kind==='icon'?'30px':'17px','border-radius':kind==='box'||kind==='image'?'12px':'0px',color:tokenMode()==='dark'?'#ecfffb':'#0d302b'};
 if(kind==='box')style.background='#55d6bc';
 const item={kind,style};if(kind==='text')item.text='新文字';if(kind==='image')item.src=specific||'fly_2.jpg';if(kind==='icon')item.icon=specific||'ri:heart_3_line';
 commit([...extras,[['canvas',current.key,'added',id],item]],'添加元素');
 selected='new:'+id;selectedPseudo='';right='props';render();mobileOff()
}
