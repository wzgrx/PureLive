// Keep the focused slot, source and audible room distinct within preview.
const multiStates=new Map();
const viewCapacity=layout=>layout==='single'?1:layout==='duo'?2:4;
function enterMulti(){
 if(!present||current.id!=='route.Multiview')return;
 const s=multiStates.get(current.key);
 if(s)redrawMulti(s);else multiStates.set(current.key,frame.viewingData(current.stage))
}
function redrawMulti(s,focus='',reset=false){
 const app=iframeDoc.querySelector('#app'),scrolled=app.querySelector('.pickScroll')?.scrollTop||0;
 app.innerHTML=frame.viewing(s);
 for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 for(const node of demoTargets()){node.tabIndex=0;node.style.cursor='pointer';node.setAttribute('role','button')}
 const list=app.querySelector('.pickScroll');if(list)list.scrollTop=reset?0:scrolled;
 const node=focus?app.querySelector(focus):null;
 if(node){node.focus({preventScroll:true});node.scrollIntoView({block:'nearest',inline:'nearest'})}
}
function exitMultiFull(){
 const s=multiStates.get(current.key);
 if(!s?.full||current.id!=='route.Multiview')return false;
 s.full=false;redrawMulti(s,'.expandViewing');return true
}
function multiClick(n){
 if(current.id!=='route.Multiview'||!n.closest('.multi63'))return false;
 const s=multiStates.get(current.key),cap=viewCapacity(s.layout);
 const layout=l=>{
  if(l==='single'&&s.active>0){
   const a=s.active;[s.rooms[0],s.rooms[a]]=[s.rooms[a],s.rooms[0]];
   if(s.sound===a)s.sound=0;else if(s.sound===0)s.sound=-1
  }
  s.layout=l;
  const max=viewCapacity(l);
  if(s.active>=max)s.active=0;
  if(s.sound>=max)s.sound=-1;
  redrawMulti(s,'.modeStrip .on')
 };
 const select=i=>{
  const old=s.rooms.indexOf(i),at=s.active;
  if(old!==at){
   if(old!==-1){
    if(s.sound===old)s.sound=at;
    else if(s.sound===at)s.sound=old<cap?old:-1;
    s.rooms[old]=s.rooms[at]
   }
   s.rooms[at]=i
  }
  s.query='';redrawMulti(s,'.active',true)
 };
 if(n.matches('.cell')){s.active=+n.dataset.slot;if(s.rooms[s.active]===null)s.full=false;redrawMulti(s,'.active')}
 else if(n.matches('[data-candidate]'))select(+n.dataset.candidate);
 else if(n.matches('.modeStrip .opt'))layout(['single','duo','grid','floating'][qa('.opt',n.parentNode).indexOf(n)]);
 else if(n.matches('.moreLayouts')){
  const labels=['单画面',prof.w<600?'上下双画面':'左右双画面','四宫格','主画面与三个副画面'];
  modal('画面布局',...labels.map((title,i)=>B(title,()=>{closeModal();layout(['single','duo','grid','floating'][i])},'wide')))
 }else if(n.matches('.sourceChoice .opt')){
  s.source=qa('.opt',n.parentNode).indexOf(n);s.query='';redrawMulti(s,'.sourceChoice .on',true)
 }else if(n.matches('.expandViewing,.fullPick')){
  s.full=n.matches('.expandViewing')&&!s.full;
  redrawMulti(s,s.full?'.expandViewing':'.active')
 }else if(n.matches('.pickAudio')){
  const options=s.rooms.slice(0,cap).map((r,i)=>[r,i]).filter(([r])=>r!==null);
  modal('声音来源',...options.map(([r,i])=>B((i+1)+' 号 · '+iframeDoc.querySelector('[data-slot="'+i+'"] .cellLabel .cut')?.textContent,()=>{closeModal();s.sound=i;redrawMulti(s,'.pickAudio')},s.sound===i?'wide solid':'wide')),B('全部静音',()=>{closeModal();s.sound=-1;redrawMulti(s,'.pickAudio')},'wide'))
 }else if(n.matches('.searchbox')){
  const input=E('input');input.type='search';input.value=s.query;input.placeholder='主播、标题或房间号';
  const filter=()=>{s.query=input.value.trim();closeModal();redrawMulti(s,'.searchbox',true)};
  input.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing){e.preventDefault();filter()}};
  modal('查找直播间',input,B('查找',filter,'solid'));input.focus()
 }else if(n.matches('.empty .btn')){s.query='';redrawMulti(s,'.searchbox',true)}
 else if(n.matches('.displayPrefs'))previewTo('ui.multi.settings');
 else if(n.matches('.viewSettings')){
  const clear=B('移除此格画面',()=>{closeModal();s.rooms[s.active]=null;if(s.sound===s.active)s.sound=-1;s.full=false;redrawMulti(s,'.active')},'wide');
  modal('第 '+(s.active+1)+' 格',B('为这一格选台',()=>{closeModal();s.full=false;redrawMulti(s,'.searchbox')},'wide'),...s.rooms.slice(0,cap).flatMap((r,i)=>i===s.active?[]:[B('和第 '+(i+1)+' 格交换',()=>{
   closeModal();const a=s.active;[s.rooms[i],s.rooms[a]]=[s.rooms[a],s.rooms[i]];
   if(s.sound===i)s.sound=a;else if(s.sound===a)s.sound=i;
   s.active=i;redrawMulti(s,'.active')
  },'wide')]),clear)
 }else return false;
 return true
}
