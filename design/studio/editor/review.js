'use strict';
// The baseline library is embedded. Captures from the separate Flutter host load locally on demand.
const pairNotes={
 "route.LivePlay--androidDark": "两版都把弹幕放在画面下方。Neon 这张截图的画质文字紧挨弹幕设置，Astra 把两者分开，画质名按可用宽度缩短。底部发送键换成了实心纸飞机。",
 "ui.room.merged-menu--androidDark": "两版都在画质按钮下方选择清晰度和线路。Astra 把当前画质和当前线路分别高亮，将底部两项恢复操作收为一个入口。后续需复核单独恢复线路的路径。",
 "ui.chat.look--androidDark": "Neon 在预览下方放了多项区域预设。Astra 保留三个设置分组，字号、描边、速度与透明度各占一行，当前数值放在行尾。",
 "ui.room.switch--phone360": "两版都用双列封面选台。Astra 把主播名移到封面下方，保留当前房间提示。360 宽的界面只展示搜索和关闭，原版的刷新与列表切换还需核对窄屏入口。",
 "route.Popular--androidDark": "Neon 和 Astra 都用双列直播卡片和悬浮底栏。Astra 缩小了平台栏与首排封面间的留白，标题和主播各占一行。",
 "route.Areas--androidDark": "Neon 用具体游戏标志帮助识别分区，Astra 用分区简称与全名识别内容。两版都保留三列与顶部分类。新稿还需验证常用游戏能否被快速找到。",
 "route.Favorite--androidDark": "沿用 Neon 的开播、录播与未开播顺序。第二行合并平台、排序和整理，卡片默认静止并隐藏时长。",
 "route.Search--androidDark": "两版都保留搜索、平台和直播间类型筛选。Astra 把搜索范围与当前范围放在同一行，空状态说明更靠近筛选区。",
 "route.History--androidDark": "两版均区分历史记录和本地观看记录。Astra 在封面下方显示观看时间，用卡片底部细线提示进度。原图只有一条记录，卡片数量不作比较。",
 "route.ReplayArchives--androidDark": "Neon 参照停在选择平台与输入房间号的入口。Astra 展示已有回放后的搜索、日期与分类。两图所处步骤不同，应分开核对入口和列表。",
 "route.Multiview--androidDark": "Neon 处于等待选台状态，Astra 展示已有四路画面时的控制方式。蓝框标记当前选中的格子，扬声器图标单独指示声音来源。",
 "route.Settings--androidDark": "两版都将搜索放在分类上方。Astra 用右侧数字概括账号状态，分类标题下继续保留常用设置摘要，便于从列表直接定位。",
 "route.LivePlay--windows": "两版都在右侧显示弹幕。Astra 让聊天栏占比较小，并把播放按钮收在视频边界内。Neon 使用浅色主题，Astra 当前预设为深色，可切换为浅色核对。",
 "ui.room.switch--windows": "Neon 在右栏单列显示大封面。Astra 把换台区加宽为双列，保留左侧直播画面，更容易同时比较候选房间。",
 "ui.tv.settings--tv": "左侧参照来自 Linux 客户端的电视布局。Astra 保留导航、设置分类与内容三栏，当前分类同时显示勾选和焦点边框。",
 "ui.tv.playback--tv": "两版都把视频和声音设置分组。Astra 在右侧突出当前值，保留左侧的分类焦点。左图是 Linux 的电视布局，实体遥控器操作仍需单独测试。"
};
const reviewLib=lib.audit, reviewSet=new Map(boards.map((b,i)=>[b.key,i]));
let auditActive=false,reviewKey='',refType='neon',auditCursor,refSelection='',refBase='',refSource=null;
const currentReview=()=>project.reviews?.[current.key]||{};
const evidence=()=>reviewLib?.catalog?.[current.key]||{};
const realSource=()=>reviewLib?.sources?.[entry.base||entry.id]||[];
const hasRef=k=>k&&Object.hasOwn(reviewLib.pictures,k);
function setAnalysis(on){
 document.body.classList.toggle('analysis',on&&auditActive);$('auditDetails').hidden=!on||!auditActive;
 $('auditNotes').classList.toggle('on',!!on&&auditActive)
}
function toggleReview(on){
 if(!reviewLib)return;
 if(present){$('viewOnly').click();if(auditActive===on)return}if(compare)$('compare').click();
 auditActive=on;mobileOff();zoom=0;reviewKey='';
 $('auditToggle').classList.toggle('on',on);$('auditToggle').setAttribute('aria-pressed',String(on));
 $('auditTools').hidden=$('reference').hidden=!on;
 document.body.classList.toggle('auditing',on);document.body.classList.remove('auditLarge','widePair');
 $('auditToggle').title=on?'退出双图对比，单独编辑 Astra':'并排对比 Neon 6.0 与 Astra 6.3';
 setAnalysis(on);if(on){renderReview();renderRight()}
 else{refSource=null;refBase='';$('refPic').removeAttribute('src');renderSidebar();renderRight()}
 requestAnimationFrame(fitBoard)
}
const verification=lib.trace.verification;
const verifiedTotal=boards.filter(b=>verification.notes[b.key]?.active).length;
function reviewStatus(key){
 const row=project.reviews?.[key];
 return row?.status==='已复核'&&row.styleRevision!==project.styleRevision?'样式已变，待复核':row?.status
}
const localReviewed=b=>reviewStatus(b.key)==='已复核';
const reviewCounts=new WeakMap();
function localTotal(){
 const cached=reviewCounts.get(project);
 if(cached?.version===version)return cached.total;
 let total=0;
 for(const key of Object.keys(project.reviews||{})){
   if(reviewSet.has(key)&&reviewStatus(key)==='已复核')total++;
 }
 reviewCounts.set(project,{version,total});
 return total;
}
const boardLabel=b=>translationBoards.info(b)?.label||stateName[b.stage]||b.stage;
const variantLabel=b=>translationBoards.info(b)?.original?profiles[b.profile].name:profiles[b.profile].name+' · '+boardLabel(b);
function deliveryLabel(){
 const d=reviewLib.delivery||lib.translation.delivery;
 return d?'历史交付 '+d.reviewed+' / '+d.total+' 张 · 不含后续翻译稿':'未载入历史交付统计';
}
const reviewFilters=[['','全部新设计'],['translation','实时字幕与翻译'],['inspected','当前版本有效记录'],['unseen','当前版本缺少记录'],['todo','本机未复核'],['implemented','Flutter 组件已测试'],['allNew','各端场景'],['supplement','直播间'],['direct','同场景参照'],['related','关联参照'],['captured','客户端参照'],['shared','共享画面'],['unique','无重复画面'],['os','需原生复核'],['issues','有布局约束'],['review','我标记待复核'],['done','我已复核'],['host','目标平台预览'],['layout','仅模拟尺寸'],['pending',reviewLib?.sourceOnly?'未加载本地实图':'实图待采集'],['here','相同设备']];
let reviewRange='',reviewQuery='';
const reviewIndexes=new WeakMap();
const reviewProof=b=>lib.runtime?.evidence?.[b.key]||'pending';
const reviewPlatform=b=>['android','windows','linux'].includes(reviewProof(b));
let reviewEvidence;
function reviewEvidenceCounts(){
 if(reviewEvidence)return reviewEvidence;
 let totalOnOS=0,layout=0;
 for(const b of boards){
  if(reviewPlatform(b))totalOnOS++;
  else if(reviewProof(b)==='layout')layout++
 }
 return reviewEvidence={totalOnOS,layout}
}
function setReviewRange(kind,query=''){
 reviewRange=kind;reviewQuery=query.trim();reviewKey='';
}
const reviewText=new WeakMap();
function reviewSearchText(b){
 let text=reviewText.get(b);
 if(text===undefined){
  const e=reviewLib.catalog[b.key];
  const record=getRecord(b.id);
  text=[b.key,record.title,groups[record.group],profiles[b.profile].name,boardLabel(b),
    e.title,e.device,e.match,e.proof,reviewLib.pictures[e.image]?.from].join(' ').toLowerCase();
  reviewText.set(b,text);
 }
 return text
}
// Reuse the same ordered result in the picker, ledger and comparison pane.
// Static groups survive edits. Local decisions and notes that affect a
// status search must also follow undo, redo and a project replacement.
function filteredReviews(kind,query){
 const q=query.trim().toLowerCase().replace(/^#(?=\d)/,'');
 const profile=kind==='here'?current.profile:'';
 const revision=q||['todo','done','review'].includes(kind)?version:0;
 const prev=reviewIndexes.get(project);
 if(prev&&prev.revision===revision&&prev.kind===kind&&
    prev.q===q&&prev.profile===profile)return prev;
 const terms=q.split(/\s+/).filter(Boolean);
 const number=terms.length&&/^\d+$/.test(terms[0])?terms.shift():null;
 const candidates=number?[boards[Number(number)-1]].filter(Boolean):boards;
 const items=[],rank=new Map();
 for(const b of candidates){
  if(!inRange(b,kind))continue;
  if(terms.length){
   const text=reviewSearchText(b),status=reviewStatus(b.key)||'未标记';
   if(!terms.every(term=>text.includes(term)||status.includes(term)))continue
  }
  rank.set(b.key,items.length);
  items.push(b);
 }
 const result={revision,kind,q,profile,items,rank};
 reviewIndexes.set(project,result);return result
}
function inRange(b,k){
 const e=reviewLib.catalog[b.key];
 if(!e)return false;
 switch(k){
   case '':return true;
   case 'translation':return !!e.translation;
   case 'todo':return !localReviewed(b);
   case 'inspected':return !!verification.notes[b.key]?.active;
   case 'unseen':return !verification.notes[b.key]?.active;
   case 'implemented':return !!verification.notes[b.key]?.test;
   case 'here':return b.profile===current.profile;
   case 'host':return reviewPlatform(b);
   case 'layout':case 'pending':return reviewProof(b)===k;
   case 'allNew':return b.id.startsWith('detail.');
   case 'supplement':return ['player','provider','chat','playerPanel'].includes(e.reviewClass);
   case 'direct':return !!e.sameScene;
   case 'related':return !e.translation&&!e.sameScene;
   case 'captured':return !!e.native;
   case 'shared':return e.shared?.length>0;
   case 'unique':return !!e.sha&&!e.shared?.length;
   case 'os':return !!e.needSystem;
   case 'issues':return !!e.flags?.length;
   case 'review':return ['需改进','待真机','样式已变，待复核'].includes(reviewStatus(b.key));
   case 'done':return localReviewed(b);
   default:return false;
 }
}
function stepReview(d){
 const {items,rank}=filteredReviews(reviewRange,reviewQuery);
 const at=rank.get(current.key);
 if(!items.length||items.length===1&&at===0){
  say('当前范围没有其他画布，请点击序号更换筛选。');return
 }
 if(at!=null){go(items[(at+d+items.length)%items.length]);return}
 // Signing off a pending board removes it from the result. Continue from
 // its insertion point rather than restarting at the top of the queue.
 const index=reviewSet.get(current.key)??(d>0?-1:boards.length);
 let left=0,right=items.length;
 while(left<right){
  const mid=(left+right)>>>1;
  if(reviewSet.get(items[mid].key)<index)left=mid+1;else right=mid
 }
 go(items[(left+(d<0?-1:0)+items.length)%items.length])
}
function bindReview(){
 $('auditToggle').hidden=!reviewLib;
 $('auditToggle').onclick=()=>toggleReview(!auditActive);
 $('auditNotes').onclick=()=>{
  const open=document.body.classList.contains('leftOpen');
  setAnalysis(true);if(open)mobileOff();else mobile('left',$('auditNotes'))
 };
 $('auditNext').onclick=()=>stepReview(1);$('auditPrev').onclick=()=>stepReview(-1);
 $('auditNumber').onclick=jumpReview;
 $('wideAudit').onclick=()=>{mobileOff();document.body.classList.toggle('auditLarge');$('wideAudit').textContent=document.body.classList.contains('auditLarge')?'收起':'扩大对比';fitBoard()};
 $('auditMode').onchange=e=>{refType=e.target.value;if(refType==='user'&&!currentReview().photo){refType='neon';e.target.value=refType;$('newRef').click();return}reviewKey='';renderReview()};
 $('editAstra').onclick=()=>toggleReview(false);
 $('tryAstra').onclick=()=>$('viewOnly').click();
 const choices=[
  ['translation.original--sheet01','翻译原稿'],['translation.live--androidDark','直播字幕'],['translation.settings--ipad','翻译设置'],
  ['route.LivePlay--androidDark','竖屏直播间'],['ui.room.merged-menu--androidDark','画质与线路'],['ui.chat.look--androidDark','弹幕设置'],
  ['ui.room.switch--phone360','换台列表'],['route.Popular--androidDark','热门直播'],['route.Areas--androidDark','直播分区'],
  ['route.Favorite--androidDark','我的关注'],['route.Search--androidDark','搜索'],['route.History--androidDark','观看记录'],
  ['route.ReplayArchives--androidDark','直播回放'],['route.Multiview--androidDark','多画面'],['route.Settings--androidDark','手机设置'],
  ['route.LivePlay--windows','桌面直播间'],['ui.room.switch--windows','桌面换台'],['ui.tv.settings--tv','电视设置'],['ui.tv.playback--tv','电视播放设置']
 ];
 opts($('pairJump'),[['','常用界面'],...choices.filter(([k])=>lookup(k)&&(reviewLib.catalog[k]?.translation||hasRef(reviewLib.catalog[k]?.image)))],'');
 $('pairJump').onchange=e=>{const b=lookup(e.target.value);if(b){setReviewRange('');refType='neon';go(b)}else paneTitle()};
 $('refPic').onerror=()=>{if(!auditActive||!$('refPic').hasAttribute('src'))return;$('refPic').hidden=true;$('noRef').hidden=false;$('noRef').textContent='参照图载入失败，请从图库重新选择。';$('enlarge').disabled=true};

 $('enlarge').onclick=$('refPic').onclick=enlargeReference;
 $('pickEvidence').onclick=pictureList;
 $('addRef').onclick=()=>$('newRef').click();$('newRef').onchange=e=>{const file=e.target.files[0];e.target.value='';if(file)attachRef(file)};
 $('modal').addEventListener('close',()=>{
   if($('modal').open)return;
   dialogThumbs.reset();$('modal').classList.remove('auditModal');$('modalBody').replaceChildren();
 });

}
function paneTitle(){
 const {w,h}=vSize(),room=w>=h;
 document.body.classList.toggle('widePair',room);
 const proof=$('proofView'),hasProof=runtimePlatforms(lib.runtime?.items?.[current.key]).length>0,hasFrame=!!lib.runtime?.previews?.[current.key];
 const badge=hasProof?'实图':hasFrame?'预览':lib.audit.sourceOnly?'未载入':lib.runtime?.stale&&!evidence().translation?'待重取':'待采集';
 proof.lastChild.textContent=badge;
 proof.setAttribute('aria-label','Flutter 实图 · '+badge);
 proof.title=hasProof?'Neon、设计稿与 Flutter 组件运行图':hasFrame?'Flutter 桌面渲染预览 · 待核对':'Flutter 实图'+badge+' · 查看说明和逐图进度';
 const item=$('pairJump');item.value=[...item.options].some(x=>x.value===current.key)?current.key:'';
 const translation=translationBoards.info(current);
 $('astraKind').textContent=entry.custom?'自建画布':translation?.original?
   (!compare&&Object.keys(boardData()).length?'原稿编辑':'翻译原稿'):
   compare?'新稿底图':translation?'翻译适配':'新设计';
 const d=variantLabel(current)+' · '+w+' × '+h;
 $('designLabel').textContent=d;$('designLabel').title=d;
 }
function bigModal(t,...items){$('modal').classList.add('auditModal');modal(t,...items);$('modalBody').scrollTop=0}
function renderReference(){
 const ev=evidence(),personal=currentReview(),photo=$('refPic'),msg=$('noRef'),caption=$('refLabel');
 if(refType==='user'&&!personal.photo)refType='neon';
 $('auditMode').options[0].textContent=ev.translation&&!personal.ref?'翻译设计稿':'Neon 6.0';
 $('auditMode').value=refType;msg.hidden=true;
 // Reuse the displayed bitmap across profiles and review edits. Read a
 // packed image only when changing the actual source, never on a label change.
 function showPhoto(source,read){
   if(source!==refSource||!refBase){
     refBase=read();refSource=source;photo.src=refBase
   }
   photo.hidden=false;$('enlarge').disabled=false
 }
 $('refVersion').textContent='Neon 6.0';$('refKind').textContent='暂无配图';caption.title='';
 photo.alt='';
 const fail=t=>{
   refSource=null;refBase='';photo.hidden=true;photo.removeAttribute('src');
   $('enlarge').disabled=true;msg.hidden=false;msg.textContent=t
 };
 refSelection=hasRef(personal.ref)?personal.ref:ev.image;
 const pic=hasRef(refSelection)?reviewLib.pictures[refSelection]:null;
 if(refType==='user'&&personal.photo){showPhoto(project.images[personal.photo],()=>project.images[personal.photo]);caption.textContent='我的参照  ·  仅本机项目'}
 else if(ev.translation&&!pic){
   const tr=translationBoards.info(current);
   const label='翻译原稿 0'+(tr.ref+1)+' · '+profiles['sheet0'+(tr.ref+1)].name.split(' · ').pop();
   showPhoto(tr.ref,()=>lib.translation.images[tr.ref]);
   caption.textContent=caption.title=photo.alt=label;
   $('refVersion').textContent='Astra 6.3';$('refKind').textContent=tr.original?'归档原图':'设计参照';
   return;
 }
 else if(pic){
  showPhoto(pic,()=>pic.data)
 }else{
  const it=realSource()[0];caption.textContent='Neon 6.0  ·  源码对照';if(reviewLib.sourceOnly){fail('当前为源码工作区。请添加本机参照，或使用 --evidence 载入已归档的图像。');return}
  fail('缺少对应截图，暂不判断像素差异。\n\n'+(it?(it.path.split('/').pop()+'  ·  L'+it.line+'\n\n'+it.code.split('\n').slice(0,7).join('\n')):'可在图库手动选择或添加本机截图。'));return
 }
 const personalView=refType==='user'&&personal.photo;
 $('refVersion').textContent=personalView?'我的参照':'Neon 6.0';
 $('refKind').textContent=personalView?'本机图片':personal.ref?'手动配对':ev.match||'原版参照';
 if(!personalView)caption.textContent=pic.from+' · '+pic.label;
 caption.title=photo.alt=caption.textContent;
}
function enlargeReference(){
 if(!refBase)return;const img=E('img','evidenceFull');img.src=refBase;img.alt=$('refLabel').textContent;img.onclick=()=>img.classList.toggle('actual');
 bigModal('参照图 · 点击切换原始尺寸',E('div','eNote',img.alt),img)
}
function reviewChange(name,v,t){
 if(name==='status'&&v==='未标记')v=undefined;
 const ops=[[['reviews',current.key,name],v||undefined]];
 if(name==='status')ops.push([['reviews',current.key,'styleRevision'],v==='已复核'?project.styleRevision:undefined]);
 commit(ops,t);reviewKey='';renderReview()
}
function photoUsedElsewhere(photo,key){
 if(Object.entries(project.reviews).some(([id,r])=>id!==key&&r.photo===photo))return true;
 for(const canvas of Object.values(project.canvas)){
   for(const layers of [canvas.layers,canvas.added]){
     if(layers&&Object.values(layers).some(layer=>layer.src===photo))return true
   }
 }
 return false
}
async function attachRef(file){
 const key=current.key,owner=project;
 try{
  if(!['image/webp','image/jpeg','image/png'].includes(file.type)||file.size>12*1024*1024)throw Error('请选择不超过 12 MB 的 PNG、JPEG 或 WebP');
  const url=await new Promise((yes,no)=>{const r=new FileReader();r.onload=()=>yes(r.result);r.onerror=no;r.readAsDataURL(file)});
  const im=new Image();im.src=url;await im.decode();if(!im.width||im.width*im.height>35000000)throw Error('图片尺寸超出范围');
  if(key!==current.key||owner!==project)return;
  const k='image_'+uid(),last=currentReview().photo;
  const ops=[[['images',k],url],[['reviews',key,'photo'],k]];if(last&&!photoUsedElsewhere(last,key))ops.push([['images',last],undefined]);
  commit(ops,'更新对照截图');refType='user';reviewKey='';renderReview();say('已加入当前画布，导出项目时将包含这张截图。')
 }catch(e){say(e.message||'图片读取失败')}
}
// Keep each picker bounded even at the end of the 10k-board catalogue.
// The active selection and current page are independent until a row is chosen.
function reviewBrowser({title,scope,placeholder,options,range,query,find,render,grid=false,reset}){
 const root=E('div','reviewBrowser'),row=E('div','eNav'),q=E('input'),filter=E('select');
 const pager=E('div','reviewPager'),status=E('span','eNote'),list=E('div',grid?'neonGrid':'eList');
 const prev=B('上一页',()=>draw(start-size,prev)),next=B('下一页',()=>draw(start+size,next));
 const size=grid?24:48;
 let items=[],selected=-1,start=0,prior;
 q.type='search';q.placeholder=placeholder;q.setAttribute('aria-label',placeholder);q.value=query;
 opts(filter,options,range);filter.setAttribute('aria-label',scope);
 status.setAttribute('role','status');status.setAttribute('aria-atomic','true');
 list.setAttribute('role','group');list.setAttribute('aria-label',title+'结果');
 row.append(q,filter);if(reset)row.append(reset);
 if(grid)list.setAttribute('aria-description','选择后仅替换当前画布的参照图');
 pager.append(prev,status,next);root.append(row,pager,list);
 function draw(offset,trigger){
  start=Math.max(0,Math.min(offset,Math.floor(Math.max(0,items.length-1)/size)*size));
  const end=Math.min(items.length,start+size);
  if(grid)dialogThumbs.reset();
  const fragment=document.createDocumentFragment();
  let active;
  for(let i=start;i<end;i++){
   const button=render(items[i],filter.value,q.value);
   if(i===selected){
    button.classList.add('on');button.setAttribute('aria-current','true');active=button
   }
   fragment.append(button)
  }
  if(!items.length){
   const clear=B('清除筛选',()=>{q.value='';filter.value='';refresh();q.focus()},'solid');
   fragment.append(E('div','eNote',grid?'没有匹配的参照图':'没有匹配的画布'));
   if(q.value||filter.value)fragment.append(clear)
  }
  list.replaceChildren(fragment);list.scrollTop=0;
  prev.disabled=start===0;next.disabled=end>=items.length;
  status.textContent=items.length?(start+1)+'–'+end+' / '+items.length+' 张':'0 张';
  if(active&&!trigger){
   const top=active.getBoundingClientRect().top-list.getBoundingClientRect().top;
   if(top+active.offsetHeight>list.clientHeight)list.scrollTop=Math.max(0,top-6)
  }
  if(trigger?.disabled)(trigger===next?prev:next).focus({preventScroll:true})
 }
 function refresh(){
  const key=JSON.stringify([filter.value,q.value]);
  if(prior===key)return;
  prior=key;
  ({items,selected}=find(filter.value,q.value));
  draw(Math.floor(Math.max(0,selected)/size)*size)
 }
 q.oninput=e=>{if(!e.isComposing)refresh()};
 q.oncompositionend=filter.onchange=refresh;
 q.onkeydown=e=>{
  if(e.key==='Enter'&&!e.isComposing&&items.length===1){e.preventDefault();list.querySelector('button')?.click()}
 };
 root.addEventListener('keydown',e=>{
  if(e.isComposing||e.target===filter||e.altKey||e.ctrlKey||e.metaKey)return;
  if(e.key==='PageUp'||e.key==='PageDown'){
   e.preventDefault();
   const forward=e.key==='PageDown',jump=forward?next:prev;
   if(jump.disabled)return;
   const inList=list.contains(e.target);
   jump.click();
   if(inList)list.querySelector(forward?'button:first-child':'button:last-child')?.focus();
   else if(e.target===q)q.focus({preventScroll:true})
  }
 });
 bigModal(title,root);refresh();
 // Opening a picker with a touch pointer should not summon the keyboard.
 if(matchMedia('(pointer:fine)').matches){q.focus({preventScroll:true});q.select()}
}
function jumpReview(){
 reviewBrowser({
  title:'逐张核对',scope:'逐张核对范围',placeholder:'序号、设备、状态或 ID，空格组合',
  options:reviewFilters,range:reviewRange,query:reviewQuery,
  find(kind,value){
   const {items,rank}=filteredReviews(kind,value);
   return {items,selected:rank.get(current.key)??-1}
  },
  render(b,kind,value){
   const e=reviewLib.catalog[b.key],rec=getRecord(b.id);
   const label=String(reviewSet.get(b.key)+1).padStart(4,'0')+'　'+rec.title+' · '+variantLabel(b)+'　'+(reviewStatus(b.key)||e.match||'源码');
   return B(label,()=>{setReviewRange(kind,value);closeModal();go(b);setAnalysis(true)})
  }
 })
}
// Index only descriptions. Reading item.data here would unpack every image.
let pictureIndex;
function pictureList(){
 pictureIndex??=Object.entries(reviewLib.pictures).map(([key,item])=>({
  key,item,text:[key,item.label,item.from].join(' ').toLowerCase()
 }));
 const sources=[...new Set(pictureIndex.map(x=>x.item.from))];
 reviewBrowser({
  title:'参照图库',scope:'参照图来源',placeholder:'按页面、设备或文件名查找',
  grid:true,options:[['','全部来源'],...sources.map(t=>[t,t])],range:'',query:'',
  reset:B(evidence().translation?'恢复翻译原稿':'恢复默认配对',()=>{
   refType='neon';closeModal();reviewChange('ref',undefined,'恢复默认参照')
  },'solid'),
  find(source,value){
   const terms=value.trim().toLowerCase().split(/\s+/).filter(Boolean);
   const items=pictureIndex.filter(x=>(!source||x.item.from===source)&&terms.every(t=>x.text.includes(t)));
   return {items,selected:refType==='user'?-1:items.findIndex(x=>x.key===refSelection)}
  },
  render({key,item}){
   const button=B('',()=>{refType='neon';closeModal();reviewChange('ref',key,'手动匹配 Neon 截图')});
   const img=E('img');img.alt='';dialogThumbs.add(img,()=>item.data);
   button.append(img,E('span','',item.label),E('small','eNote',item.from));return button
  }
 })
}
function reviewedBoardInfo(p,title,ev,r){
 const n=verification.notes[current.key],local=Boolean(r.ref||refType==='user'||Object.keys(boardData()).length||theme!=='default');
 const box=E('div','comparisonRecord'),scope=E('div','scopeRow progressButtons');
 function scopeTo(part){
  const first=boards.find(b=>inRange(b,part));
  if(!first){say('这个范围没有画布');return}
  setReviewRange(part===reviewRange&&!reviewQuery?'':part);
  if(reviewRange)go(first);else renderReview()
 }
 const tally=(label,num,tag)=>B(label+' '+num,()=>scopeTo(tag),reviewRange===tag?'on':'');
 const reviewed=localTotal();
 scope.append(tally('已复核',reviewed,'done'),tally('待复核',boards.length-reviewed,'todo'));
 box.append(B('本机复核　'+reviewed+' / '+boards.length+'　›',()=>showOriginal('ledger'),'openLedger'),scope,
   E('div','quiet',deliveryLabel()),E('div','quiet','当前版本有效记录 '+verifiedTotal+' 张'));
 if(n){
  box.append(E('b',n.active&&!local?'':'needs',!n.active?reviewLib.sourceOnly?(n.archived?'交付稿记录 · 本机证据未载入':'待建立交付记录'):'版本已变化，待复核':local?'当前有改动，以下为交付稿记录':'已看原图和改稿 · #'+n.no));
  if(n.limit)box.append(E('div','quiet',n.limit));
  if(!n.active)box.append(E('div','quiet','历史交付稿备注'));
  box.append(E('p','observation',n.observation),E('p','decision',n.decision));
  if(current.id==='ui.record.max-size')box.append(E('p','quiet','当前版本提供 5 档容量，手动输入 1 至 1,048,576 MiB。仅开启自动清理后生效。'));
  box.append(E('div','quiet',(n.test?'Flutter 组件测试通过':n.client.length?'组件待测':'Flutter 待实现')+(lib.trace.clientScreens?.[current.id]?' · 已关联应用源码，待运行核对':' · 待关联应用源码')))
 }else box.append(E('div','quiet',ev.translation?'翻译设计参照 · 待逐图与客户端核对':'本图待逐图查看 · Flutter 待实现'));
 const rt=lib.runtime?.items?.[current.key];
 const run=lib.wallRun;
 if(run && current.id==='route.Multiview' && current.key.startsWith('route.Multiview--windows')){
   const keys=Object.keys(run.frames);
   const first=keys.find(k=>run.frames[k].board===current.key);
   if(first)box.append(B('Windows 播放实图 · '+keys.length+' 张',()=>openFramePreview(first,run),'openLedger'))
 }
 if(lib.runtime?.previews?.[current.key])box.append(B('Flutter 渲染预览 · 待核对',()=>openFramePreview(current.key),'openLedger'));
 if(runtimePlatforms(rt).length)box.append(B('实图对照 · '+runtimePlatforms(rt).map(id=>({android:'Android',windows:'Windows',linux:'Linux'})[id]).join(' ＋ '),()=>openRuntime(),'openLedger'));
 const tools=E('div','scopeRow reviewLinks');
 tools.append(B('画布与代码',()=>showOriginal('binding')),B('接入方案',()=>showOriginal('roadmap')));box.append(tools);
 p.insertBefore(box,title)
}
function renderReview(){
 if(!auditActive)return;
 const ev=evidence(),r=currentReview(),idx=reviewSet.get(current.key);
 const status=reviewStatus(current.key);
 const stamp=JSON.stringify([current.key,r.ref,r.photo,status,project.styleRevision,reviewRange,reviewQuery,refType,theme,!!Object.keys(boardData()).length]);
 if(stamp===reviewKey){paneTitle();const note=$('auditDetails').querySelector('textarea');if(note&&document.activeElement!==note)note.value=project.notes[current.key]||'';fitBoard();return}reviewKey=stamp;
 const p=$('auditDetails'),line=E('div','meter'),span=E('span');
 $('auditNumber').textContent=idx==null?'自建画布':(idx+1)+' / '+boards.length;
 $('auditNumber').setAttribute('aria-label','跳转画布编号 · '+$('auditNumber').textContent);
 $('wideAudit').textContent=document.body.classList.contains('auditLarge')?'收起':'扩大对比';paneTitle();renderReference();
 const title=E('h3','',ev.title||entry.title),desc=E('p','',ev.reason||'自建画布可绑定本机参照。');
 const divider=E('div','auditBadge',ev.verdict||'自行对照');span.style.width=100*localTotal()/boards.length+'%';line.title='内置画布本机复核比例';line.append(span);
 p.replaceChildren(divider,title,E('div','quiet',ev.device||prof.name),desc);
 const section=(name,text)=>{p.append(E('h4','',name),E('p','',text))};
 const scope=E('div','scopeRow'),show=B('直播间',()=>{setReviewRange(reviewRange==='supplement'&&!reviewQuery?'':'supplement');if(!inRange(current,reviewRange))stepReview(1);else renderReview()},reviewRange==='supplement'?'on':''),pick=B('筛选',jumpReview);
 const more=B('各端场景',()=>{setReviewRange(reviewRange==='allNew'&&!reviewQuery?'':'allNew');if(!inRange(current,reviewRange))stepReview(1);else renderReview()},reviewRange==='allNew'?'on':'');
 scope.append(more,pick,show,B('代码与覆盖',()=>showOriginal()));p.prepend(scope);
 if(reviewRange||reviewQuery){
  const {items,rank}=filteredReviews(reviewRange,reviewQuery),num=rank.get(current.key);
  const name=reviewFilters.find(([id])=>id===reviewRange)?.[1]||'全部新设计';
  const query=reviewQuery?' · “'+reviewQuery+'”':'';
  const where=num==null?'当前不在结果内 · 余 '+items.length+' 张':(num+1)+' / '+items.length;
  const scopeInfo=E('div','reviewScope');
  scopeInfo.append(E('span','quiet',name+query+' · '+where),
    B('清除筛选',()=>{setReviewRange('');renderReview()}));
  p.insertBefore(scopeInfo,divider)
 }
 if(ev.planned){
  const method=E('div','evidenceLevel'+(ev.sameScene?' matched':''));method.append(E('strong','',personalEvidence()),E('p','',r.ref||refType==='user'?'当前使用个人选择的参照。以下结论来自交付稿。':ev.proof));
  function personalEvidence(){return r.ref||refType==='user'?'个人配对':ev.match}
  p.insertBefore(method,desc)
 }
 if(idx!=null)reviewedBoardInfo(p,title,ev,r);
 if(!verification.notes[current.key]&&pairNotes[current.key]&&!r.ref&&refType==='neon')section('两版差异 · 默认画面',pairNotes[current.key]);
 if(ev.action)section('布局与操作',ev.action);
 const design=lib.inventory.plans[current.key];if(design){p.append(E('div','quiet','原版定位 · '+design.source.split('/').at(-1)+'  L'+design.line+(design.method?'  ·  '+design.method:'')))}
 if(ev.shared?.length){
   const sh=E('div','scopeRow');section('画面相同的入口','本次出图与以下编号内容一致。每张仍可独立编辑，修改后请重新核对。');for(const i of ev.shared)sh.append(B('#'+i,()=>go(boards[i-1])));p.append(sh)
 }
 if(ev.sha)p.append(E('div','quiet','本次截图 SHA-256  ·  '+ev.sha.slice(0,14)));
 if(ev.sourceKey&&lookup(ev.sourceKey))p.append(B('定位原参照画布',()=>{setReviewRange('');go(lookup(ev.sourceKey))},'wide'));
 if(ev.match&&ev.match.includes('同组'))p.append(E('p','quiet','同组截图用于比较导航和分区。具体开关以源码为准。'));
 if(ev.check)section('复核要点',ev.check);

 if(ev.layers)p.append(E('div','quiet','默认画布自动检查 · '+ev.layers+' 个图层，'+ev.tested+' 处纯色文字对比。'+(ev.now?.length?'需检查 '+ev.now.join('、'):'规则未报异常。')+'手动修改后需复查。'));
 if(realSource().length)p.append(B('查看源码  ↗  L'+realSource()[0].line,showOriginal));
 p.append(E('hr'),E('h4','','本图审阅'));if(idx!=null)p.append(line);
 if(status==='样式已变，待复核')p.append(E('p','quiet','全局配色或共享样式已变更。请核对当前画面，再标记为已复核。'));
 const st=E('select');st.setAttribute('aria-label','审阅状态');
 opts(st,['未标记','需改进','待真机','已复核'].map(t=>[t,t]),status||'未标记');
 if(status==='样式已变，待复核'){
   const stale=new Option(status,'',true,true);stale.disabled=true;st.prepend(stale);st.selectedIndex=0
 }
 st.onchange=()=>reviewChange('status',st.value,'设置审阅状态');
 const memo=E('textarea');memo.rows=3;memo.placeholder='写下要修改的地方…';memo.setAttribute('aria-label','画布审阅备注');memo.value=project.notes[current.key]||'';
 const key=current.key;memo.oninput=()=>commit([[['notes',key],memo.value||undefined]],'编辑审阅备注',true);
 p.append(st,memo,B('浏览全部画布与筛选',jumpReview));
 if(r.ref)p.append(B('恢复自动匹配',()=>{refType='neon';reviewChange('ref',null,'恢复自动配对')}));
 if(r.photo)p.append(B('移除我的参照',()=>{const ops=[[['reviews',key,'photo'],undefined]];if(!photoUsedElsewhere(r.photo,key))ops.push([['images',r.photo],undefined]);commit(ops,'移除对照图');refType='neon';reviewKey='';renderReview()}));
 p.append(B('核对范围与限制',()=>bigModal('本次核对范围',...reviewLib.summary.map(t=>E('p','',t)))),E('div','quiet','修改随项目保存。Neon 参照和原始代码均只读。'));p.scrollTop=0
}
