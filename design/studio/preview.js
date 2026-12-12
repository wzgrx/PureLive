'use strict';
// Read-only prototype. Input remains local to this preview.
let trail=[],demoRoom={},previewBase='';
const previewTargets='[data-sc],[data-tel],[data-utility],[data-pf],[data-pf-page],.pfRange,.pfSegment,[data-pf-step],.liveQuickSend,.resumeLive,.showControls,.sessionInfo,.tvNav,.send,.genre,.cell,.rate,.act,.btn,.platform,.platformPick,.category,.tvCat,.nav,.card,.quality,.chips>span,.tabs>span,.bottom>span,.choice,.item,.searchbox,.input,.openDetails,.mediaRow,.toggle';
function previewTo(id,stage='main',profile=current.profile){
 let next=getRecord(id);if(!next){say('这个操作只展示外观。');return}
 let b=selectSpec(next,profile,stage);
 if(b.profile!==profile){const alt=variants(next).filter(r=>r.stage===stage).map(r=>({r,c:Math.abs(profiles[r.profile].w-prof.w)+Math.abs(profiles[r.profile].h-prof.h)+(!!profiles[r.profile].dark===!!prof.dark?0:20)})).sort((x,y)=>x.c-y.c);if(alt.length)b=alt[0].r}
 if(b.key===current.key)return;
 const selection=current.id==='ui.data.preview'?qa('.panel .choices .choice,.panel .chips>span',iframeDoc).map(el=>el.classList.contains('on')):null;
 trail.push({key:current.key,to:b.key,selection,option:current.id==='route.Settings'?iframeDoc.activeElement?.closest('[data-setting]')?.dataset.setting:null,focus:iframeDoc.activeElement?.dataset.layer,scroll:qa('.panelScroll,.feed,.sidePref,.pfContent,.uScroll,.pageInner,.chats,.details',iframeDoc).map(n=>n.scrollTop)});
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
  qa('.panelScroll,.feed,.sidePref,.pfContent,.uScroll,.pageInner,.chats,.details',iframeDoc).forEach((n,i)=>n.scrollTop=old.scroll[i]||0);
  if(old.selection){
   const inputs=qa('.panel .choices .choice,.panel .chips>span',iframeDoc);
   inputs.forEach((el,i)=>{if(old.selection[i]!==el.classList.contains('on')&&(el.matches('.choice')||old.selection[i]))el.click()});
  }
  const prev=old.option?qa('[data-setting]',iframeDoc).find(el=>el.dataset.setting===old.option):layerMap.get(old.focus)?.el;if(prev&&present)demoFocus(prev)
 })
}
function demoFocus(n){
 const tv=iframeDoc.body.classList.contains('tv');if(tv){qa('.tvfocus',iframeDoc).forEach(e=>e.classList.remove('tvfocus'));n.classList.add('tvfocus')}
 n.focus({preventScroll:true});n.scrollIntoView({block:'nearest',inline:'nearest'})
}
function demoTargets(){
 const root=iframeDoc.querySelector('.shade,.chatFloat')||iframeDoc.querySelector('#app');
 return qa(previewTargets,root).filter(n=>n.getClientRects().length&&!n.matches('.disabled,.disabled *,:disabled,.pfRow .toggle')&&!(n.matches('.toggle')&&n.parentNode.closest('.choice,.item')))
}
function afterPreview(){
 enterFollowingPreview();enterBrowse();enterMulti();enterFind();enterOptions();enterVault();peerSetup();enterInfo();pastEnter();enterAccount();beginDm();enterPl();enterArchive();enterStation();enterPreferences();enterUtilities();enterTv63();enterScene63();enterLocator();
 const key=current.key;
 if(!previewBase){previewBase=key;demoRoom.theme=tokenMode()}
 $('info').textContent='交互预览 · 方向键移动，Enter 选择，Esc 返回。消息仅在此处显示。';
 for(const n of demoTargets()){n.tabIndex=0;n.style.cursor='pointer';if(!n.getAttribute('role'))n.setAttribute('role','button')}
 const quality=iframeDoc.querySelector('.quality');
 if(demoRoom.name&&current.id==='route.LivePlay'){const head=iframeDoc.querySelector('.rhead .feedtitle');if(head)head.textContent=demoRoom.name}
 if(quality&&!quality.closest(".station63")&&demoRoom.quality&&!iframeDoc.querySelector('.shade')){
  const txt=quality.querySelector('.contentText');if(txt)txt.textContent=prof.w<=335?'画质':prof.w<376?demoRoom.quality.replace('原画','').replace('高清',''):demoRoom.quality;
  quality.title=demoRoom.quality+(demoRoom.line?' · '+demoRoom.line:'')
 }
 const input=iframeDoc.querySelector('.composer .input .single');
 if(input){input.contentEditable='plaintext-only';input.setAttribute('role','textbox');input.style.cssText='flex:1;user-select:text;outline:none;min-width:0;overflow:hidden;white-space:nowrap;cursor:text';input.setAttribute('aria-label','本地弹幕');input.dataset.hint=input.innerText;input.onfocus=()=>{if(input.innerText===input.dataset.hint)input.textContent=''};input.onblur=()=>{if(!input.innerText.trim())input.textContent=input.dataset.hint}}
 if(current.id==='ui.room.stream'){
  const rows=qa('.choice',iframeDoc);
  for(const n of rows){if(n.textContent.includes(demoRoom.quality||'--'))n.classList.add('on')}
 }
 if(iframeDoc.body.classList.contains('tv')){const hot=iframeDoc.querySelector('.tvfocus');if(hot){hot.tabIndex=0;hot.focus({preventScroll:true})}}
}
function sendPreview(){
 const d=iframeDoc,n=d.querySelector('.composer .input .single'),chat=d.querySelector('.chats');
 if(!chat||!n)return;
 const s=n.innerText.trim();if(!s||s===n.dataset.hint){n.focus();say('输入内容，仅在当前预览中可见。');return}
 const row=d.createElement('div');row.className='line';row.textContent='我 · 本地　'+s.slice(0,120);row.style.overflowWrap='anywhere';chat.append(row);chat.scrollTop=chat.scrollHeight;
 n.textContent=n.dataset.hint;n.blur()
}
function demoClick(e){
 if(!present)return;
 const doc=iframeDoc,n=e.target.closest(previewTargets),at=current.id;
 if(!n){if(e.target.matches('.shade'))backPreview();return}
 if(n.matches('.disabled,.disabled *'))return;
 if(sceneAction63(n)||tvAction63(n)||utilityAction(n)||preferencesAction(n)||lookupAction(n)||stationAction(n)||archiveAction(n)||plClick(n)||dmClick(n)||accountAction(n)||pastAction(n)||infoClick(n)||peerClick(n)||vaultClick(n)||optionClick(n)||searchClick(n)||multiClick(n)||playerClick(n)||followingClick(n)||browseClick(n))return;
 const text=n=>n?.textContent.replace(/[\ue000-\uf8ff]/g,'').trim()||'';
 const s=text(n.querySelector('.name,.contentText')||n),tv=doc.body.classList.contains('tv');
 const jump=(id,stage='main')=>previewTo(id,stage);
 const links={'关注':'route.Favorite','我的关注':'route.Favorite','热门':'route.Popular','分区':'route.Areas','录制中心':'route.RecordPage','历史记录':'route.History','观看记录':'route.History','设置':'route.Settings','搜索':'route.Search','搜索直播':'route.Search','切换直播间':'ui.room.switch','弹幕设置':'ui.chat.look','画面比例':'ui.room.fit','定时关闭':'ui.room.sleep','房间音量':'ui.room.gain','音量':'ui.room.gain','直播回放':'route.ReplayArchives','查看回放':'route.ReplayArchives','录制':'ui.record.panel','投屏':'ui.remote.cast','获取直链':'ui.room.direct','播流信息':'ui.room.info','分享':'ui.system.share','本地互动体验':'ui.chat.local','平台账号':'route.SettingsAccount','IPTV 直播源':'route.Iptv','多画面':'route.Multiview','网络电视':'ui.tv.iptv','音乐':'ui.tv.music-discover','视频':'ui.tv.video-home','关注分区':'route.FavoriteAreas','外观':'ui.chat.look','更多':'ui.chat.more','屏蔽管理':'ui.chat.filter','添加直播源':'ui.iptv.origin','开播提醒':'ui.home.alert-limit','在浏览器打开':'ui.system.browser','截取视频帧':'detail.shot','外观与导航':'ui.tv.appearance','平台与刷新':'ui.tv.navigation','播放与解码':'ui.tv.playback','弹幕与屏蔽':'ui.tv.danmaku','账号与同步':'ui.tv.accounts','系统与关于':'ui.tv.general'};
 if(n.matches('.send'))return sendPreview();
 if(n.matches('.input')&&n.closest('.composer'))return n.querySelector('.single')?.focus();
 if(n.matches('.dismiss')||s==='取消'||s==='稍后'||s==='关闭'||n.matches('.actions .btn'))return backPreview();
 if(n.matches('.chatTune'))return jump('ui.chat.look');
 if(n.matches('.chatSwitch')){const v=doc.querySelector('.onAir');if(v)v.hidden=!v.hidden;n.style.opacity=v?.hidden?'.5':'1';return}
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
  demoRoom.name=text(n.querySelector('.feedtitle,.name'));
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
 if(!present||e.defaultPrevented)return;
 if(e.target?.matches?.("[data-sfield]")&&e.key!=="Escape")return;
 if(tvKey63(e)){e.preventDefault();return}
 if(e.key==='Escape'&&stationBack()){e.preventDefault();return}
 if(e.key==='Escape'&&archiveEsc()){e.preventDefault();return}
 if(e.key==='Escape'&&exitMultiFull()){e.preventDefault();return}
 if(e.key==='Escape'&&iframeDoc.querySelector('.temporaryLive')){e.preventDefault();localPlayback();return}
 if(e.key==='Escape'&&exploreStates.get(current.key)?.bulk){e.preventDefault();browseClick(iframeDoc.querySelector('.dropChoice'));return}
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
 iframeDoc.addEventListener('click',demoClick);iframeDoc.addEventListener('keydown',previewKeys);
 window.addEventListener('keydown',e=>{if(!present||!e.key.startsWith('Arrow')||/SELECT|INPUT|TEXTAREA/.test(e.target.tagName))return;frame.focus();previewKeys(e)})
}
