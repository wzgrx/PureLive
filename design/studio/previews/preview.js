'use strict';
// Read-only prototype. Input remains local to this preview.
let trail=[],demoRoom={},previewBase='';
const previewTargets='[data-tr-action],.guestExamples63,.wallSort63,.wallNext63,.wallBrowse63,.stYouTubeSample,.stDouyuSample,.stTwitchSample,.stRedSample,.stCcReceipt,.stPublicSample,.stProgrammeChoice,.archiveFiles,.archiveNotes,.logEvent,[data-sc],[data-tel],[data-utility],[data-pf],[data-pf-page],.pfRange,.pfSegment,[data-pf-step],.liveQuickSend,.resumeLive,.showControls,.sessionInfo,.tvNav,.send,.genre,.cell,.rate,.act,.btn,.platform,.platformPick,.category,.tvCat,.nav,.card,.quality,.chips>span,.tabs>span,.bottom>span,.choice,.item,.searchbox,.input,.openDetails,.mediaRow,.toggle';
function previewTo(id,stage='main',profile=current.profile){
 let next=getRecord(id);if(!next){say('这个操作只展示外观。');return}
 let b=selectSpec(next,profile,stage);
 if(b.profile!==profile){const alt=variants(next).filter(r=>r.stage===stage).map(r=>({r,c:Math.abs(profiles[r.profile].w-prof.w)+Math.abs(profiles[r.profile].h-prof.h)+(!!profiles[r.profile].dark===!!prof.dark?0:20)})).sort((x,y)=>x.c-y.c);if(alt.length)b=alt[0].r}
 if(b.key===current.key)return;
 const selection=current.id==='ui.data.preview'?qa('.panel .choices .choice,.panel .chips>span',iframeDoc).map(el=>el.classList.contains('on')):null;
 const replay=id==='route.ArchivePlayer'?arReturnPoint63():null;
 trail.push({key:current.key,to:b.key,replay,selection,option:current.id==='route.Settings'?iframeDoc.activeElement?.closest('[data-setting]')?.dataset.setting:null,focus:iframeDoc.activeElement?.dataset.layer,scroll:qa('.panelScroll,.feed,.sidePref,.pfContent,.uScroll,.pageInner,.chats,.details',iframeDoc).map(n=>n.scrollTop)});
 go(b)
}
function collapseSoftKeys(){
 if(!present||!['detail.switchIme','detail.localSend'].includes(current.id))return false;
 const kb=iframeDoc.querySelector('.keybed');
 if(!kb)return false;
 kb.remove();iframeDoc.querySelector('.imeChat')?.classList.remove('imeChat');
 const sheet=iframeDoc.querySelector('.imeScene');if(sheet){sheet.style.bottom='0';sheet.style.maxHeight='95%'}
 return true
}
function backPreview(){
 if(collapseSoftKeys())return;
 const old=trail.pop();if(!old){$('viewOnly').click();return}
 Promise.resolve(go(lookup(old.key))).then(()=>{
  if(!present||current?.key!==old.key)return;
  qa('.panelScroll,.feed,.sidePref,.pfContent,.uScroll,.pageInner,.chats,.details',iframeDoc).forEach((n,i)=>n.scrollTop=old.scroll[i]||0);
  if(old.selection){
   const inputs=qa('.panel .choices .choice,.panel .chips>span',iframeDoc);
   inputs.forEach((el,i)=>{if(old.selection[i]!==el.classList.contains('on')&&(el.matches('.choice')||old.selection[i]))el.click()});
  }
  if(old.replay&&arRestorePoint63(old.replay))return;
  const prev=old.option?qa('[data-setting]',iframeDoc).find(el=>el.dataset.setting===old.option):layerMap.get(old.focus)?.el;if(prev&&present)demoFocus(prev)
 })
}
function demoFocus(n){
 const tv=iframeDoc.body.classList.contains('tv');if(tv){qa('.tvfocus',iframeDoc).forEach(e=>e.classList.remove('tvfocus'));n.classList.add('tvfocus')}
 n.focus({preventScroll:true});n.scrollIntoView({block:'nearest',inline:'nearest'})
}
function demoTargets(){
 // The original sheets also contain decorative .btn and .card elements.
 // They have no preview action or tab stop and must not trap remote focus.
 if(translationBoards.info(current))return qa('[data-tr-action]',iframeDoc).filter(n=>
   n.getClientRects().length&&!n.closest('[hidden],[inert],[aria-disabled="true"],.disabled,:disabled'));
 const root=iframeDoc.querySelector('.shade,.chatFloat')||iframeDoc.querySelector('#app');
 return qa(previewTargets,root).filter(n=>n.getClientRects().length&&!n.matches('.disabled,.disabled *,:disabled,.pfRow .toggle')&&!(n.matches('.toggle')&&n.parentNode.closest('.choice,.item')))
}
function afterPreview(){
 if(translationBoards.info(current)){
   if(!previewBase){previewBase=current.key;demoRoom.theme=tokenMode()}
   $('info').textContent='交互预览 · 方向键移动，Enter 选择，Esc 返回。只使用本地示例。';
   const targets=qa('[data-tr-action]',iframeDoc);
   for(const el of targets){
     const disabled=el.matches('[aria-disabled="true"],.disabled,:disabled');
     el.tabIndex=disabled?-1:0;el.style.cursor=disabled?'default':'pointer';
   }
   const tvRows=targets.filter(el=>el.matches('.tv-row'));
   for(const row of tvRows)row.onfocus=()=>{
     // Source language (tv7) is shown before target language (tv3).
     if(!row.classList.contains('tv-recovery'))demoRoom.tvTranslationFocus=Number(row.dataset.trAction.slice(2));
     for(const item of tvRows)item.classList.toggle('dpad-focus',item===row);
     row.scrollIntoView({block:row.offsetHeight>row.closest('.tv-modal').clientHeight?'start':'nearest'});
   };
   if(['tv','fire','tvwide'].includes(current.profile)){
     const available=demoTargets();
     const first=available.find(n=>n.classList.contains('dpad-focus'))||
       available.find(n=>n.closest('.art-current'))||available[0];
     if(first){
       first.focus({preventScroll:true});
       if(!tvRows.includes(first))first.scrollIntoView({block:'nearest',inline:'nearest'});
     }
   }
   return;
 }
 enterFollowingPreview();enterBrowse();enterMulti();enterFind();enterOptions();enterVault();peerSetup();enterInfo();pastEnter();enterAccount();beginDm();enterPl();enterArchive();enterStation();enterPreferences();enterUtilities();enterTv63();enterScene63();enterLocator();
 const key=current.key;
 if(!previewBase){previewBase=key;demoRoom.theme=tokenMode()}
 $('info').textContent='交互预览 · 方向键移动，Enter 选择，Esc 返回。消息仅在此处显示。';
 for(const n of demoTargets()){n.tabIndex=0;n.style.cursor='pointer';if(!n.getAttribute('role'))n.setAttribute('role','button')}
 if(current.id==='route.LivePlay'){
  frame.livePlacement63(iframeDoc,prefDraft());
  bindLiveRuler63(iframeDoc,demoRoom)
 }
 const quality=iframeDoc.querySelector('.quality');
 if(current.id==='route.LivePlay'){
  for(const [selector,value,prefix] of [['.plQuality',demoRoom.quality,'画质 · '],['.plLine',demoRoom.line,'']]){
   const slot=iframeDoc.querySelector(selector);
   if(!slot||!value)continue;
   const label=slot.querySelector('.cut');
   if(label)label.textContent=selector==='.plQuality'&&slot.closest('.plControls')
     ?value.replace(/^原画\s*(?=\d)/,''):value;
   slot.title=prefix+value;slot.setAttribute('aria-label',slot.title)
  }
 }
 if(demoRoom.name&&current.id==='route.LivePlay'){const head=iframeDoc.querySelector('.rhead .feedtitle');if(head)head.textContent=demoRoom.name}
 if(quality&&!quality.closest(".station63")&&demoRoom.quality&&!iframeDoc.querySelector('.shade')){
  const txt=quality.querySelector('.contentText');if(txt)txt.textContent=prof.w<=335?'画质':prof.w<376?demoRoom.quality.replace('原画','').replace('高清',''):demoRoom.quality;
  quality.title=demoRoom.quality+(demoRoom.line?' · '+demoRoom.line:'');
  quality.setAttribute('aria-label','画质与线路 · '+quality.title)
 }
 const input=iframeDoc.querySelector('.composer .input .single');
 if(input){
  input.contentEditable='plaintext-only';
  input.setAttribute('role','textbox');
  input.setAttribute('aria-label','本地弹幕，仅自己可见');
  input.style.cssText='flex:1;user-select:text;outline:none;min-width:0;overflow:hidden;white-space:nowrap;cursor:text';
  const send=input.closest('.composer').querySelector('.send');
  if(input.classList.contains('muted'))input.textContent='';
  if(current.id==='route.LivePlay'&&demoRoom.draft!=null)input.textContent=demoRoom.draft;
  input.dataset.hint='仅自己可见';
  const refresh=()=>{
   if(!input.composing&&current.id==='route.LivePlay')demoRoom.draft=input.textContent;
   const ready=Boolean(input.textContent.trim())&&!input.composing;
   send.innerHTML=frame.mediaGlyph(ready?'sendActive':'send',22);
   send.setAttribute('aria-disabled',String(!ready));
   input.classList.toggle('muted',!input.textContent);
  };
  input.oncompositionstart=()=>{input.composing=true;refresh()};
  input.oncompositionend=()=>{input.composing=false;refresh()};
  input.oninput=refresh;
  input.onfocus=()=>{const m=input.parentNode.querySelector('.ic');if(m)m.outerHTML=frame.mediaGlyph('localToolsActive',18)};
  input.onblur=()=>{const m=input.parentNode.querySelector('.ic');if(m)m.outerHTML=frame.mediaGlyph('localTools',18)};
  refresh()
 }
 if(current.id==='ui.room.stream'){
  const rows=qa('.choice',iframeDoc);
  for(const n of rows){if(n.textContent.includes(demoRoom.quality||'--'))n.classList.add('on')}
 }
 if(iframeDoc.body.classList.contains('tv')){const hot=iframeDoc.querySelector('.tvfocus');if(hot){hot.tabIndex=0;hot.focus({preventScroll:true})}}
}
function sendPreview(){
 const d=iframeDoc,n=d.querySelector('.composer .input .single'),chat=d.querySelector('.chats');
 if(!chat||!n)return;
 if(n.composing)return;
 const s=n.textContent.trim();if(!s){n.focus();say('输入内容，仅在当前预览中可见。');return}
 const row=d.createElement('div');row.className='line';row.textContent='我 · 本地　'+localText63(s);row.style.overflowWrap='anywhere';chat.append(row);chat.scrollTop=chat.scrollHeight;
 n.textContent='';n.oninput?.();n.blur()
}
// Local room IDs are shared across sources. Only the final confirmation edits the sample.
function previewQueueBatch63(removing,tv,scene,paint){
 const names=['山野阿澈','小北的厨房','林间的风','日落放映社','耳朵电台','小鹿在路上','阿海漫游记','小陆画室','无声剧场','七号厨房','阿南的背包','半夏咖啡'];
 const shelves={'当前列表':[6,7,8],'关注':[7,8,9],'直播中关注':[7,9],'历史':[6,9]};
 const origin=tv||scene, field='previewQueue';
 const queue=origin[field]??=Array.from({length:tv?2:6},(_,i)=>i);
 const selected=new Set();
 const visible=tv?null:new Set(qa('[data-sc^="choose"]',iframeDoc).map(n=>Number(n.dataset.sc.slice(6))));
 if(visible)shelves['当前列表']=[...visible];
 let source='当前列表',page=0;
 const close=()=>{
  if(tv){tvDrafts.set(current.key,tv);paintTv63(tv)}
  else closeModal()
 };
 const display=(title,options,index=0)=>{
  if(tv){tvMusicPanel63(tv,title,options,index);return}
  modal(title,...options.map(([t,fn,v])=>B(t+(v?'   '+v:''),fn,v==='✓'?'pale wide':'wide')),B('取消',close));
 };
 const confirm=()=>{
  if(!selected.size){say('请先选择房间');return}
  const verb=removing?'移出队列':'确认加入';
  display((removing?'移出':'加入')+' '+selected.size+' 间房间？',[
   ['取消',close],[verb,()=>{
    origin[field]=removing?queue.filter(i=>!selected.has(i)):[...queue,...selected];
    const saved=origin[field];
    if(tv){
     const slots=tv.interactive.slice(-2);
     slots.forEach((n,i)=>{
      n.t=names[saved[i]]||'空位';n.action=names[saved[i]]||'queueEmpty'
     });
     tv.interactive.find(n=>n.action==='批量移出').value=saved.length+' 间'
    }else{
     paint()
    }
    close();say('本次演示的轮播列表剩余 '+saved.length+' 间')
   }]
  ])
 };
 function picker(focus=0){
  const rows=removing?queue.filter(i=>!visible||visible.has(i)):shelves[source].filter(i=>!queue.includes(i));
  const actions=[];
  if(!removing)actions.push(['来源列表',()=>display('来源列表',Object.keys(shelves).map(name=>[name,()=>{
   source=name;page=0;picker()
  },source===name?'✓':''])),source]);
  if(rows.length)actions.push(['全选 / 反选',()=>display('当前筛选结果 · '+rows.length+' 间',
   ['全选','反选','取消选择'].map((t,j)=>[t,()=>{
    for(const i of rows)if(j===2||j===1&&selected.has(i))selected.delete(i);else selected.add(i);
    picker()
   }]))]);
  for(const i of rows.slice(page*4,page*4+4)){
   const index=actions.length;
   actions.push([names[i],()=>{if(selected.has(i))selected.delete(i);else selected.add(i);picker(index)},selected.has(i)?'✓':'○'])
  }
  if(rows.length>4)actions.push(['翻页',()=>{page=(page+1)%Math.ceil(rows.length/4);picker()},(page+1)+' / '+Math.ceil(rows.length/4)]);
  actions.push(['确认',confirm,'已选 '+selected.size]);
  display(removing?'批量移出轮播列表':'加入轮播列表',actions,focus)
 }
 if(removing&&!queue.length){say('轮播列表为空');return}
 picker()
}
function demoClick(e){
 if(!present)return;
 if(translationBoards.info(current)){translationInteraction(e.target);return}
 const doc=iframeDoc,n=e.target.closest(previewTargets),at=current.id;
 if(!n){if(e.target.matches('.shade'))backPreview();return}
 if(n.matches('.disabled,.disabled *'))return;
 if(n.matches('.pagePlay63')){
  const start=label=>{
   closeModal();
   previewTo('route.LivePlay');
   say(label+' · 仅演示本页播放，保留已保存的轮播列表');
  };
  modal('本页轮播与换台',E('p','','轮播按间隔切换。换台仅在下播或重试失败后生效。'),
   ...['顺序轮播','随机轮播','顺序换台','随机换台'].map(label=>B(label,()=>start(label),'wide')),
   B('取消',closeModal));
  return
 }
 if(collectionStatsPreview(n)||sceneAction63(n)||tvAction63(n)||utilityAction(n)||preferencesAction(n)||lookupAction(n)||compactCommands63(n)||stationAction(n)||archiveAction(n)||plClick(n)||dmClick(n)||accountAction(n)||pastAction(n)||infoClick(n)||peerClick(n)||vaultClick(n)||optionClick(n)||searchClick(n)||multiClick(n)||playerClick(n)||followingClick(n)||browseClick(n))return;
 const text=n=>n?.textContent.replace(/[\ue000-\uf8ff]/g,'').trim()||'';
 const s=text(n.querySelector('.name,.contentText')||n),tv=doc.body.classList.contains('tv');
 const jump=(id,stage='main')=>previewTo(id,stage);
 const links={'关注':'route.Favorite','我的关注':'route.Favorite','热门':'route.Popular','分区':'route.Areas','录制中心':'route.RecordPage','历史记录':'route.History','观看记录':'route.History','设置':'route.Settings','搜索':'route.Search','搜索直播':'route.Search','切换直播间':'ui.room.switch','弹幕设置':'ui.chat.look','画面比例':'ui.room.fit','定时关闭':'ui.room.sleep','房间音量':'ui.room.gain','音量':'ui.room.gain','直播回放':'route.ReplayArchives','查看回放':'route.ReplayArchives','录制':'ui.record.panel','投屏':'ui.remote.cast','获取直链':'ui.room.direct','播流信息':'ui.room.info','分享':'ui.system.share','本地互动体验':'ui.chat.local','平台账号':'route.SettingsAccount','IPTV 直播源':'route.Iptv','多画面':'route.Multiview','网络电视':'ui.tv.iptv','音乐':'ui.tv.music-discover','视频':'ui.tv.video-home','关注分区':'route.FavoriteAreas','外观':'ui.chat.look','更多':'ui.chat.more','屏蔽管理':'ui.chat.filter','添加直播源':'ui.iptv.origin','开播提醒':'ui.home.alert-limit','在浏览器打开':'ui.system.browser','截取视频帧':'detail.shot','外观与导航':'ui.tv.appearance','平台与刷新':'ui.tv.navigation','播放与解码':'ui.tv.playback','弹幕与屏蔽':'ui.tv.danmaku','账号与同步':'ui.tv.accounts','系统与关于':'ui.tv.general'};
 if(n.matches('.send'))return sendPreview();
 if(n.matches('.input')&&n.closest('.composer'))return n.querySelector('.single')?.focus();
 if(n.matches('.dismiss')||s==='取消'||s==='稍后'||s==='关闭'||n.matches('.actions .btn'))return backPreview();
 if(n.matches('.chatTune'))return jump('ui.chat.look');
 if(n.matches('.chatSwitch')){
  const v=doc.querySelector('.onAir');if(!v)return;
  v.hidden=!v.hidden;
  n.innerHTML=frame.mediaGlyph(v.hidden?'dan':'danActive',24);
  n.title=v.hidden?'显示弹幕':'隐藏弹幕';n.setAttribute('aria-label',n.title);return
 }
 if(n.matches('.plQuality'))return jump('ui.room.quality-menu');
 if(n.matches('.plLine'))return jump('ui.room.line-menu');
 if(n.matches('.plSend'))return quickMessage63(demoRoom,value=>say('本地弹幕 · '+value));
 if(n.matches('.quality'))return jump('ui.room.merged-menu');
 if(n.matches('.run'))return current.stage==='paused'?backPreview():jump(at,'paused');
 if(n.matches('.screen'))return current.stage==='full'?backPreview():jump(at,'full');
 if(n.matches('.moreRoom'))return jump('ui.room.menu');
 if(n.matches('.follow')){n.classList.toggle('pale');n.querySelector('.contentText').textContent=n.classList.contains('pale')?'已关注':'关注';return}
 if(n.matches('.sessionInfo')){n.remove();return}
 if(n.matches('.sheetHead .roomQuery'))return jump('detail.switchIme');
 if(n.matches('.genre'))return jump('route.AreaRooms');
 if(n.matches('.platform')){qa('.platform',n.parentNode).forEach(x=>x.classList.toggle('on',x===n));n.scrollIntoView({inline:'nearest',block:'nearest'});return}
 if(n.closest('.tabs,.chips')&&s.startsWith('醒目留言'))return jump('route.LivePlay','super');
 if(n.closest('.chatHead')&&s==='弹幕列表')return jump('route.LivePlay');
 if(n.matches('.back')){if(n.title==='菜单')return jump('ui.home.actions');return backPreview()}
 if(n.closest('.tvRail')&&n.matches('.tvNav')){
  const k=qa('.tvNav',doc).indexOf(n);return jump(['ui.tv.favorites','ui.tv.popular','ui.tv.areas','ui.tv.followed-areas','ui.tv.history','ui.tv.search','route.RecordPage','ui.tv.iptv','ui.tv.multi','ui.tv.video-home','ui.tv.music-discover','ui.tv.settings'][k])
 }
 if(n.matches('.card,.mediaRow,.cell')){
  if(current.stage==='batch'){n.classList.toggle('picked');const badge=n.querySelector('.selectDot');if(badge)badge.style.opacity=n.classList.contains('picked')?'.2':'1';return}
  if(n.matches('.cell'))return jump('ui.multi.picker');
  demoRoom.draft='';demoRoom.rewindState=null;demoRoom.name=text(n.querySelector('.feedtitle,.name'));
  if(at==='ui.room.switch'&&trail.length){while(trail.length>1&&/^ui\.room\.menu/.test(trail.at(-1).key))trail.pop();return backPreview()}
  return jump(n.matches('.replay')||at.includes('Replay')?'route.ArchivePlayer':'route.LivePlay')
 }
 if(n.matches('.act')){
  const path={'搜索':'route.Search','全部平台':'ui.discover.platforms','小窗':'detail.floating','仅音频':'ui.room.audio-only','投屏':'ui.remote.cast','音量':'ui.room.gain','搜索设置':'ui.settings.search','回到顶部':'route.Favorite','醒目留言':'ui.chat.super','恢复':'route.LivePlay','设置':'route.Settings','录制设置':'route.RecordSettings','筛选':'ui.home.history-filter','本地文件':'route.Recorder'};
  if(n.title==='回到顶部'){const f=doc.querySelector('.feed');if(f)f.scrollTop=0;n.closest('.backTop')?.remove();return}
  if(at==='ui.home.manual-order'&&['上移','下移'].includes(n.title)){const r=n.closest('.item'),prev=n.title==='上移',o=prev?r.previousElementSibling:r.nextElementSibling;if(o?.matches('.item'))prev?o.before(r):o.after(r);return}
  if(path[n.title])return jump(path[n.title])
 }
 if(n.matches('.searchbox'))return jump(at.includes('Settings')||at.startsWith('category.')?'ui.settings.search':'route.Search');
 if(n.matches('.rate')){for(const x of qa('.rate',doc))x.classList.toggle('pale',x===n);const el=doc.querySelector('.slideLine .badge');if(el)el.textContent=s;return}
 if(at==='ui.data.preview'&&n.matches('.choice')){n.classList.toggle('on');return}
 if(n.matches('.choice,.opt')&&['ui.room.stream','ui.room.merged-menu','ui.room.quality-menu','ui.room.line-menu'].includes(at)){
  if(s.includes('线路'))demoRoom.line=s;else demoRoom.quality=s.replace(' · ',' ');
  if(trail.length){const retry=lookup(trail.at(-1).key);if(retry?.id==='route.LivePlay'&&retry.stage==='error')trail.at(-1).key=selectSpec(getRecord(retry.id),retry.profile).key;return backPreview()}
 }
 const toggle=n.matches('.toggle')?n:n.querySelector('.toggle');
 if(toggle){toggle.classList.toggle('checked');return}
 if(n.matches('.item,.nav,.tab,.opt,.choice,.btn')){
  if(!tv){const hit=entries.find(x=>x.id.startsWith('category.')&&x.title===s);if(hit)return jump(hit.id)}
  if(n.matches('.nav'))return jump(links[s]);
  if(Object.hasOwn(links,s))return jump(links[s]);
  if(n.matches('.opt,.tab,.choice')){for(const node of n.parentNode.children)node.classList.toggle('on',node===n);return}
  const dest=entries.find(x=>x.id.startsWith('setting.')&&x.title===s);if(dest)return jump(dest.id)
 }
 say('这是设计预览，未连接账号、网络或系统服务。')
}

function previewKeys(e){
 if(!present||e.defaultPrevented||e.target.matches?.('.tr-selection'))return;
 if(e.target.matches?.('.plSeek,.plLive,.plOffset,.arRateValue,.arRateBar')&&
    !['Escape','GoBack','BrowserBack'].includes(e.key))return;
 if(e.target?.matches?.("[data-sfield]")&&e.key!=="Escape")return;
 if(e.target.matches?.('.tr-search')&&(e.isComposing||e.key!=='Escape'))return;
 if(translationBoards.info(current)&&translationRemote(e)){e.preventDefault();return}
 if(archiveKey63(e)){e.preventDefault();return}
 if(tvKey63(e)){e.preventDefault();return}
 if(e.key==='Escape'&&pastBack63()){e.preventDefault();return}
 if(e.key==='Escape'&&stationBack()){e.preventDefault();return}
 if(e.key==='Escape'&&archiveEsc()){e.preventDefault();return}
 if(e.key==='Escape'&&exitMultiFull()){e.preventDefault();return}
 if(e.key==='Escape'&&iframeDoc.querySelector('.temporaryLive')){e.preventDefault();localPlayback();return}
 if(e.key==='Escape'&&browseBack63()){e.preventDefault();return}
 if(e.key==='Escape'&&followSession?.bulk&&current.key===followAt){e.preventDefault();followSession.bulk=false;followSession.picked.clear();paintFollowing();return}
 const t=e.target;
 if(e.key==='Escape'){e.preventDefault();backPreview();return}
 if(t.closest?.('.manualForm')&&t.isContentEditable)return;
 if(t.matches?.('.pfRange,.lookupText,.stDraft,.arTrack,.arKey,.arLocal,.arHostInput,.plLink,.orderQuery,.dmDraft,[data-dm-range]'))return;
 if(t.classList?.contains('batchFilter')||t.classList?.contains('pastQuery')||t.classList?.contains('archiveQuery'))return;
 if(t.classList?.contains('queryText')||t.classList?.contains('optText'))return;
 if(t.isContentEditable){if(e.key==='Enter'&&!e.isComposing){e.preventDefault();sendPreview()}return}
 if(e.key==='Enter'||e.key===' '){if(t!==iframeDoc.body&&t.matches(previewTargets)){e.preventDefault();t.click()}return}
 if(!e.key.startsWith('Arrow'))return;
 const nodes=demoTargets();if(!nodes.length)return;
 e.preventDefault();const active=iframeDoc.activeElement;if(!nodes.includes(active))return demoFocus(nodes[0]);
 const vertical=['ArrowUp','ArrowDown'].includes(e.key),direction=['ArrowUp','ArrowLeft'].includes(e.key)?-1:1;
 const pos=n=>{let b=n.getBoundingClientRect(),x=b.left+b.width/2,y=b.top+b.height/2;return vertical?[y,x]:[x,y]};
 const [a,b]=pos(active);let best,score=Infinity;
 for(const n of nodes){if(n===active||active.contains(n)||n.contains(active))continue;const [x,y]=pos(n),d=(x-a)*direction,c=Math.abs(y-b);if(d<=1)continue;let v=d+2.5*c+(c>d?100:0);if(v<score){score=v;best=n}}
 if(best)demoFocus(best)
}
function bindPreview(){
 iframeDoc.addEventListener('keyup',tvReleaseCard63);
 window.addEventListener('keyup',tvReleaseCard63);
 window.addEventListener('blur',()=>{if(!document.hasFocus())tvCancelCard63()});
 iframeDoc.addEventListener('keyup',tvReleaseSeek63);
 window.addEventListener('keyup',tvReleaseSeek63);
 window.addEventListener('blur',()=>{if(tvScrub63&&!document.hasFocus())tvFinishSeek63(false)});
 iframeDoc.addEventListener('keyup',arRelease63);
 window.addEventListener('keyup',arRelease63);
 window.addEventListener('blur',()=>{if(arScrub63&&!document.hasFocus())arFinish63(false)});
 iframeDoc.addEventListener('click',demoClick);iframeDoc.addEventListener('keydown',previewKeys);
 window.addEventListener('keydown',e=>{if(!present||e.defaultPrevented||document.querySelector('dialog[open]')||!e.key.startsWith('Arrow')||/SELECT|INPUT|TEXTAREA/.test(e.target.tagName))return;frame.focus();previewKeys(e)})
}
