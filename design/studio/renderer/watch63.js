// Default to the information row. The editor's existing per-device
// settings can pin the same controls on the picture without duplicating them.
function livePlacement63(root,preferences={}){
 const buttons=root.querySelector('.plControls');
 const film=buttons?.closest('.picture');
 if(!film)return;
 const group=root.querySelector('.plSelect');
 if(!group)return;
 const outside=!film.classList.contains('full')&&!preferences['setting.live_play_pickers_in_video'];
 const separate=!desktop||(W>=1000&&preferences['setting.live_play_desktop_split_pickers']);
 group.classList.toggle('plCombined',!separate);
 const old=root.querySelector('.plExternal');
 const slot=film.closest('.playerSlot');
 const target=slot||film;
 if(!outside){
  if(old){buttons.querySelector('.screen').before(group);old.remove()}
  buttons.classList.remove('plBare');
  target.classList.remove('plWithFooter');
  return
 }
 if(old)return;
 buttons.classList.add('plBare');
 const strip=film.ownerDocument.createElement('div');
 strip.className='row plExternal';
 strip.innerHTML=txt(film.classList.contains('stPlayer')?'直播信息':'观众 · '+show(0)[3],'cut muted');
 strip.append(group);
 if(slot&&(wide||tablet||fold||desktop)){
  target.classList.add('plWithFooter');target.append(strip)
 }else if(!slot&&(wide||tablet||fold||desktop)){
  const sidebar=root.querySelector('.stPanel');
  if(sidebar)sidebar.prepend(strip);else target.after(strip)
 }else target.after(strip)
}
// This implementation is shared by the 118 live-room route states only.
// Keep the controls outside the source rectangle and the message list independently scrollable.
function liveStage(){
 if(is('pip')){
  const floating=box(mini()+col(show(0)[1],show(0)[2]) +act('fullscreen','返回直播间','popBack')+act('close','关闭小窗','popClose'),'row pipDock');
  const screen=following(followData('main'));
  return screen.replace('<div class="feed followFeed ',floating+'<div class="feed followFeed ')
 }
 return room()
}
function currentPlayer(app){
 const root=app.firstElementChild;root.classList.add('livePage','live-'+mode);
 if(is('pip')){
  const panel=root.querySelector('.miniPlayer');
  panel.querySelector('.vtop')?.remove();panel.querySelector('.bigPlay')?.remove();
  panel.insertAdjacentHTML('beforeend',act('pause_fill','暂停小窗','miniPause',24));return true
 }
 const screen=root.querySelector('.picture'),full=screen.classList.contains('full'),tall=H>W;
 const transport=screen.querySelector('.transport'),top=screen.querySelector('.vtop'),bottom=screen.querySelector('.vbot');
 const chatArea=root.querySelector('.chats');
 if(is('vertical')){
  screen.querySelector('.film').outerHTML=box(media('fly_9.jpg','blur')+media('fly_9.jpg','portraitFeed'),'telecast');
  screen.insertAdjacentHTML('beforeend',row(avatar(6)+col('日落放映社','开着小蓝去旅行')+btn('关注','heart_3','primary follow'),'vertInfo'));
  const title=top.querySelector('.cut');if(title)title.textContent='开着小蓝去旅行';
  screen.querySelector('.one').textContent='好漂亮的街道';
  screen.querySelector('.two').textContent='下一站去哪儿？'
 }
 if(is('loading','error','clean','paused'))screen.querySelector('.onAir')?.remove();
 if(is('loading','error')){
  top?.remove();transport?.remove();
  const state=screen.querySelector('.filmState');
  if(full)screen.insertAdjacentHTML('beforeend',act('arrow_left','退出全屏','back liveExit'));
  if(is('loading'))state.innerHTML=ic('loader_4',28)+txt('正在连接直播源');
  else state.innerHTML=ic('wifi_off',26)+txt('当前线路播放失败')+row(btn('重试','refresh','retryStream')+btn('换线路','route','pickStream'));
  if(chatArea&&is('loading'))chatArea.innerHTML=empty('chat_3','等待弹幕接入','直播画面与弹幕分别连接。')
 }
 if(is('clean')){screen.setAttribute('aria-label','轻触显示播放工具');screen.classList.add('showControls')}
 if(is('paused')){
  const play=screen.querySelector('.bigPlay');play.classList.add('resumeLive');play.setAttribute('aria-label','继续播放')
 }
 if(full&&!is('lock','clean','loading','error')){
  screen.insertAdjacentHTML('beforeend',box(act('lock_unlock','锁定控制栏','lockNow'),'lockControl'));
  if(!tall){
   const label=top.querySelector('.cut');
   if(label)label.insertAdjacentHTML('afterend',row(ic('battery_2',15)+txt('12:28')+txt('1.8 MB/s'),'miniHud'));
   const sc=top.querySelector('[title="醒目留言"]');if(sc)sc.classList.add('superOpen')
  }
 }
 const unlock=screen.querySelector('[title="解锁"]');if(unlock)unlock.classList.add('unlockNow');
 const pip=top?.querySelector('[title="小窗"]');if(pip)pip.classList.add('livePip');
 if(bottom&&!bottom.classList.contains('plControls')){
  const quality=bottom.querySelector('.quality');
  quality.title='原画 1080P60 · 线路 1';quality.setAttribute('aria-label','画质与线路，原画 1080P60，线路 1');
  if(wide||land)quality.querySelector('.contentText').textContent='原画 1080P60 · 线路 1';
  if(!full&&W<385)quality.querySelector('.contentText').textContent=W<345?'原画':'1080P'
 }
 livePlacement63(root);
 const label=root.querySelector('.composer .single');
 if(label)label.textContent=W<365?'发本地弹幕 · 仅自己可见':'发送本地弹幕，仅自己可见';
 if(chatArea){
  if(is('super')){
   chatArea.insertAdjacentHTML('beforebegin',row(txt('本场 3 条','strong')+spacer+btn('本场记录','history','plain superOpen'),'superSummary'))
  }else if(is('lost')){
   for(const n of chatArea.querySelectorAll('.chatStatus'))n.remove();
   chatArea.insertAdjacentHTML('afterend',row(ic('wifi_off',17)+txt('弹幕连接中断','cut')+spacer+btn('重新连接','refresh','plain retryChat'),'chatRetry'))
  }
  if(!is('super','loading'))chatArea.scrollTop=chatArea.scrollHeight
 }
 return true
}
