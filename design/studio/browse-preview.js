// Navigation state lives only as long as this preview. It never mutates the user's account.
let exploreStates=new Map(),previewSaved,currentTopic;
function resetBrowse(){
 ytPreviewFollows63.clear();for(const s of exploreStates.values())clearTimeout(s.pendingRetry);exploreStates.clear();previewSaved=currentTopic=null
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
   clearTimeout(s.pendingRetry);s.stage=current.stage;s.guestReason='';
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
 for(const tile of app.querySelectorAll('.zoneTile[data-zone]'))bindZoneMenu63(tile,s);
 const feed=app.querySelector('.browseFeed');
 if(feed){
  const paged=current.id==='route.Areas'&&frame.zonePaged63(s),pageKey=frame.zoneKey63(s);
  feed.scrollTop=reset?(paged?s.zoneOffsets[pageKey]||0:0):offset;
  if(paged){
   const key=current.key,group=s.group,site=s.site;
   let prior=feed.scrollTop;
   feed.onscroll=()=>{
    if(!feed.isConnected||current.key!==key||group!==s.group||site!==s.site)return;
    const down=feed.scrollTop>prior;
    prior=s.zoneOffsets[pageKey]=feed.scrollTop;
    if(down&&feed.scrollHeight-prior-feed.clientHeight<96&&feed.querySelector('.zoneMore63')){
     s.zonePages[pageKey]=(s.zonePages[pageKey]||1)+1;
     paintBrowse()
    }
   }
  }
 }
 if(focus){const node=app.querySelector(focus);if(node){node.focus({preventScroll:true});node.scrollIntoView({inline:'nearest',block:'nearest'})}}
}
function browseBack63(){
 const s=exploreStates.get(current?.key);
 if(!s||!iframeDoc.querySelector('.browsePage'))return false;
 if(s.bulk){s.bulk=false;s.chosen.clear();paintBrowse(false,'.organizeZones,.browseBatch');return true}
 if(s.zoneQuery){s.zoneQuery='';paintBrowse(true,'.goFind');return true}
 return false
}
function bindZoneMenu63(tile,s){
 const key=current.key,name=tile.dataset.zone,identity=tile.dataset.zoneId;
 const active=()=>present&&tile.isConnected&&current?.key===key&&exploreStates.get(key)===s&&!s.bulk;
 const saved=s.saved.has(identity);
 tile.setAttribute('aria-label',name+(tile.dataset.special?' · 官方专题':'')+(saved?' · 已关注':''));
 if(s.bulk)return;
 let timer,point,consumed=false;
 const reset=()=>{clearTimeout(timer);point=null};
 const toggle=()=>{
  if(!active()||consumed)return;
  consumed=true;reset();
  const change=()=>{
   if(!active()||saved!==s.saved.has(identity))return;
   if(saved)s.saved.delete(identity);else s.saved.add(identity);
   paintBrowse();
   const tiles=qa('.zoneTile[data-zone]',iframeDoc);
   const next=tiles.find(n=>n.dataset.zoneId===identity)||tiles[0]||
    iframeDoc.querySelector('.empty .btn,.goFind');
   if(next)demoFocus(next)
  };
  if(!saved){change();return}
  modal('取消关注“'+name+'”？',B('取消',()=>{closeModal();consumed=false;if(active())demoFocus(tile)}),
   B('取消关注',()=>{closeModal();change()}))
 };
 tile.onpointerdown=e=>{
  reset();consumed=false;
  if(!e.isPrimary||e.button!==0)return;
  point=[e.clientX,e.clientY];timer=setTimeout(toggle,540)
 };
 tile.onpointermove=e=>{
  if(point&&Math.hypot(e.clientX-point[0],e.clientY-point[1])>9)reset()
 };
 tile.onpointerup=tile.onpointerleave=tile.onpointercancel=reset;
 tile.oncontextmenu=e=>{e.preventDefault();toggle()};
 tile.onkeydown=e=>{
  if(e.key==='ContextMenu'||e.key==='F10'&&e.shiftKey){
   e.preventDefault();e.stopPropagation();if(!e.repeat){consumed=false;toggle()}
  }
 };
 tile.addEventListener('click',e=>{
  if(consumed){e.stopPropagation();e.preventDefault();consumed=false}
 },true)
}
function previewCcSpecial63(name,id){
 modal(name+' · 官方专题',E('p','','客户端将在浏览器中打开 CC 官方专题。Studio 仅展示公开地址。'),
   E('p','','https://cc.163.com/'+id+'/?open=blizzardtv&from=8382&platform=ds'),B('返回',closeModal))
}
function browseClick(n){
 const s=exploreStates.get(current.key);
 if(!s||!n.closest('.browsePage'))return false;
 const favorites=current.id==='route.FavoriteAreas',key=current.key;
 const selectSite=i=>{
  clearTimeout(s.pendingRetry);s.guestReason='';
  if(s.site!==i){
   s.siteViews??=new Map();
   if(current.id==='route.Areas')s.siteViews.set(s.site,{group:s.group,zoneQuery:s.zoneQuery||''});
   const prior=s.siteViews.get(i);s.group=prior?.group??0;s.zoneQuery=prior?.zoneQuery??''
  }
  s.site=i;s.stage='main';paintBrowse(true,'.platform.on')
 };
 const endBulk=()=>{s.bulk=false;s.chosen.clear();paintBrowse()};
 const flip=k=>{if(s.chosen.has(k))s.chosen.delete(k);else s.chosen.add(k)};
 if(n.matches('.guestExamples63')){
  const areas=current.id==='route.Areas';
  const example=(title,stage,reason='')=>B(title,()=>{
   closeModal();if(!present||key!==current.key||exploreStates.get(key)!==s)return;
   clearTimeout(s.pendingRetry);s.stage=stage;s.guestReason=reason;
   if(areas){s.group=0;s.zoneQuery=''}
   paintBrowse(true,stage==='main'?'.guestExamples63':'.empty .btn');
   if(areas&&reason==='等待分区图'){
    const site=s.site;
    s.pendingRetry=setTimeout(()=>{
     if(exploreStates.get(key)!==s||s.site!==site||s.stage!=='main'||s.guestReason!==reason)return;
     s.guestReason='分区图已更新';
     if(!present||key!==current.key)return;
     // Replace art in place. Updating a late thumbnail must not scroll
     // the shelf or move keyboard focus back to the example button.
     const template=iframeDoc.createElement('template');
     template.innerHTML=frame.browse(s);
     const items=new Map(Array.from(template.content.querySelectorAll('[data-zone]'),
       tile=>[tile.dataset.zoneId,tile.querySelector('.zoneArt')]));
     const root=iframeDoc.querySelector('#app');
     for(const tile of root.querySelectorAll('[data-zone]')){
      const art=items.get(tile.dataset.zoneId);
      if(!art)continue;
      for(const img of art.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
      tile.querySelector('.zoneArt')?.replaceWith(art)
     }
     const status=template.content.querySelector('.arEnd .muted');
     if(status)root.querySelector('.arEnd .muted')?.replaceWith(status)
    },1600)
   }
   if(stage==='loading'){
    // Show the four-second state immediately in the offline example.
    const site=s.site,topic=s.topic;
    s.pendingRetry=setTimeout(()=>{
     if(exploreStates.get(key)!==s||s.site!==site||s.topic!==topic||
         s.stage!=='loading'||s.guestReason!==reason)return;
     s.stage='main';s.guestReason='';
     if(present&&key===current.key)paintBrowse(true)
    },6500)
   }
  },'wide');
  const site=lib.inventory.platforms[s.site]?.source_id;
  if(site==='liveme'){
   modal('LiveMe · 翻页演示',example('推荐首屏','main'),
    example('下一页同一主播重开，原位更新','main','主播重开'),
    example('同一短号出现两位主播，撤下该卡','main','短号冲突'),B('取消',closeModal));return true
  }
  if(site==='baidulive'){
   modal('百度直播 · 频道演示',example('默认频道','main'),
    example('官网新增频道，可收藏后直接打开','main','新增频道'),B('取消',closeModal));return true
  }
  modal('TikTok · 访客目录演示',
   example(areas?'分类加载完成':'在播房间','main'),
   ...(areas?[example('分类页超时，使用首页已确认的频道','main','首页频道'),
    example('先显示分类名，随后补上封面','main','等待分区图')]:[]),
   example(areas?'热门已同时返回完整分区':'分区页已返回本栏直播','main','同时返回'),
   ...(!areas?[example('可见直播卡片只有用户名','main','仅用户名')]:[]),
   example('慢网 · 等待超过 4 秒后返回内容','loading','慢网'),
   example(areas?'没有公开分类':'仅返回分类','error','仅分类'),
   ...(!areas?[example('当前没有直播','empty')]:[]),
   example('访客页超时','error','超时'),example('地区不可用','error','地区'),
   example('平台要求登录','error','登录'),example('请求频繁','error','限流'),
   ...(!areas?[example('直播卡片缺少有效身份','error','格式')]:[]),
   B('取消',closeModal))
 }
 else if(n.matches('.zoneClear63')){s.zoneQuery='';paintBrowse(true,'.goFind')}
 else if(n.matches('.goFind')&&(favorites||current.id==='route.Areas')){
  const input=E('input','wide');input.type='search';input.maxLength=100;
  input.placeholder='名称或编号';input.value=s.zoneQuery||'';input.setAttribute('aria-label','名称或编号');
  const apply=()=>{closeModal();s.zoneQuery=input.value.trim();paintBrowse(true,'.goFind')};
  input.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing){e.preventDefault();apply()}};
  modal('搜索分区',input,B('搜索',apply,'ok wide'),B('取消',closeModal));input.focus();input.select()
 }
 else if(n.matches('.goFind'))previewTo('route.Search');
 else if(n.matches('.networkManage63'))previewTo('route.Iptv');
 else if(n.matches('.networkCard63'))previewTo('site.iptv');
 else if(n.matches('.toFavorites'))previewTo('route.FavoriteAreas');
 else if(n.matches('.back')&&n.title==='返回'){
  if(browseBack63())return true;
  if(trail.length)backPreview();else go(selectSpec(getRecord('route.Areas'),current.profile))
 }
 else if(n.matches('.sourceDialog')){
  const choices=favorites?[-1,...new Set([...s.saved].map(k=>+k.split('|')[0]))]:lib.inventory.platforms.map((_,i)=>i)
    .filter(i=>current.id!=='route.Areas'||lib.inventory.platforms[i].source_id!=='liveme');
  modal('切换平台',...choices.map(i=>B(i<0?'全部平台':lib.inventory.platforms[i].name,()=>{closeModal();selectSite(i)},i===s.site?'solid wide':'wide')))
 }
 else if(n.matches('[data-bsite]'))selectSite(+n.dataset.bsite);
 else if(n.matches('.tab')){s.group=qa('.tab',n.parentNode).indexOf(n);s.stage='main';paintBrowse(true,'.tab.on')}
 else if(n.matches('.sortSwitch .opt')){s.order=qa('.opt',n.parentNode).indexOf(n);paintBrowse(true,'.opt.on')}
 else if(n.matches('.guestPage63')){
  const parts=current.id==='route.AreaRooms'?String(s.topic||'').split(' · '):[];
  const kind=({'游戏':'gaming','生活':'lifestyle','活动':'action'})[parts[0]];
  const tag=parts.slice(1).join(' · ');
  const route=kind?'/category/'+kind+(tag?'/'+encodeURIComponent(kind==='gaming'?tag.replace(/\s+/g,'_'):tag):''):'';
  const label=E('p','wide','https://www.tiktok.com/live'+route);
  label.style.overflowWrap='anywhere';
  modal('在网页打开 · Studio',E('p','wide','客户端会打开当前目录。电视可改用手机扫码查看。离线演示不会发起请求。'),
    label,B('返回',closeModal));return true
 }
 else if(n.matches('.reloadBrowse,.empty .btn')){
  if(favorites){if(trail.length&&lookup(trail.at(-1).key)?.id==='route.Areas')backPreview();else previewTo('route.Areas');return true}
  s.stage='loading';s.guestReason='';paintBrowse();clearTimeout(s.pendingRetry);
  s.pendingRetry=setTimeout(()=>{if(present&&exploreStates.get(key)===s){s.stage='main';if(current.key===key)paintBrowse(true)}},500)
 }
 else if(n.matches('.zoneMore63')){
  const index=frame.zoneEntries(s).length;
  s.zonePages[frame.zoneKey63(s)]=(s.zonePages[frame.zoneKey63(s)]||1)+1;
  paintBrowse();
  const tile=qa('.zoneTile',iframeDoc)[index];
  const target=tile||iframeDoc.querySelector('.zoneMore63,.zoneClear63');
  if(target){target.focus({preventScroll:true});target.scrollIntoView({block:'nearest'})}
 }
 else if(n.matches('.zoneTile')){
  const name=n.dataset.zone;
  if(s.bulk){flip(n.dataset.zoneId);paintBrowse()}
  else if(n.dataset.special)previewCcSpecial63(name,n.dataset.special);
  else{currentTopic={name,site:Number(n.dataset.zsite)};previewTo('route.AreaRooms')}
 }
 else if(n.matches('.saveZone')){
  const change=()=>{s.following=!s.following;if(s.following){s.saved.add(s.site+'|'+s.topic)}else{s.saved.delete(s.site+'|'+s.topic)}paintBrowse(false,'.saveZone')};
  if(!s.following)change();else modal('取消关注“'+s.topic+'”？',B('取消',closeModal),B('取消关注',()=>{closeModal();change()}))
 }
 else if(n.matches('.browseBatch,.organizeZones')){s.bulk=true;paintBrowse(false,'.dropChoice')}
 else if(n.matches('.dropChoice'))endBulk();
 else if(n.matches('.card')&&s.bulk){flip(Number(n.parentElement.dataset.show));paintBrowse()}
 else if(n.matches('.card')&&['tiktok','jdlive'].includes(lib.inventory.platforms[s.site]?.source_id)){
  const site=lib.inventory.platforms[s.site].source_id;
  const card=frame.publicStationCard63(Number(n.closest('.roomSlot').dataset.show));
  if(site==='tiktok'&&s.guestReason==='仅用户名')say('本地示例 · 打开时重新核对主播与场次');
  demoRoom.publicStation={site,card};
  previewTo('site.'+site)
 }
 else if(n.matches('.card')&&lib.inventory.platforms[s.site]?.source_id==='liveme'){
  previewTo('site.liveme')
 }
 else if(n.matches('.card')&&lib.inventory.platforms[s.site]?.source_id==='youtube'){
  selectYouTubeCard63(frame.youtubeCard63(Number(n.closest('.roomSlot').dataset.show)))
 }
 else if(n.matches('.card')&&lib.inventory.platforms[s.site]?.source_id==='baidulive'){
  const status=frame.browseMetric63(s,Number(n.parentElement.dataset.show));
  if(status==='开播预告')openBaiduPreview63();
  else if(status==='未开播')modal(status,E('p','','本场直播已结束。'),B('返回',closeModal));
  else previewTo(status==='回放'?'route.ArchivePlayer':'site.baidulive')
 }
 else if(n.matches('.pickEvery')){
  const entries=favorites?frame.zoneEntries(s).map(v=>frame.zoneIdentity63(v)):qa('.roomSlot',iframeDoc).map(n=>+n.dataset.show);
  s.chosen=s.chosen.size===entries.length?new Set():new Set(entries);paintBrowse(false,'.pickEvery')
 }
 else if(n.matches('.confirmChoice')){
  if(!s.chosen.size){say(favorites?'请先选择分区':'请先选择直播间');return true}
  if(!favorites){say('预览已选 '+s.chosen.size+' 个直播间，未修改实际关注');endBulk()}
  else modal('从已关注移除 '+s.chosen.size+' 个分区？',B('保留',closeModal),B('移除',()=>{closeModal();for(const name of s.chosen){s.saved.delete(name)}s.site=-1;endBulk()}))
 }else return false;
 return true
}
