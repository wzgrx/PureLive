// Different destinations that share a shell still need their own controls.
function destination(){
 if(has('VersionPage'))return page('检查更新',box(logo('app')+txt('纯粹直播','strong')+txt('当前版本 6.0.0','muted'),'centerTask')+list(item('refresh','启动时自动检查更新','',toggle())+item('download','下载目录','下载 / PureLive')+item('history','版本历史'))+row(spacer+btn('检查更新','refresh','primary')+spacer,'profile')+(is('error')?note('当前无法连接发布服务器。'):''),'',-1,'limited');
 if(has('UserManage','Mine'))return page(has('Mine')?'我的':'旧账号管理',box(logo('app')+txt('云端账号已停用','strong')+txt(has('Mine')?'关注和观看记录仍保存在这台设备上。':'旧账号无法继续登录，可从已有备份迁移。','words muted'),'centerTask')+list(item('database_2',has('Mine')?'创建本地备份':'导入旧备份')+item('cloud','配置 WebDAV')+item('smartphone','从其他设备接收')),'',-1,'limited');
 if(id==='ui.tv.channel')return room(true)+row(logo(0)+col('雪山之巅，徒步大本营','山野阿澈  ·  哔哩哔哩')+tag('第 3 / 12 台'),'channelChange');
 if(id==='ui.tv.controls')return box(video(0,true)+row(btn('原画','film','aim')+btn('弹幕','chat_3')+btn('已关注','heart_fill')+btn('房间列表','list_check')+btn('更多设置','settings_3'),'tvPlayerBar'),'shell theater');
 if(id==='ui.tv.playback-state')return box(empty('wifi_off','播放中断','当前线路暂时不可用，按确定键重新连接。','重试')+row(spacer+btn('换线路','route')+btn('切换房间','list_check')+spacer,'musicTime'),'shell theater');
 if(id==='ui.tv.music-now')return tvShell(10,'正在播放',row(media('fly_4.jpg','recordArt')+col('晴天','周杰伦 · 01:19 / 04:29')+btn('暂停','pause_fill','primary')+btn('播放器','fullscreen'),'albumBar')+label('播放队列','9 首')+list(many(9,i=>item(i===0?'volume_up':'music_2',i===0?'晴天':show(i)[1],show(i)[2],txt('04:2'+i,'muted')))));
 if(id==='ui.home.jump')return home()+box(act('arrow_up','回到顶部')+act('arrow_down','跳到底部'),'backTop jumpPair');
 if(id==='ui.chat.chat-full'||(land&&has('conversation','composer','super','chatMixed','superUnread','superEmpty','chatBackoff','emote','guest','localSend','giftCombo','reconnect')&&group==='chat'))return box(video(0,true)+box(chat(has('super','superEmpty')),'chatAside'),'shell theater');
 if(id==='ui.chat.preview')return room()+panel('弹幕预览',box(media('fly_3.jpg','film')+txt('山野阿澈：今天的雪山真美','fly two'),'poster')+list(slider('文字大小',55,'16 px')+slider('透明度',85,'85%')+slider('描边',30,'1.5 px')),'',actions('应用'));
 if(id==='ui.chat.gift-effect')return room()+box(ic('star_fill',70)+txt('小星星  × 36','strong')+ic('sparkling_fill',25),'liveGift');
 if(id==='ui.data.restore-mode'||id==='ui.data.auto-content')return backupBase()+panel(has('restore-mode')?'选择恢复范围':'自动备份内容',choices(has('restore-mode')?'恢复全部设置|仅恢复关注列表':'全部设置和关注|仅关注列表')+note('平台登录信息不会写入备份。'),'dialog',actions(has('restore-mode')?'下一步':'保存'));
 if(id==='ui.remote.send-parts'||id==='ui.remote.receive-preview')return backupBase()+panel(has('send-parts')?'发送到客厅电视':'从手机接收',row(ic(has('send-parts')?'tv':'smartphone',24)+col(has('send-parts')?'客厅电视':'我的手机','已配对  ·  局域网'),'profile')+box([choice('关注列表',true,'heart_3','32 个直播间'),choice('标签',true,'price_tag_3','6 个分组'),choice('播放与弹幕',false,'film','48 项设置')].join(''),'choices')+note('已有的关注不会重复添加。'),'',actions(has('send-parts')?'发送':'接收'));
 if(id==='ui.data.webdav-illustration')return page('WebDAV 配置示例',label('填写服务地址')+list(item('cloud','WebDAV','https://example.org/dav')+item('user','服务账号','使用已开通 WebDAV 的账号')+item('key_2','应用密码','••••••••')+item('folder','远程目录','/PureLive'))+label('同步顺序')+list(item('link','测试连接','先确认目录可读写')+item('upload','上传备份','完成后检查备份时间')+item('download','在另一台设备恢复')),'',-1,'limited');
 if(id==='ui.remote.phone-read')return page('电视端文字',label('直播间公告')+txt('山野阿澈的直播间','strong')+box(txt('今天在雪山脚下徒步，下午四点继续。信号不稳定时可以切换其他线路。','words paragraph'),'flagged')+btn('复制全文','file_copy','pale'),act('close','关闭'),-1,'limited');
 if(id==='ui.iptv.catchup')return shell(head('正在回看',btn('返回直播','live','plain'))+box(video(1,false,true),'playerSlot')+box(label('今天  10:00 – 11:00')+mediaRow(0,'旅行卫视 · 正在回看',tag('回看'))+label('接下来')+many(5,i=>mediaRow(i+1,(11+i)+':00')),'pageInner'));
 if(id==='ui.iptv.popular')return home('pop')+panel('选择频道列表',search('搜索频道列表')+choices('热门频道|我的收藏|家庭电视|本地频道|体育赛事|人文纪实')+btn('管理直播源','settings_3','plain'));
 if(id==='ui.multi.selected')return multiview()+panel('第 2 格 · 播放控制',mediaRow(1,'斗鱼  ·  当前选中','')+row(act('pause','暂停')+act('refresh','刷新')+act('volume_up','声音')+act('fullscreen','全屏'),'remoteKeys')+list(['切换直播间','画质','线路','设为主画面','调整比例','弹幕设置','关闭当前画面'].map((v,i)=>item(['exchange','film','route','star','aspect_ratio','chat_3','close'][i],v)).join('')));
 if(id==='ui.replay.date')return archive()+panel('选择日期',choices('今天|昨天|近 7 天|近 30 天|近 90 天|自定义范围',3),'dialog',actions('筛选'));
 if(id==='ui.system.new-version')return home()+panel('有新版本可用',row(logo('app')+col('纯粹直播','更新内容'),'profile')+txt('优化竖屏播放工具栏和电视遥控器导航，修复切换直播间后菜单未关闭的问题。','words paragraph')+item('time','稍后提醒','',toggle(false)),'dialog',actions('查看更新','暂不更新'));
 if(id==='ui.room.switch'&&mode==='history')return room()+panel('切换直播间',chips('关注|来源 29|历史|回放|列表',2)+label('今天')+grid(4,2,'history',3)+label('昨天')+grid(6,2,'history',7),(wide||land?'lateral':'sheet')+' swap','',act('search','搜索')+act('list_check','列表'));
 if(id==='ui.search.link')return shell(head('搜索直播')+box(search('','https://live.bilibili.com/135627')+label('识别到直播间链接')+list(mediaRow(0,'哔哩哔哩  ·  135627',btn('进入','','primary')))+label('其他操作')+list(item('heart_3','添加关注')+item('layout_grid','添加到多画面')),'pageInner limited'));
 if(id==='route.WebSearch')return page('网页搜索',search('搜索主播、平台或输入网址')+label('选择平台')+platforms(0,false,8)+label('最近访问')+list(many(5,i=>item('global',show(i)[1],data.platforms[i].name))),'',-1,'limited');
 return contextDesign()
}
function backupBase(){
 return page('备份与同步',label('本机数据')+list(item('download','导出备份')+item('upload','恢复备份')+item('cloud','WebDAV')+item('tv','局域网同步')),'',-1,'limited')
}
function stateContext(){
 if(plan.kind==='provider'&&(land||tv)&&mode==='main')$('.picture')?.insertAdjacentHTML('beforeend',row(ic('radio_button_fill',14)+txt(show(data.platforms.findIndex(p=>p.source_id===part))[2]+'  ·  直播中'),'providerBar'));
 if(has('web-mirror','web-remote')&&$('.pageInner'))$('.pageInner').insertAdjacentHTML('afterbegin',row(ic('global',17)+txt('已连接客厅电视')+spacer+btn('断开连接','','plain'),'linkBand')+(has('web-remote')?chips('遥控按键|推送链接|文字输入'):row(btn('截图','camera')+btn('录制','record_circle'),'filterline')));
 if(has('multiSwap')&&$('.wall'))$('.wall').insertAdjacentHTML('beforeend',toast('已交换主辅画面','exchange'));
 if(id==='ui.iptv.epg-wide'&&$('.feed'))$('.feed').insertAdjacentHTML('afterbegin',label('频道列表','正在播放'));
 if(id==='ui.tv.controls')$('.transport')?.remove();
 if(id==='ui.tv.video-home')$('.tvBody')?.insertAdjacentHTML('afterbegin',tabs('动态|推荐|热门',1));
 if(id==='ui.system.ios-share')$('.shareRow')?.insertAdjacentHTML('beforebegin',label('隔空投送','附近设备'));
 if(id==='ui.tv.video-cinema')$('.tvBody')?.insertAdjacentHTML('afterbegin',tabs('电影|剧集|纪录片|综艺'));
 if(id==='ui.room.switch'&&is('history'))$('.panel .panelScroll')?.setAttribute('aria-label','从历史记录换台')
}
