// Navigation state lives only as long as this preview. It never mutates the user's account.
let exploreStates=new Map(),previewSaved,currentTopic;
function resetBrowse(){
 for(const s of exploreStates.values())clearTimeout(s.pendingRetry);exploreStates.clear();previewSaved=currentTopic=null
}
function enterBrowse(){
 if(!present||!iframeDoc.querySelector('.browsePage'))return;
 const k=current.key;
 let s=exploreStates.get(k);
 if(!s){
  s=frame.browseData(current.stage);exploreStates.set(k,s);
  if(!previewSaved){previewSaved=s.saved}
 }
 s.saved=previewSaved;
 if(current.id==='route.AreaRooms'&&currentTopic){
  if(s.topic!==currentTopic.name||s.site!==currentTopic.site){
   s.topic=currentTopic.name;s.site=currentTopic.site;s.order=0;s.chosen.clear();s.bulk=false
  }
  s.following=s.saved.has(s.site+'|'+s.topic)
 }
 paintBrowse()
}
function paintBrowse(reset=false,focus=''){
 const s=exploreStates.get(current.key);if(!s)return;
 const app=iframeDoc.querySelector('#app'),offset=app.querySelector('.browseFeed')?.scrollTop||0;
 app.innerHTML=frame.browse(s);
 for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 for(const node of demoTargets()){node.tabIndex=0;node.style.cursor='pointer';node.setAttribute('role','button')}
 const feed=app.querySelector('.browseFeed');
 if(feed)feed.scrollTop=reset?0:offset;
 if(focus){const node=app.querySelector(focus);if(node){node.focus({preventScroll:true});node.scrollIntoView({inline:'nearest',block:'nearest'})}}
}
function browseClick(n){
 const s=exploreStates.get(current.key);
 if(!s||!n.closest('.browsePage'))return false;
 const favorites=current.id==='route.FavoriteAreas',key=current.key;
 const selectSite=i=>{s.site=i;s.stage='main';paintBrowse(true,'.platform.on')};
 const endBulk=()=>{s.bulk=false;s.chosen.clear();paintBrowse()};
 const flip=k=>{if(s.chosen.has(k))s.chosen.delete(k);else s.chosen.add(k)};
 if(n.matches('.goFind'))previewTo('route.Search');
 else if(n.matches('.toFavorites'))previewTo('route.FavoriteAreas');
 else if(n.matches('.back')&&n.title==='返回'){
  if(trail.length)backPreview();else go(selectSpec(getRecord('route.Areas'),current.profile))
 }
 else if(n.matches('.sourceDialog')){
  const choices=favorites?[-1,...new Set([...s.saved].map(k=>+k.split('|')[0]))]:lib.inventory.platforms.map((_,i)=>i);
  modal('切换平台',...choices.map(i=>B(i<0?'全部平台':lib.inventory.platforms[i].name,()=>{closeModal();selectSite(i)},i===s.site?'solid wide':'wide')))
 }
 else if(n.matches('[data-bsite]'))selectSite(+n.dataset.bsite);
 else if(n.matches('.tab')){s.group=qa('.tab',n.parentNode).indexOf(n);s.stage='main';paintBrowse(true,'.tab.on')}
 else if(n.matches('.sortSwitch .opt')){s.order=qa('.opt',n.parentNode).indexOf(n);paintBrowse(true,'.opt.on')}
 else if(n.matches('.reloadBrowse,.empty .btn')){
  if(favorites){if(trail.length&&lookup(trail.at(-1).key)?.id==='route.Areas')backPreview();else previewTo('route.Areas');return true}
  s.stage='loading';paintBrowse();clearTimeout(s.pendingRetry);
  s.pendingRetry=setTimeout(()=>{if(present&&exploreStates.get(key)===s){s.stage='main';if(current.key===key)paintBrowse(true)}},500)
 }
 else if(n.matches('.zoneTile')){
  const name=n.dataset.zone;
  if(s.bulk){flip(n.dataset.zsite+'|'+name);paintBrowse()}
  else{currentTopic={name,site:Number(n.dataset.zsite)};previewTo('route.AreaRooms')}
 }
 else if(n.matches('.saveZone')){
  const change=()=>{s.following=!s.following;if(s.following){s.saved.add(s.site+'|'+s.topic)}else{s.saved.delete(s.site+'|'+s.topic)}paintBrowse(false,'.saveZone')};
  if(!s.following)change();else modal('取消关注“'+s.topic+'”？',B('取消',closeModal),B('取消关注',()=>{closeModal();change()}))
 }
 else if(n.matches('.browseBatch,.organizeZones')){s.bulk=true;paintBrowse(false,'.dropChoice')}
 else if(n.matches('.dropChoice'))endBulk();
 else if(n.matches('.card')&&s.bulk){flip(Number(n.parentElement.dataset.show));paintBrowse()}
 else if(n.matches('.pickEvery')){
  const entries=favorites?frame.zoneEntries(s).map(v=>v.site+'|'+v.name):qa('.roomSlot',iframeDoc).map(n=>+n.dataset.show);
  s.chosen=s.chosen.size===entries.length?new Set():new Set(entries);paintBrowse(false,'.pickEvery')
 }
 else if(n.matches('.confirmChoice')){
  if(!s.chosen.size){say(favorites?'请先选择分区':'请先选择直播间');return true}
  if(!favorites){say('预览已选 '+s.chosen.size+' 个直播间，未修改实际关注');endBulk()}
  else modal('从已关注移除 '+s.chosen.size+' 个分区？',B('保留',closeModal),B('移除',()=>{closeModal();for(const name of s.chosen){s.saved.delete(name)}s.site=-1;endBulk()}))
 }else return false;
 return true
}
