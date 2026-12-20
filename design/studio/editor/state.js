'use strict';
const $=id=>document.getElementById(id),qa=(s,root=document)=>[...root.querySelectorAll(s)];
const E=(tag,cls='',text='')=>{const v=document.createElement(tag);if(cls)v.className=cls;if(text!=='')v.textContent=text;return v};
const B=(text,fn,cls='')=>{let v=E('button',cls,text);v.onclick=fn;return v};
const clone=x=>x===undefined?undefined:structuredClone(x);
const opts=(sel,items,chosen)=>{sel.replaceChildren(...items.map(([id,name])=>new Option(name,id)));if(chosen!=null)sel.value=chosen;return sel};
const uid=()=>self.crypto?.randomUUID?.()||Date.now().toString(36)+Math.random().toString(36).slice(2);
let msgTimer;function say(t){$('toast').textContent=t;$('toast').hidden=false;clearTimeout(msgTimer);msgTimer=setTimeout(()=>$('toast').hidden=true,3400)}
function modal(title,...items){$('modalTitle').textContent=title;$('modalBody').replaceChildren(...items);if(!$('modal').open)$('modal').showModal()}
function closeModal(){$('modal').close()}
function ask(title,explain,fn,ok='确认'){modal(title,E('p','',explain),B(ok,()=>{closeModal();fn()},'ok wide'),B('取消',closeModal,'wide'))}
// Serialize only the original editor shell. The atlas is several hundred
// megabytes. Keep the original text nodes for an optional offline export.
const offlineShell=(()=>{
 const payload=$('atlasData'),marker=document.createComment('studio-atlas-'+uid());
 payload.replaceWith(marker);
 try{
   const [head,tail]=('<!doctype html>'+document.documentElement.outerHTML).split('<!--'+marker.data+'-->');
   if(!tail)throw Error('离线编辑器模板不完整');
   return {head,tail,payload};
 }finally{marker.replaceWith(payload)}
})();
const lib=JSON.parse($('atlasData').textContent),seed=JSON.parse($('seed').textContent);
for(const [name,target] of Object.entries(lib.assetAliases||{})){
 if(!Object.hasOwn(lib.assets,target))throw Error('缺少素材 '+target);
 lib.assets[name]=lib.assets[target]
}
const {entries,boards,groups,kinds,profiles,stateName}=lib.catalog;
const sourceNames=['哔哩哔哩','斗鱼','虎牙','抖音','快手','网易 CC','Twitch','SOOP','YY','AcFun','Picarto','TwitCasting','猫耳 FM','映客','克拉克拉','小红书','Niconico','微博','SHOWROOM','CHZZK','Kick','LiveMe','TikTok','YouTube','BIGO LIVE','PandaLive','FC2 Live','Steam 直播','京东直播','酷狗直播','百度直播','六间房','LOOK 直播','17LIVE','IPTV'];
const known=new Map(entries.map(x=>[x.id,x])),designs=new Map(boards.map(x=>[x.key,x]));
const format='purelive-studio/1';
const fresh=()=>({format,project:uid(),label:'Astra 6.3 · 新绘',revision:lib.catalog.revision,updated:'',canvas:{},reviews:{},tokens:{light:{},dark:{}},components:{},copies:{},notes:{},images:{}});
let project=fresh(),savedStamp=null,writing=false,saveBlocked=false,exportedVersion=-1;
const storageKey=seed?.project?.project||'astra63-redraw-project-1';
const screens=new Map(),allProfiles=Object.keys(profiles);
const defaultThemes={light:{bg:'#f4f6fa',canvas:'#ffffff',ink:'#11141c',dim:'#3f4859',sub:'#536179',line:'#dfe4ec',brand:'#235bc6',soft:'#e2ecff',bar:'#e9eef7',red:'#b82838'},dark:{bg:'#0f1116',canvas:'#161922',ink:'#f2f4f8',dim:'#bdc8db',sub:'#a6b0c3',line:'#2b303d',brand:'#93baff',soft:'#203457',bar:'#1e2330',red:'#ff9aa3'}};
const paletteNames={bg:'页面背景',canvas:'内容表面',ink:'主文字',dim:'次级文字',sub:'说明文字',line:'分隔线',brand:'强调色',soft:'浅强调底',bar:'控件底色',red:'警示文字'};
let current,entry,prof,meta,selected='',left='boards',right='props',zoom=0,zoomValue=1,compare=false,present=false,historyUndo=[],historyRedo=[],dirty=false,db,saveTimer,version=0,busy=false,latestRender=0;
let layerMap=new Map(),keysByEl=new WeakMap(),viewNodes=[],iframeDoc,frame,icons,selectedPseudo='',theme='default',activeList=[],mouse,resizeObs;
const search={boards:'',layers:'',library:'',group:'',type:'',asset:'icons',changed:false};
function newScreen(id,title,group,special,parts,deviceList,states=['main'],provider){
 const rec={id,title,group,type:group==='custom'?'custom':'sheet',special,parts,provider,origin:'Astra Studio',variants:[]};
 for(const profile of deviceList)for(const stage of states){
  const key=id+'--'+profile+(stage==='main'?'':'--'+stage);
  const b={id,key,profile,stage};rec.variants.push(boards.length);boards.push(b);designs.set(key,b)
 }
 known.set(id,rec);entries.push(rec)
}
groups.providers='直播来源';groups.components='视觉组件';groups.custom='我的画布';kinds.custom='自建画布';
for(const p of lib.providers){
 p.name=sourceNames[Number(p.order)-1]||p.source_id;
 newScreen('site.'+p.source_id,p.name+' · 直播间','providers','provider',[p.source_id,p.visual_mode,p.chat_factory,p.status],['android','land','pad','ios','windows','mac','linux','ipad','tv'],['main','full','loading','error'],p)
}
for(const [k,t] of Object.entries({type:'文字与颜色',control:'按钮与输入',media:'房间卡片与列表',nav:'导航与标签',chat:'消息与发送',notice:'反馈与空状态'}))newScreen('kit.'+k,t,'components',k,[t],['android','androidDark','pad','windows','ios','tv']);
// The legacy order is part of exported project identity.
for(const r of lib.extension.entries){known.set(r.id,r);entries.push(r)}
for(const b of lib.extension.boards){known.get(b.id).variants.push(boards.length);boards.push(b);designs.set(b.key,b)}
lib.catalog.stats.variants=boards.length;
function records(){return entries.concat(Object.values(project.copies))}
function getRecord(id){return known.get(id)||project.copies[id]}
function variants(r){return r.custom?[r.spec]:r.variants.map(i=>boards[i])}
function selectSpec(r,d,s='main'){const a=variants(r);return a.find(b=>b.stage===s&&b.profile===d)||a.find(b=>b.profile===d)||a.find(b=>b.stage===s)||a[0]}
function lookup(key){return designs.get(key)||Object.values(project.copies).find(r=>r.spec.key===key)?.spec}
function boardData(){return project.canvas[current.key]||{}}
function tokenMode(){if(present&&demoRoom.theme)return demoRoom.theme;return (theme==='dark'||theme==='oled'||(theme==='default'&&prof.dark))?'dark':'light'}
function themeForKey(){return boardData().theme||'default'}
function matchEdited(r){return r.custom||variants(r).some(b=>project.canvas[b.key]||project.notes[b.key]||project.reviews?.[b.key])}
function specFor(r,b){
 const original=r.custom?known.get(r.base)||r:r,ref=r.custom?r.base||'blank':r.id;
 return {id:ref,profile:b.profile,stage:b.stage,caption:r.title,dark:tokenMode()==='dark'?1:0,special:r.special||original.special,provider:original.provider}
}
function vSize(){const c=compare?{}:boardData();return {w:c.w||entry.w||prof.w,h:c.h||entry.h||prof.h}}
function pathRead(obj,path){return path.reduce((a,k)=>a==null?undefined:a[k],obj)}
function put(path,val){
 let node=project;const chain=[];
 for(const key of path.slice(0,-1)){chain.push([node,key]);if(!Object.hasOwn(node,key))node[key]={};node=node[key]}
 const k=path.at(-1);if(val===undefined)delete node[k];else node[k]=clone(val);
 for(const [o,n] of chain.reverse())if(o[n]&&Object.keys(o[n]).length===0&&!['canvas','tokens','components','images','copies','notes','reviews','dark','light'].includes(n))delete o[n]
}
function commit(ops,title,merge=false){
 const changes=ops.map(([path,value])=>({path,old:clone(pathRead(project,path)),value:clone(value)})).filter(op=>JSON.stringify(op.old)!==JSON.stringify(op.value));
 if(!changes.length)return false;
 // Local sign-off follows the exact canvas and reference that were reviewed.
 const affected=new Set(changes.filter(({path:[area,,field]})=>area==='canvas'||area==='reviews'&&['ref','photo'].includes(field)).map(c=>c.path[1]));
 for(const id of affected){
   if(project.reviews?.[id]?.status==='已复核'&&!changes.some(c=>c.path[0]==='reviews'&&c.path[1]===id&&(!c.path[2]||c.path[2]==='status'))){
     changes.push({path:['reviews',id,'status'],old:'已复核',value:undefined})
   }
 }
 const stamp=Date.now(),prev=historyUndo.at(-1),action={changes,title,at:stamp,key:current?.key,layer:selected};
 if(merge&&prev&&prev.key===action.key&&prev.layer===selected&&stamp-prev.at<950&&JSON.stringify(prev.changes.map(c=>c.path))===JSON.stringify(changes.map(c=>c.path))){
  changes.forEach((c,i)=>c.old=prev.changes[i].old);historyUndo.pop()
 }
 changes.forEach(c=>put(c.path,c.value));historyUndo.push(action);if(historyUndo.length>100)historyUndo.shift();historyRedo=[];pending();return true
}
function stepUndo(redo=false){
 const from=redo?historyRedo:historyUndo,to=redo?historyUndo:historyRedo;
 if(!from.length)return;
 const a=from.pop();to.push(a);
 for(const c of (redo?a.changes:[...a.changes].reverse()))put(c.path,redo?c.value:c.old);
 const b=lookup(a.key)||lookup(current.key)||lookup('route.Favorite--android');
 compare=false;pending();go(b,{retain:true,layer:a.layer});say((redo?'已重做 · ':'已撤销 · ')+a.title)
}
function updateBar(){
 $('undo').disabled=!historyUndo.length||compare;$('redo').disabled=!historyRedo.length||compare;$('name').textContent=project.label;
 $('compare').textContent=compare?'回到编辑':'隐藏修改';$('compare').classList.toggle('on',compare);
 $('viewOnly').textContent=present?'退出预览':'预览';$('viewOnly').classList.toggle('on',present);
 const tr=translationBoards.info(current);
 $('insert').disabled=compare;$('themeMode').disabled=compare||!!tr?.original||(!tr&&['tv','tvwide','fire'].includes(current.profile));
}
function status(s,warn=false){
 $('saveState').textContent=s;$('saveState').classList.toggle('warn',warn);
 $('mobileFiles').title=s;$('mobileFiles').classList.toggle('unsaved',warn);
 $('mobileFiles').setAttribute('aria-label','文件 · '+s)
}
function pending(){
 project.updated=new Date().toISOString();version++;dirty=true;status(saveBlocked?'请另存项目文件':'保存中',true);updateBar();
 clearTimeout(saveTimer);saveTimer=setTimeout(persist,150);markRows();
}
async function storeOpen(){
 if(!window.indexedDB)return;
 const req=indexedDB.open('PureLiveOfflineArtboards',1);
 await new Promise((ok,no)=>{req.onupgradeneeded=()=>{if(!req.result.objectStoreNames.contains('work'))req.result.createObjectStore('work')};req.onsuccess=()=>{db=req.result;ok()};req.onerror=()=>no(req.error)});
 db.onversionchange=()=>{db.close();db=null;status('请另存项目文件',true)};
 return new Promise((ok,no)=>{
   const tx=db.transaction('work'),store=tx.objectStore('work');
   const data=store.get(storageKey),stamp=store.get('revision:'+storageKey);
   tx.oncomplete=()=>{savedStamp=stamp.result??null;ok(data.result)};
   tx.onabort=()=>no(tx.error)
 })
}
function persist(){
 if(!dirty||writing||saveBlocked)return;
 if(!db){status('请保存项目文件',true);return}
 const v=version,next=uid(),key='revision:'+storageKey;
 const failure=()=>{writing=false;status('请另存项目文件',true);say('本机保存失败，请导出项目 JSON。')};
 try{
   writing=true;let queued=false;
   const tx=db.transaction('work','readwrite'),store=tx.objectStore('work');
   const stamp=store.get(key);
   stamp.onsuccess=()=>{
     if((stamp.result??null)!==savedStamp){
       saveBlocked=true;
       status('多标签冲突，请另存',true);
       say('其他标签页已保存新版。已保留当前编辑，请导出项目 JSON，再刷新对照。');
       return;
     }
     if(v!==version)return;
     try{store.put({project,where:current.key},storageKey);store.put(next,key);queued=true}
     catch{tx.abort()}
   };
   tx.oncomplete=()=>{
     writing=false;
     if(saveBlocked)return;
     if(queued)savedStamp=next;
     if(v===version&&queued){dirty=false;status('已存本机')}
     else persist();
   };
   tx.onabort=failure
 }catch{failure()}
}
function remember(){try{localStorage.setItem('PureLive.view.'+storageKey,current.key)}catch{}}
function recover(){try{return localStorage.getItem('PureLive.view.'+storageKey)}catch{return null}}
function changeSetting(prop,v,label,refresh=true){
 if(compare)return;
 if(commit([[['canvas',current.key,prop],v]],label,true))render({inspector:refresh})
}
function createBoard(copy){
 let name=E('input');name.setAttribute('aria-label','画布名称');name.value=copy?entry.title+' · 副本':'新界面';name.maxLength=70;
 let view=opts(E('select'),(copy&&translationBoards.info(current)?.original?variants(known.get('translation.original')).map(b=>b.profile):allProfiles).map(k=>[k,profiles[k].name+'　'+profiles[k].w+' × '+profiles[k].h]),prof.id);view.setAttribute('aria-label','新画布的客户端');
 modal(copy?'复制当前画布':'新建空白画布',E('p','',copy?'同设备保留当前调整。换客户端时按新尺寸重新排版，保留全局样式，不迁移原设备的局部改动。跨端试排不代表产品已支持该平台。':'新画布会保留在“我的画布”里，原始清单不变。'),name,view,B('创建',()=>{
 const id='custom.'+uid(),d=view.value,exact=copy&&d===current.profile;let spec={id,key:id+'--'+d,profile:d,stage:copy&&(exact||!current.stage.startsWith('scroll'))?current.stage:'main'};
 const x={id,title:name.value.trim()||'未命名',group:'custom',type:'custom',custom:true,spec,parts:[],origin:'本地创建',base:copy?entry.base||entry.id:'',special:copy?entry.special:'blank',w:exact?vSize().w:profiles[d].w,h:exact?vSize().h:profiles[d].h};
 const ops=[[['copies',id],x]];if(exact)ops.push([['canvas',spec.key],clone(boardData())]);
 commit(ops,copy?'复制画布':'创建画布');closeModal();Object.assign(search,{boards:'',group:'',type:'',changed:false});left='boards';go(spec)
 },'ok wide'))
}
