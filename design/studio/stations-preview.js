// Local sessions are scoped to a board, including the device and entry state.
const stationSessions=new Map();
function enterStation(){
 if(!present||!iframeDoc.querySelector('.station63'))return;
 let s=stationSessions.get(current.key);
 if(!s){s=frame.stationState63();stationSessions.set(current.key,s)}
 stationDraw(s,'',s.dirty)
}
function stationDraw(s,focus='',again=true){
 const app=iframeDoc.querySelector('#app');
 if(again){
  s.dirty=true;app.innerHTML=frame.clientStation63(s);
  for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media)
 }
 for(const n of demoTargets()){
  n.tabIndex=0;n.setAttribute('role','button');n.style.cursor='pointer';
  if(n.matches('.stTap'))n.setAttribute('aria-label',s.hidden?'显示播放控件':'隐藏播放控件')
 }
 const list=app.querySelector('.stChat');
 if(list)list.scrollTop=list.scrollHeight;
 const input=app.querySelector('.stDraft');
 if(input){
  input.contentEditable='plaintext-only';input.setAttribute('role','textbox');input.setAttribute('aria-label','本地弹幕');
  input.textContent=s.draft||'';
  input.oninput=()=>{s.dirty=true;s.draft=input.textContent};
  input.onkeydown=e=>{
   if(e.isComposing)return;
   if(e.key==='Enter'){e.preventDefault();e.stopPropagation();stationSend(s,input.textContent)}
   if(e.key==='Escape'&&input.textContent){e.preventDefault();e.stopPropagation();input.textContent=s.draft=''}
  }
 }
 const target=(focus&&app.querySelector(focus))||app.querySelector('.tvfocus');
 if(target)demoFocus(target)
}
function stationSend(s,value){
 const text=[...value.trim()].slice(0,120).join('');
 if(!text){iframeDoc.querySelector('.stDraft')?.focus();return}
 s.messages.push(text);s.draft='';s.marked=false;
 stationDraw(s,s.expanded?'.stQuick':'.stDraft')
}
function stationBack(){
 const s=stationSessions.get(current.key);if(!s)return false;
 if(s.locked)s.locked=false;
 else if(s.hidden)s.hidden=false;
 else if(s.expanded)s.expanded=false;
 else return false;
 stationDraw(s);return true
}
function stationAction(n){
 const s=stationSessions.get(current.key);
 if(!s||!n.closest('.station63'))return false;
 const key=current.key;
 const menu=(title,values,fn)=>modal(title,...values.map(text=>B(text,()=>{closeModal();if(present&&key===current.key)fn(text)})));
 const guide=()=>modal('频道节目单',E('p','',s.programs?'11:30 海岸与风　12:00 云端之城　13:00 北境木屋　14:00 古城漫游':'还没有节目单'),B(s.programs?'更新示例':'导入节目单示例',()=>{s.programs=true;closeModal();stationDraw(s);guide()}));
 const load=()=>{
  s.stage='loading';stationDraw(s);
  setTimeout(()=>{s.stage='main';if(present&&current.key===key&&stationSessions.get(key)===s)stationDraw(s)},560)
 };
 const lines=()=>menu(s.guide?'选择频道源':'切换线路',[1,2,3].map(x=>(s.guide?'频道源 ':'线路 ')+x),v=>{s.line=Number(v.slice(-1));if(s.guide)s.quality=v;load()});
 if(n.matches('.stSend'))stationSend(s,iframeDoc.querySelector('.stDraft').textContent);
 else if(n.matches('.stQuick')){
  const input=E('input');input.placeholder='发送本地弹幕，仅自己可见';input.maxLength=120;input.value=s.draft||'';
  const send=()=>{if(input.value.trim()){closeModal();stationSend(s,input.value)}};
  input.onkeydown=e=>{if(!e.isComposing&&e.key==='Enter'){e.preventDefault();send()}};
  modal('本地弹幕',input,B('发送',send,'solid'));input.focus()
 }
 else if(n.matches('.stImport,.stGuideRefresh')){s.programs=true;stationDraw(s)}
 else if(n.matches('.stGuideButton')||n.matches('.st-extra')&&s.guide)guide();
 else if(n.matches('.stReconnect'))say('弹幕通道暂不可用，播放与本地发送不受影响。');
 else if(n.matches('.stRetry,.st-retry,.stRefresh'))load();
 else if(n.matches('.stChoose,.st-lines'))lines();
 else if(n.matches('.stSelect,.st-quality')){
  if(s.guide)lines();
  else menu(s.voice?'选择音质':'画质与线路',[...(s.voice?['原声','标准']:['原画 1080P60','高清 720P','流畅 480P']),'切换线路'],q=>{if(q==='切换线路')lines();else{s.quality=q;stationDraw(s,'.st-quality')}})
 }
 else if(n.matches('.stToggle,.st-play')){s.paused=!s.paused;stationDraw(s,'.st-play')}
 else if(n.matches('.stTap')){if(!s.locked){s.hidden=!s.hidden;stationDraw(s)}}
 else if(n.matches('.stLock,.stUnlock')){s.locked=!s.locked;stationDraw(s,s.locked?'.stUnlock':'.stLock')}
 else if(n.matches('.stFull,.stExit')){s.expanded=!s.expanded;stationDraw(s)}
 else if(n.matches('.chatSwitch')){s.chatOff=!s.chatOff;stationDraw(s)}
 else if(n.matches('.chatHead .tab')){s.marked=n.textContent.includes('醒目留言');stationDraw(s)}
 else if(n.matches('.stFollow')){s.following=!s.following;stationDraw(s)}
 else if(n.matches('.stMute')){s.muted=!s.muted;stationDraw(s)}
 else if(n.matches('.st-leave,.back'))backPreview();
 else if(n.matches('.st-extra')&&s.voice)previewTo('ui.room.volume');
 else if(n.matches('.stChatPrefs,.chatTune,.st-extra'))previewTo('ui.chat.look');
 else if(n.matches('.stMore,.st-options'))previewTo('ui.room.menu');
 else if(n.matches('.stReplay'))previewTo('route.ReplayArchives');
 else if(n.matches('.stCast'))previewTo('ui.remote.cast');
 else if(n.matches('.stMini'))previewTo('detail.floating');
 else if(n.matches('.stAudio'))previewTo('ui.room.audio-only');
 else return false;
 return true
}
