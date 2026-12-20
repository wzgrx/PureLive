const allowedCSS=new Set(('width min-width max-width height min-height max-height color background background-color background-image font-size line-height font-weight font-family letter-spacing text-align text-decoration font-style text-shadow white-space border border-color border-width border-radius border-style box-shadow outline outline-offset opacity padding margin gap row-gap column-gap padding-top padding-right padding-bottom padding-left margin-top margin-right margin-bottom margin-left display flex flex-direction flex-wrap flex-grow flex-shrink flex-basis align-items align-self justify-content justify-self place-items order grid-template-columns grid-template-rows grid-auto-flow grid-column grid-row text-overflow overflow overflow-x overflow-y object-fit object-position position left top bottom right inset transform transform-origin rotate scale z-index filter backdrop-filter aspect-ratio visibility clip-path fill stroke text-transform word-break word-spacing writing-mode vertical-align').split(' '));
function valOK(k,v){return allowedCSS.has(k)&&typeof v==='string'&&v.length<=480&&!/[{};<>\\@]|url\s*\(|image-set\s*\(|expression\s*\(|-moz-binding|\/\*/i.test(v)&&CSS.supports(k,v)}
function pair(...arr){const v=E('div','pair');v.append(...arr);return v}
function field(t,node){let l=E('label','',t);l.append(node);return l}
function block(t,...nodes){const n=E('div','block');if(t)n.append(E('h3','',t));n.append(...nodes);return n}
function line(t,fn,label){const n=E('div','bar');n.append(E('h3','',t),B(label,fn));return n}
function tip(s){return E('p','',s)}
function input(value,fn,type='text',name=''){const v=E('input');v.type=type;v.value=value??'';if(name)v.setAttribute('aria-label',name);v.onchange=()=>fn(v.value);if(type==='number'){v.step='1';v.onkeydown=e=>{if(e.key==='Enter')v.blur()}}return v}
function num(value,fn,min=-4096,max=8192,name=''){
 const n=input(Math.round(value*10)/10||0,v=>fn(Math.max(min,Math.min(max,+v||0))),'number',name);
 n.min=String(min);n.max=String(max);return n
}
function area(v,fn,rows=2,name=''){
 const t=E('textarea');t.rows=rows;t.value=v||'';t.maxLength=9000;t.setAttribute('aria-label',name||'文字');t.oninput=()=>fn(t.value);return t
}
function dropdown(data,v,fn){const n=opts(E('select'),data,v);n.onchange=()=>fn(n.value);return n}
function asHex(rgb){if(rgb?.startsWith('#'))return rgb.slice(0,7);const a=rgb?.match(/\d+/g)||[];return a.length>=3?'#'+a.slice(0,3).map(c=>Number(c).toString(16).padStart(2,'0')).join(''):'#000000'}
function picker(label,value,fn,{alpha=false,id=''}={}){
 const row=E('div','tokenRow'),a=input(asHex(value),()=>{},'color',label+'拾色器'),b=input(alpha&&/rgba\(.+,\s*0\)/.test(value)?'透明':asHex(value),v=>{
  if(v==='透明'||v==='transparent')v='transparent';
  if(!CSS.supports('color',v))return say('请输入颜色值，例如 #35CCA0');a.value=asHex(v);fn(v)
 },'text',label+'颜色');
 if(id)b.id=id;
 a.oninput=()=>{b.value=a.value;fn(a.value)};
 row.append(E('label','',label),a,b);return row
}
function colorsPanel(){const mode=tokenMode(),box=block('颜色变量',tip('修改会应用到所有使用同一主题变量的界面。单独指定的颜色保持原设置。变更全局样式后，全部已复核画布需重新核对。'));
 const tabs=pair(...['light','dark'].map((t,i)=>B(i?'深色':'浅色',()=>{changeSetting('theme',t,'切换主题');theme=t;viewSelect();render()},t===mode?'on':'solid')));
 if(!$('themeMode').disabled)box.append(tabs);
 for(const [k,title] of Object.entries(paletteNames)){
  box.append(picker(title,project.tokens[mode]?.[k]||defaultThemes[mode][k],c=>{
   if(!/^#[a-fA-F0-9]{6}$/.test(c)){say('全局主题请使用六位色值');return}
   if(commit([[['tokens',mode,k],c]],'全局颜色 · '+title,true))render({inspector:false})
  },{id:'token-'+k}))
 }
 box.append(B('还原本主题',()=>{commit([[['tokens',mode],{}]],'还原主题');render()},'solid wide spaced'));
 const general=block('共享组件',tip('选中画布上的组件，在属性中发布到同类元素。可在这里逐项撤销。'));
 for(const name of Object.keys(project.components)){
  general.append(line(pretty[name]||name,()=>{commit([[['components',name],undefined]],'取消同类样式');render()},'解除共享'),E('p','mono',decl(project.components[name])))
 }
 return [box,general]
}
// Keep only the selected page in the DOM. Original translation sheet
// annotations use a separate namespace from editable canvas notes.
const historyIndex=new WeakMap();
function filterHistory(rows){
 const terms=rows.query.trim().toLowerCase().split(/\s+/).filter(Boolean);
 rows.hits=terms.length?rows.all.filter(row=>terms.every(t=>
  row.text.includes(t)||(row.folded??=row.note.toLowerCase()).includes(t))):rows.all;
}
function historyRows(){
 const prior=historyIndex.get(project);
 if(prior?.version===version)return prior;
 const copies=new Map(Object.values(project.copies).map(c=>[c.spec.key,c.spec]));
 const keys=new Set([...Object.keys(project.canvas),...Object.keys(project.notes),
  ...Object.keys(project.reviews||{}),...copies.keys()]);
 const rows={query:prior?.query||'',page:prior?.page||1,version,all:[]};
 for(const key of keys){
  const s=designs.get(key)||copies.get(key),i=reviewSet.get(key);
  const m=/^translation\.(0|[1-9]\d*)$/.exec(key);
  const sheet=m&&Number(m[1])<lib.translation.sheets.length?Number(m[1]):null;
  const title=s?((i==null?'':'#'+(i+1)+' · ')+getRecord(s.id).title+' · '+variantLabel(s)):
    sheet!=null?'翻译原稿 '+String(sheet+1).padStart(2,'0')+' · 批注':'待重新关联 · '+key;
  rows.all.push({s,sheet,title,text:(key+' '+title).toLowerCase(),note:project.notes[key]||''})
 }
 filterHistory(rows);historyIndex.set(project,rows);return rows
}
function changesPanel(){
 const b=block('本地项目',field('项目名称',input(project.label,v=>{if(v.trim())commit([[['label'],v.trim().slice(0,60)]],'更名项目')})),tip('保存项目包含全部自建画布、图层调整、全局主题与备注。'));
 const all=block('画布与批注');
 const rows=historyRows();
 const query=input(rows.query,()=>{},'search','搜索已修改画布或批注');
 query.placeholder='名称、编号或备注内容';
 query.maxLength=200;
 const status=tip(''),list=E('div'),page=input(1,()=>{},'number','修改记录页码');
 status.setAttribute('role','status');page.min='1';
 const prev=B('上一页',()=>show(rows.page-1)),next=B('下一页',()=>show(rows.page+1));
 const pager=pair(prev,page,next),size=32;
 function show(index){
  const hits=rows.hits,total=Math.ceil(hits.length/size),focused=document.activeElement;
  rows.page=Math.max(1,Math.min(index,total));
  page.max=String(total||1);page.value=String(rows.page);
  prev.disabled=rows.page===1;next.disabled=rows.page>=total;
  pager.style.display=total>1?'':'none';
  status.textContent=hits.length?'共 '+hits.length+' 项 · 第 '+rows.page+' / '+total+' 页':
    rows.all.length?'没有匹配的记录。':'暂时没有单独修改的画布。';
  const fragment=document.createDocumentFragment();
  for(const {title,s,sheet} of hits.slice((rows.page-1)*size,rows.page*size)){
    if(!s&&sheet==null){fragment.append(tip(title));continue}
    const item=B(title,()=>{
     if(sheet!=null){$('translationStudio').openSheet(sheet);return}
     go(s);mobileOff()
    },'menuItem');
    item.style.overflowWrap='anywhere';
    if(s?.key===current.key)item.setAttribute('aria-current','page');
    fragment.append(item)
  }
  list.replaceChildren(fragment);
  if((focused===prev&&prev.disabled)||(focused===next&&next.disabled))page.focus()
 }
 page.onchange=()=>show(Number.isSafeInteger(page.valueAsNumber)?page.valueAsNumber:rows.page);
 query.oninput=query.oncompositionend=event=>{
  if(event.isComposing||rows.query===query.value)return;
  rows.query=query.value;filterHistory(rows);show(1)
 };
 all.append(query,status,pager,list);show(rows.page);
 const journal=block('本次撤销记录',tip('本次打开期间最多保留 100 步。'));
 for(const h of historyUndo.slice(-16).reverse())journal.append(E('p','',new Date(h.at).toLocaleTimeString()+'　'+h.title));
 return [b,all,journal]
}
function canvasProps(){
 const size=vSize(),x=boardData(),ref=block('当前画布',tip(entry.title),pair(field('宽度',num(size.w,w=>changeSetting('w',w,'画布宽度'),240,4096)),field('高度',num(size.h,h=>changeSetting('h',h,'画布高度'),240,4096))));
 ref.append(B('还原设备尺寸',()=>{commit([[['canvas',current.key,'w'],undefined],[['canvas',current.key,'h'],undefined]],'恢复尺寸');zoom=0;render()},'solid wide spaced'));
 if(entry.custom)ref.append(field('画布名称',input(entry.title,v=>{if(v.trim()){commit([[['copies',entry.id,'title'],v.trim().slice(0,90)]],'画布更名');go(current)}})));
 const info=block('操作',tip('单击元素进入编辑。拖动移动，四角调大小。双击改字，Alt 点击选父层。'),pair(B('图层列表',()=>{showLeft('layers');mobile('left')},'solid'),B('添加元素',insertMenu,'solid')));
 const note=area(project.notes[current.key],v=>commit([[['notes',current.key],v||undefined]],'编辑备注',true),4,'画布备注');note.placeholder='记录待调整的细节…';
 const blocks=auditActive?[ref,info]:[ref,info,block('此画布备注',note)];
 const tr=translationBoards.info(current);
 if(tr){
   blocks.splice(1,0,block('实时字幕与翻译',tip(tr.label+' · '+tr.sheet.review),
     pair(B('设计稿 0'+(tr.ref+1),()=>$('translationStudio').openSheet(tr.ref),'solid'),
          B('本图源码',()=>showOriginal(),'solid')),
     B(tr.original?'查看客户端适配稿':'编辑原尺寸图层',()=>{
       go(tr.original?selectSpec(known.get(['translation.live','translation.controls','translation.multi','translation.settings','translation.models','translation.recording'][tr.ref]),['androidDark','androidDark','ipad','ipad','android','windows'][tr.ref]):variants(known.get('translation.original'))[tr.ref]);mobileOff();
     },'wide')));
 }
 if(entry.provider){
  const provider=entry.provider,progress=lib.trace.sourceProgress?.[provider.source_id];
  const source=block('直播来源',tip(provider.name+' · '+provider.visual_mode));
  if(progress){
   source.append(tip('Astra · '+progress.status));
   for(const [label,item] of [['播放',progress.playback],['弹幕',progress.chat]]){
    if(item)source.append(E('p','mono',label+' · '+item[1].split('/').at(-1)+' · L'+item[2]));
    else source.append(tip(label+' · 暂无独立源码映射'))
   }
   const detail=E('details');
   detail.append(E('summary','','实现与待验收项'),tip(progress.note));
   source.append(detail,tip('源码位置与离线示例不代表设备验收通过。'))
  }
  const baseline=E('details');baseline.open=!progress;
  baseline.append(E('summary','','Neon 6.0 基线'),tip('弹幕归属 · '+provider.chat_owner),
   tip('弹幕注册 · '+provider.chat_factory),tip(provider.acceptance));
  source.append(baseline);blocks.push(source)
 }
 const docs=block('设计依据',...((lib.trace.refs[entry.base||entry.id])?[B('代码与覆盖',()=>showOriginal(),'wide')]:[]),E('p','key',entry.id),tip(entry.parts.join(' · ')),E('p','key',entry.origin));blocks.push(docs);
 const revert=block('',B('还原本画布的修改',()=>ask('还原画布','只还原此设备、此状态的修改，保留备注和全局样式。',()=>{commit([[['canvas',current.key],undefined]],'还原画布');go(current)}),'solid wide'));
 if(entry.custom)revert.append(B('删除自建画布',()=>ask('删除画布',entry.title,()=>{commit([[['canvas',current.key],undefined],[['copies',entry.id],undefined],[['notes',current.key],undefined],[['reviews',current.key],undefined]],'删除画布');search.group='';go(lookup('route.Favorite--android'))},'删除'),'danger wide spaced'));
 blocks.push(revert);return blocks
}
function styleCell(title,prop,css,suffix='px',min=0,max=2048){
 const initial=parseFloat(css.getPropertyValue(prop))||0;
 return field(title,num(initial,v=>setLayerCss(prop,v+suffix),min,max,title))
}
function layerProps(o){
 const n=o.el,p=patch(),css=shownStyle(n),currentCSS=shownStyle(n,''),r=n.getBoundingClientRect(),tag=n.tagName;
 let first=block('',line(labelNode(n),()=>chooseLayer(''),'返回画布'));
 const crumbs=E('div','crumbs');
 for(let a=o;a;a=layerMap.get(a.parent)){
  const ref=a;crumbs.prepend(B(labelNode(a.el),()=>chooseLayer(ref.id)))
 }
 first.append(crumbs);
 const special=['before','after'].filter(q=>!['none','normal'].includes(shownStyle(n,q).content));
 if(special.length)first.append(dropdown([['','元素本身'],...special.map(q=>[q,q==='before'?'前置装饰 · before':'后置装饰 · after'])],selectedPseudo,v=>{selectedPseudo=v;renderRight()}));
 const z=[first];
 if(!selectedPseudo){
  const text=ownText(n);
  if(p.texts)for(const i of Object.keys(p.texts))if(!text.find(t=>t.i===+i))text.push({i:+i,text:p.texts[i]});
  if(text.length){
   const body=block('内容');
   for(const t of text){
    const a=area(t.text,value=>editLayer(obj=>{(obj.texts??={})[t.i]=value},'修改文字',false,true),t.text.length>45?4:2,'编辑文字');
    a.className='contentText';a.onblur=()=>{if(left==='layers')renderList()};body.append(a)
   }
   z.push(body)
  }
  if(tag==='I'){
   const k=iconName(n),v=E('div','stylePreview');v.append(glyph(k));
   z.push(block('图标',v,E('div','key',k),B('更换图标',()=>{search.asset='icons';showLeft('library');mobile('left')},'solid wide spaced')))
  }
  if(tag==='IMG'){
   let img=E('img','pictureSample');img.src=n.src;
   z.push(block('图片',img,pair(B('替换图片',()=>pickPhoto('replace'),'solid'),B('本地图库',()=>{search.asset='images';showLeft('library');mobile('left')},'solid')),field('填充',dropdown([['cover','填满裁切'],['contain','完整显示'],['fill','拉伸'],['none','原始尺寸']],currentCSS.objectFit,v=>setLayerCss('object-fit',v)))))
  }
  if(n.classList.contains('toggle'))z.push(block('开关状态',dropdown([['true','开启'],['false','关闭']],String(n.classList.contains('checked')),v=>editLayer(p=>p.flag=v==='true','切换开关'))));
  const xy=pair(field('水平偏移 X',num(p.x||0,v=>offsetXY(v,patch().y||0))),field('垂直偏移 Y',num(p.y||0,v=>offsetXY(patch().x||0,v))));
  function dimension(k,v){editLayer(p=>{Object.assign(p.style??={},{[k]:v+'px','flex-grow':'0','flex-shrink':'0','flex-basis':'auto'})},'调整尺寸',true,true)}
  z.push(block('布局',xy,pair(field('宽度 W',num(r.width,w=>dimension('width',w),1)),field('高度 H',num(r.height,h=>dimension('height',h),1))),
  pair(styleCell('圆角','border-radius',css),styleCell('间距','gap',css)),
  pair(styleCell('内边距','padding',css),styleCell('外边距','margin',css,'px',-200))));
 }
 const a=block('外观',picker('前景',css.color,v=>setLayerCss('color',v),{id:'fgColor'}),picker('背景',css.backgroundColor,v=>setLayerCss('background',v),{alpha:true,id:'bgColor'}),pair(styleCell('描边宽度','border-width',css),field('透明度 %',num(+css.opacity*100,v=>setLayerCss('opacity',String(v/100)),0,100))));
 a.append(picker('描边',css.borderColor,v=>{editLayer(p=>{let s=p[selectedPseudo||'style']??={};s['border-color']=v;s['border-style']='solid';s['border-width']=s['border-width']||'1px'},'修改描边',false,true)}));
 z.push(a);
 if(tag!=='IMG'){
  let typ=block('排版',pair(styleCell('字号','font-size',css,'px',1,300),styleCell('字重','font-weight',css,'',1,1000)),pair(styleCell('行高','line-height',css,'px',1,500),styleCell('字间距','letter-spacing',css,'px',-20,60)));
  typ.append(dropdown([['start','默认对齐'],['left','靠左'],['center','居中'],['right','靠右']],css.textAlign,v=>setLayerCss('text-align',v)));
  z.push(typ)
 }
 const prop=selectedPseudo||'style';
 const cssBox=area(decl(p[prop]).replaceAll(';',';\n'),()=>{},5,'高级样式');cssBox.className='mono';cssBox.placeholder='color: #66ddbb;\nborder-radius: 12px;';
 const custom=block('局部 CSS',cssBox,B('应用属性',()=>{
  const vals={};for(let rule of cssBox.value.split(';').map(x=>x.trim()).filter(Boolean)){const i=rule.indexOf(':'),k=rule.slice(0,i).trim(),v=rule.slice(i+1).trim();if(i<1||!valOK(k,v))return say('无法应用 '+rule.slice(0,60));vals[k]=v}
  editLayer(p=>{p[prop]=vals},'修改样式')
 },'solid wide spaced'));
 const name=componentClasses.find(c=>n.classList.contains(c));
 if(name&&!selectedPseudo){
  custom.append(B('将样式应用到全部 .'+name,()=>{
   const patchStyle=patch().style||{},allowed=['color','background','background-color','border','border-color','border-radius','font-size','font-weight','letter-spacing','line-height','box-shadow','opacity','padding','gap'];
   let shared=Object.fromEntries(Object.entries(patchStyle).filter(([k])=>allowed.includes(k)));
   if(!Object.keys(shared).length)return say('请先调整颜色、字号、圆角或间距。');
   ask('同步组件样式','会影响所有画布的 .'+name+' 组件。尺寸、位置和内容留在当前画布。全部已复核画布需重新核对。',()=>{commit([[['components',name],{...project.components[name],...shared}]],'同步组件 .'+name);render()},'应用到同类')
  },'solid wide spaced'))
 }
 z.push(custom,E('div','block key',o.id));return z
}
function renderRight(){
 for(const b of qa('[data-right]'))b.classList.toggle('on',b.dataset.right===right);
 const o=layerMap.get(selected);
 const key=right+'-'+selected+'-'+current.key+'-'+compare,prior=$('props').dataset.panel===key?$('props').scrollTop:0;
 $('props').dataset.panel=key;
 let content=compare?[block('正在对照原稿',tip('已临时隐藏图层改动、组件样式和项目配色。返回编辑后可继续修改。'))]:right==='tokens'?colorsPanel():right==='history'?changesPanel():o?layerProps(o):canvasProps();
 $('props').replaceChildren(...content);$('props').scrollTop=prior;
 $('propbar').hidden=compare||right!=='props'||!o;
 $('up').disabled=!o?.parent;$('restore').disabled=!o||!Object.keys(patch()).length;
 $('hide').textContent=selected.startsWith('new:')?'删除':patch().hidden?'显示':'隐藏';$('hide').disabled=selected==='root'
}
function removeOrHide(){
 if(!selected||selected==='root'||compare)return;
 if(selected.startsWith('new:')){commit([[['canvas',current.key,'added',selected.slice(4)],undefined],[['canvas',current.key,'layers',selected],undefined]],'删除元素');selected='';render()}
 else editLayer(p=>p.hidden=!p.hidden,patch().hidden?'显示元素':'隐藏元素')
}
