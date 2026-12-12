// In-memory flow for Following. Keep all authored layers outside the changeable view state.
let followSession,followAt,bootTimer;
function enterFollowingPreview(){
 clearTimeout(bootTimer);
 if(!present)return;
 if(current.id==='route.Splash'){
  bootTimer=setTimeout(()=>{if(present&&current.id==='route.Splash')go(selectSpec(getRecord('route.Initial'),current.profile))},1450);
  frame.document.body.classList.add('prototype');return
 }
 if(!iframeDoc.querySelector('.following'))return;
 frame.document.body.classList.add('prototype');
 const resumed=followAt===current.key&&followSession;
 if(!resumed){followAt=current.key;followSession=frame.followData(current.stage)}
 if(resumed&&followSession.dirty)paintFollowing();
 else frame.followMarquee()
}
function paintFollowing(reset=false){
 const app=iframeDoc.querySelector('#app'),top=app.querySelector('.followFeed')?.scrollTop||0;
 const dock=app.querySelector('.pipDock');
 app.innerHTML=frame.following(followSession);
 if(dock){app.firstElementChild.classList.add('livePage','live-pip');app.querySelector('.followFeed').before(dock)}
 for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 for(const n of demoTargets()){n.tabIndex=0;n.style.cursor='pointer';n.setAttribute('role','button')}
 const feed=app.querySelector('.followFeed');
 if(feed)feed.scrollTop=reset?0:top;
 frame.followMarquee()
}
function followingClick(n){
 if(!n.closest('.following')||!followSession)return false;
 const s=followSession;s.dirty=true;
 const items=()=>frame.followItems(s);
 if(n.matches('.followSearch')||n.textContent.includes('搜索主播')){previewTo('route.Search');return true}
 if(n.matches('.manageList')){s.bulk=true;s.picked.clear()}
 else if(n.matches('.cancelBatch')){s.bulk=false;s.picked.clear()}
 else if(n.matches('.selectAll'))s.picked=s.picked.size===items().length?new Set():new Set(items());
 else if(n.matches('.addTags,.removeTags')){
  if(!s.picked.size){say('先选中要整理的直播间。');return true}
  previewTo('ui.home.batch-tags');const doc=iframeDoc;
  const title=doc.querySelector('.panel .label .cut');if(title)title.textContent='已选 '+s.picked.size+' 个直播间';
  const chips=qa('.panel .chips .opt',doc);
  chips.forEach((x,i)=>x.classList.toggle('on',i===Number(n.matches('.removeTags'))));return true
 }
 else if(n.matches('.card')&&s.bulk){
  const id=+n.dataset.room;if(s.picked.has(id))s.picked.delete(id);else s.picked.add(id)
 }
 else if(n.matches('.card')&&s.category===2){previewTo('ui.room.details');return true}
 else if(n.matches('.card')&&s.category===1){previewTo('route.ArchivePlayer');return true}
 else if(n.matches('[data-lane]')){
  s.category=+n.dataset.lane;s.picked.clear();paintFollowing(true);return true
 }
 else if(n.matches('[data-site]')||n.textContent==='显示全部平台'){
  s.site=n.dataset.site==null?-1:+n.dataset.site;s.picked.clear();paintFollowing(true);return true
 }
 else if(n.matches('.pickSite')){
  const opt=[-1,0,1,2,3].map(i=>{
   const label=i<0?'全部平台':lib.inventory.platforms[i].name;
   return B(label,()=>{closeModal();s.site=i;s.picked.clear();paintFollowing(true)},i===s.site?'solid wide':'wide')
  });
  modal('选择关注平台',...opt);return true
 }
 else if(n.matches('.sortRoom'))s.order=1-s.order;
 else if(n.matches('.refreshList')||n.textContent==='重新加载'){
  s.stage='loading';paintFollowing();const k=followAt;
  setTimeout(()=>{if(present&&k===current.key&&s===followSession){s.stage='main';paintFollowing()}},600);return true
 }else return false;
 paintFollowing();return true
}
