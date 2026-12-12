// Final, localized adjustments. No persistent styles or state beyond the current artboard.
function finishArtwork(){
 const app=$('#app');
 let changed=false;
 function set(selector,style){
  for(const n of app.querySelectorAll(selector)){Object.assign(n.style,style);changed=true}
 }
 if(has('gift-effect')&&group==='chat'){
  const star=$('.liveGift'),picture=$('.picture');
  if(star&&picture){
   picture.querySelectorAll('.giftOverlay,.onAir').forEach(n=>n.remove());
   star.innerHTML=ic('star_fill',land||wide?50:33)+txt('小星星  × 36','strong');
   picture.append(star);
   set('.liveGift',{top:'50%',transform:'translate(-50%,-50%)',color:'#ffda78',border:'1px solid #ffd99d77',background:'#331834',display:'flex',alignItems:'center',gap:'10px',padding:'7px 14px',borderRadius:'32px',fontSize:'14px',whiteSpace:'nowrap',filter:'drop-shadow(0 4px 18px #18071344)'})
  }
 }
 // Square sample photos stand in for a 16:9 programme. Keep letterboxing only outside the actual video.
 set('.staged .picture>.film',{objectFit:'cover'});
 if(id==='ui.tv.iptv'){
  const channelNames=arr('旅行卫视|美食频道|人文纪实|汽车频道|音乐现场|文化频道|海洋频道|艺术频道|自然地理|生活频道|户外频道|城市频道');
  all('.tvGrid .card').forEach((n,i)=>{
   n.innerHTML=box(media(show(i)[0]+'.jpg','film')+row(ic('tv',15)+txt('频道 '+String(i+1).padStart(2,'0')),'hot'),'cover')+row(col(channelNames[i%channelNames.length],(11+i%3)+':30  '+show(i)[1]),'identity')
  });
  if($('.tvHead h1'))$('.tvHead h1').textContent='网络电视';
  $('.tvSide')?.insertAdjacentHTML('beforeend',label('节目单')+row(ic('calendar_2',20)+txt('今天  ·  12:28'),'item'));
  changed=true
 }
 if(id==='ui.tv.video-player'){
  const player=$('.picture');set('.picture>.film',{objectFit:'cover'});set('.providerBadge',{top:'13%',left:'3%'});
  player.querySelectorAll('.vtop,.providerBadge,.providerLabel,.onAir').forEach(n=>n.remove());
  player.insertAdjacentHTML('beforeend',row(txt('雪山之巅   ·   第 1 集','strong')+spacer+txt('1.2 万次观看'),'vtop'));
  $('.transport').innerHTML=row(txt('18:32')+track(41)+txt('45:00'),'dvr')+row(btn('上一个','skip_back')+btn('暂停','pause_fill','aim')+btn('下一个','skip_forward')+spacer+btn('1080P')+btn('1.0×')+btn('弹幕','chat_3')+btn('评论')+btn('选集','list_check'),'vbot');
  changed=true
 }
 if(id==='ui.tv.video-detail'||id==='ui.tv.video-season'||id==='ui.tv.video-space'){
  const area=$('.seriesBar');
  if(area){
   const space=has('video-space'),season=has('video-season');
   area.innerHTML=media(space?'avatar_6.jpg':'fly_2.jpg','thumb')+col(space?'山野阿澈':season?'雪线之上 · 第一季':'雪山之巅，徒步大本营',space?'粉丝 12.6 万  ·  38 个作品':season?'评分 9.4   ·   12 集全':'山野阿澈  ·  1.2 万次观看',row(btn(space?'关注':season?'继续播放':'播放',space?'heart_3':'play_fill','primary')+btn(space?'排序':season?'追番':'收藏',space?'sort_desc':'star')));
   if(!space&&!season)area.insertAdjacentHTML('afterend',chips('点赞|投币|稍后再看|评论'));
   if(space&&$('.tvGrid .label .cut'))$('.tvGrid .label .cut').textContent='代表作品';
   changed=true
  }
 }
 if(id==='detail.tvDual'){
  const panel=$('.pickList');if(panel){panel.remove();changed=true}
 }
 if(id==='detail.foldRoom'||id==='detail.grab'){
  const separator=$('.chatBox');
  if(separator){separator.style.borderLeft='3px solid var(--blue)';changed=true}
 }
 if(id==='detail.switchEdge')set('.edgeGuide',{height:'17%',top:'41%'});
 if(id==='ui.room.mini'||id==='detail.floating'){
  set('.miniPlayer',{right:has('floating')?'0px':'18px',bottom:has('floating')?'28%':'106px'});
 }
 if(id==='ui.chat.reconnect'){
  const schedule=label('定期刷新')+list(item('time','定期检查连接','',toggle())+slider('检查间隔',40,'15 分钟')+item('calendar_2','每日定时重连','每天  06:00',toggle(false)));
  app.innerHTML=room()+panel('弹幕重连',note('连接中断，5 秒后自动重试。')+label('失败重试')+list(item('refresh','断开后自动重连','',toggle())+slider('重试间隔',30,'5 秒')+slider('最多重试',40,'5 次'))+schedule,'',actions('现在重试','停止'));
  if(mode.startsWith('scroll'))$('.panelScroll').dataset.continuation='1';
  changed=true
 }
 if(id==='ui.chat.message'){
  app.innerHTML=room()+panel('弹幕操作',message(6)+list(item('file_copy','复制文字')+item('user_star','标记用户')+item('user_unfollow','屏蔽此用户')+item('filter_3','屏蔽关键词')+item('chat_3','保存为常用语')));
  changed=true
 }
 if(id==='detail.searchEmpty'){
  const target=$('.feed');target.innerHTML=label('搜索范围','仅在已关注的主播中查找')+chips('特别关注|户外旅行|音乐')+empty('search','当前范围没有结果','已保留“户外旅行”，可扩大到全部平台继续查找。','搜索全部平台');changed=true
 }
 if(id==='ui.search.web-error'){
  app.innerHTML=page('网页搜索',search('','户外旅行')+empty('global','网页加载失败','网络连接已中断，搜索内容已保留。','重新加载')+row(spacer+btn('在系统浏览器打开','external_link','plain')+spacer),'',-1,'limited');
  changed=true
 }
 if(id==='detail.restoreAsk'){
  app.innerHTML=backupBase()+panel('核对备份变化',label('来自本地备份','11 月 27 日')+chips('合并数据|覆盖本机')+list([['关注的直播间','已关注 24 个','备份 32 个'],['分组标签','本机 4 个','备份 6 个'],['观看记录','本机 82 条','备份 128 条'],['应用设置','本机 36 项','备份 48 项']].map(([t,a,b])=>item('checkbox_circle',t,a,txt(b,'meta'))).join(''))+note('合并将保留现有记录。选择覆盖时，还需要再次确认替换范围。'),'',actions('下一步'));changed=true
 }
 if(id==='detail.updateError'){
  $('.panelScroll')?.insertAdjacentHTML('beforeend',btn('在浏览器打开下载页','external_link','plain'));changed=true
 }
 if(id==='ui.account.qr-status'){
  const state=$('.centerTask');if(state){state.innerHTML=codeGraphic('请使用哔哩哔哩客户端扫码')+txt('等待扫码','strong')+txt('二维码将在 01:52 后失效','muted')+btn('刷新二维码','refresh','plain');changed=true}
 }
 if(id==='detail.buffer'){
  const target=$('.filmState');
  if(target){target.outerHTML=row(ic('loader_4',20)+txt('缓冲中   ·   1.8 MB/s'),'gesture');changed=true}
 }
 if(id==='ui.multi.focus'){
  const wall=$('.multiContent');
  if(wall){
   wall.insertAdjacentHTML('beforebegin',row((W>=375?tag('第 1 格'):'')+act('pause','暂停')+act('refresh','刷新')+danIcon()+danIcon(true)+act('volume_up','音量')+act('fullscreen','全屏'),'cellTools'));
   set('.cellTools',{display:'flex',justifyContent:'space-evenly',padding:'0 6px',background:'var(--canvas)',gap:'1px',borderTop:'1px solid var(--line)',flex:'none'})
  }
 }
 if(id==='ui.system.desktop-title'){
  const title=$('.deskbar');if(title){title.querySelector('span').textContent='纯粹直播  ·  关注';changed=true}
 }
 if(id==='detail.chatBackoff'){
  const bar=all('.chatStatus').at(-1);if(bar){bar.innerHTML=row(ic('wifi_off',16)+txt('5 秒后重试')+btn('立即重连','refresh','plain'));changed=true}
 }
 if(id==='ui.data.webdav-config'){
  const panel=$('.pageInner');if(panel){panel.insertAdjacentHTML('afterbegin',label('同步位置','未连接'));panel.insertAdjacentHTML('beforeend',list(item('cloud','仅在 Wi-Fi 下同步','',toggle())));changed=true}
 }
 if(id==='ui.iptv.channels'){
  const feed=$('.pageInner');if(feed){feed.insertAdjacentHTML('afterbegin',row(ic('play_list',20)+col('家庭电视','频道列表 · 36 个频道')+act('arrow_down_s','切换频道列表'),'profile'));changed=true}
 }
 if(id==='ui.iptv.epg-wide'){
  const epg=$('.pageInner');if(epg){epg.insertAdjacentHTML('afterbegin',label('正在播放','旅行卫视   ·   12:00 – 13:00'));changed=true}
 }
 if(id==='ui.chat.super'){
  const feed=$('.chats');if(feed){feed.insertAdjacentHTML('afterbegin',label('本场留言','3 条'));changed=true}
 }
 if(id==='ui.room.failure'){
  const target=$('.filmState');if(target){target.querySelector('span').textContent='线路 1 无响应 · 可切换其他线路';changed=true}
 }
 if(id==='detail.messagePlus'){
  const panel=$('.panelScroll');if(panel){panel.insertAdjacentHTML('afterbegin',note('跟发内容只在你的设备上显示。','magic'));changed=true}
 }


 return changed
}
