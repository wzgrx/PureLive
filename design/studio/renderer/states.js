// State-dependent composition, including portrait/picture-in-picture transitions and continuation views.
function stateArtwork(){
 if(id==='route.Settings'&&is('results'))return page('搜索设置',search('搜索设置','弹幕')+label('播放与互动')+list(data.surfaces.filter(v=>v.id.startsWith('setting.')&&v.title.includes('弹幕')).map(v=>item('chat_3',v.title,v.category+' › '+v.cluster)).join('')),'',-1,'limited');
 if(id==='route.LivePlay'&&is('pip'))return home('fav');
 if(id==='route.Multiview'&&is('full'))return box(box(many(4,i=>box(media(show(i)[0]+'.jpg','film')+row(txt(show(i)[2])+spacer+ic(i?'volume_mute':'volume_up',19),'cellLabel'),'cell'+(i===0?' active aim':''))),'wall'),'shell');
 if(id==='route.FollowBatch')return page('批量关注',search('粘贴直播链接或房间号')+chips('手动添加|从文件导入|扫码')+label('待添加','已选 8 个')+grid(12,plan.cols,'batch'),btn('关注','','plain'));
 if(id==='route.FavoriteAreas')return page('关注的分区',platforms(-1,true,6)+label('常看分区','管理')+categories(),act('search','搜索'));
 if(id==='route.AreaRooms'&&!tv)return shell(head('户外旅行',act('heart_3','关注分区')+act('search','搜索'))+box(chips('推荐|热度|最新开播')+(is('empty','error')?empty('map_pin_2',is('empty')?'该分区还没有直播':'分区加载失败','请稍后再试。','刷新'):is('loading')?box(many(10,()=>box('','ghostCard')),'cards'):grid(18,plan.cols,'',3)),'feed'),2);
 if(id==='ui.chat.local-style')return room()+panel('本地弹幕样式',box(txt('今天的雪山真美','sampleColor')+txt('实时预览','meta'),'dpreview')+label('预设')+chips('默认|醒目|柔和|自定义')+label('弹幕位置')+chips('滚动|顶部|底部')+swatches()+slider('字号',32,'16 px')+slider('描边',25,'1.5 px'),'',actions('应用'));
 if(id==='route.LocalInteraction'||id==='tv.shell.LocalInteraction')return page('本地互动',row(avatar(6)+col('山野阿澈','仅在本机显示')+btn('编辑','edit','plain'),'profile')+label('本地弹幕')+list(item('user','本地昵称','',txt('山野阿澈','muted'))+item('magic','本地弹幕样式')+item('chat_history','发送记录'))+label('互动规则')+list(item('gift','礼物效果','',toggle())+item('star','自定义粉丝牌')+item('chat_3','快捷短语')+item('chat_smile_3','常用表情')+item('restart','恢复默认设置')),'',-1,'limited');
 if(id==='route.DanmakuSettings')return page('弹幕设置',box(txt('今天的雪山真美','sampleColor')+txt('16 px   ·   90%','meta'),'dpreview')+grouped(data.surfaces.filter(x=>x.id.startsWith('setting.')&&x.categoryKey==='danmaku'),'cluster',x=>prefControl(x)),'',-1,'limited');
 if(id==='route.SettingsDanmuShield')return page('弹幕屏蔽',field('新增关键词','输入要屏蔽的词','add')+label('屏蔽规则')+list(item('filter_3','合并重复弹幕','',toggle())+item('user_unfollow','屏蔽用户列表')+item('gift','隐藏礼物消息','',toggle(false)))+label('已屏蔽的关键词')+list(['签到','打卡','分享直播间','进入了直播间','关注主播','欢迎回来','礼物连击'].map(t=>item('forbid',t,'',act('delete_bin','删除'))).join('')),'',-1,'limited');
 if(id==='route.PlaybackRemote'&&!is('connected','error'))return page('播放遥控',chips('连接|遥控|推送链接|屏幕镜像')+label('未连接')+list(item('tv','客厅电视','同一局域网',btn('连接','','pale'))+item('computer','书房电脑','等待设备上线'))+label('连接其他设备')+field('设备地址','192.168.1.12','link')+field('配对码','输入电视上显示的数字','key_2')+actions('配对'),' ', -1,'limited');
 if(id==='ui.search.options'||id==='ui.search.sort')return discover()+panel(has('sort')?'排序方式':'搜索选项',has('sort')?choices('综合排序|热度优先|最新开播|最多关注'):list(item('moon','包含未开播','',toggle())+item('user','显示主播结果','',toggle())+item('apps_2','搜索范围','全部平台')),'',actions('应用'));
 if(id==='ui.chat.local')return room()+panel('本地互动',row(avatar(6)+col('山野阿澈','仅在本机显示')+btn('我的资料','user','plain'),'profile')+chips('本地礼物|弹幕样式|互动历史')+box(['小星星','小心心','鲜花','咖啡','蛋糕','礼物盒'].map((v,i)=>btn(v,['star','heart_3','flower','cup','cake_3','gift'][i])).join(''),'rates')+item('magic','在画面上显示','',toggle()),'',actions('发送'));
 if(id==='ui.chat.drawer')return room()+panel('弹幕设置',chips('外观|屏蔽管理|更多',0,'segment')+box(txt('今天的雪山真美','sampleColor')+txt('当前预览','meta'),'dpreview')+list(item('chat_3','滚动弹幕','',toggle())+item('chat_1','固定弹幕','',toggle())+slider('透明度',90,'90%')+slider('字号',45,'16 px')));
 if(id==='ui.chat.portrait')return room(true)+box(many(5,i=>message(i)),'verticalChat');
 if(id==='ui.chat.local')return room()+panel('本地弹幕',field('弹幕内容','今天的雪山真美','magic')+swatches()+chips('滚动|顶部|底部')+note('仅自己可见，不会发送到直播平台。'),'',actions('发送'));
 if(id==='ui.room.menu-panel')return room()+panel('直播间菜单',list([['aspect_ratio','画面比例'],['volume_up','音量'],['timer','定时关闭'],['arrow_left_right','切换直播间'],['record_circle','录制'],['film','直播回放'],['cast','投屏'],['share_forward','分享']].map(v=>item(...v)).join('')));
 if(id==='ui.room.stream')return room()+panel('画质与线路',label('当前画质','原画 · 1080P60')+chips('原画|蓝光|超清|高清')+label('线路')+list(choices(is('detail')?'线路 1 · 主线路 32 ms|线路 2 · 备用线路 48 ms':'线路 1|线路 2'))+item('route','显示线路详情','',toggle(is('detail'))));
 if(id==='ui.room.pick'||id==='ui.room.pick-many'||id==='ui.room.rotation-list'||id==='ui.tv.one'||id==='ui.tv.batch')return room()+panel(entry.title,search('筛选直播间')+chips('关注|历史|热门')+(has('rotation-list')?many(12,i=>row(ic('draggable')+avatar(i)+col(show(i)[2])+act('arrow_up','上移')+act('arrow_down','下移'),'item')):grid(16,2,has('batch','pick-many')?'batch':'switch')),'',actions(has('rotation-list')?'开始轮播':has('batch','pick-many')?'添加  4 个':'确认'));
 if(id==='ui.room.clipboard-room')return room()+panel('从剪贴板打开',mediaRow(1,'斗鱼  ·  直播间 135627',''),'dialog',actions('进入房间'));
 if(id==='ui.room.rotation')return room()+panel('轮播设置',choices('按列表顺序|随机顺序')+slider('每个直播间播放时间',40,'30 秒'),'',actions('开始轮播'));
 if(id==='ui.room.switch-pref')return room()+panel('换台偏好',label('优先选择')+chips('特别关注|最近观看|按排序')+field('关键词','请输入主播名或标题','search')+label('次选分组')+tagsList(),'',actions('保存'));
 if(id==='ui.tv.music-import'&&mode==='scroll1')return tvShell(10,'导入结果',label('已识别歌单','9 首歌曲')+list(many(9,i=>item('music_2',show(i)[1],show(i)[2],toggle(true)))));
 return compose()
}
function afterPaint(app){
 const slot=$('.playerSlot'),picture=$('.picture');
 if(plan.kind==='provider'&&picture){
  const p=data.platforms.findIndex(v=>v.source_id===part),s=data.platforms[p];
  if(!slot&&!tv)picture.insertAdjacentHTML('beforeend',row(logo(p)+txt(s.name),'providerBadge'));
  if(['douyin','kuaishou','xiaohongshu','tiktok','jdlive','inke','bigo','17live','sixroom'].includes(part)){
   const original=picture.querySelector(':scope>.film');if(original)original.outerHTML=box(media(show(p)[0]+'.jpg','blur')+media(show(p)[0]+'.jpg','portraitFeed'),'telecast')
  }
  if(s.chat_factory!=='有工厂'&&s.chat_factory!=='未见注册'&&$('.chats'))$('.chats').innerHTML=empty('chat_3','弹幕暂不可用','可以观看直播，稍后重试弹幕连接。','重试')
 }
 if(slot&&wide)slot.classList.add('staged');
 if(picture&&(is('vertical')||has('portraitStream'))){
  const src=picture.querySelector(':scope>.film');
  if(src)src.outerHTML=box(media('fly_9.jpg','blur')+media('fly_9.jpg','portraitFeed'),'telecast');
  if(!$('.vertInfo'))picture.insertAdjacentHTML('beforeend',row(avatar(6)+col('山野阿澈','竖屏直播')+btn('关注','heart_3','primary'),'vertInfo'))
 }
 if(has('portraitInfo')&&$('.vertInfo'))$('.vertInfo .meta').textContent='跟着镜头走过最后一段山脊，等待今天的第一束阳光';
 if(has('qualityTight')&&$('.quality'))$('.quality .contentText').textContent='1080P';
 if(has('conversation')&&$('.chats'))$('.chats').insertAdjacentHTML('beforeend',box('以下为新消息','chatStatus')+message(3));
 if(has('chat-wide')&&$('.chatBox'))$('.chatBox').style.width='39%';
 if(has('running')&&group==='record'&&picture)picture.insertAdjacentHTML('beforeend',tag('录制中   00:21:14','recBadge'));
 if(has('polling')&&picture&&$('.recBadge'))$('.recBadge').textContent='等待开播 · 30 秒后检测';
 if(is('offline')&&plan.kind==='browse')for(const t of all('.card')){t.classList.add('offline');t.querySelector('.cover').insertAdjacentHTML('beforeend',tag('未开播','stamp'))}
 if(is('offline')&&$('.chips')){$('.chips .on')?.classList.remove('on');$('.chips .opt:nth-child(3)')?.classList.add('on')}
 if(is('loading')&&['library','archive'].includes(plan.kind)&&$('.cards'))$('.cards').innerHTML=many(12,()=>box('','ghostCard'));
 if(is('error')&&['account','version','remote'].includes(plan.kind)){
  const target=$('.pageInner')||$('.work');
  target?.insertAdjacentHTML('afterbegin',row(ic('error_warning',18)+txt(plan.kind==='version'?'无法检查更新，请稍后重试。':plan.kind==='account'?'登录信息已过期，请重新验证。':'连接已断开，请重新配对。','words')+spacer+btn('重试','','plain'),'errorBand'))
 }
 if(has('BiliBiliQRLogin')&&is('error')&&$('.matrix'))$('.matrix').outerHTML=box(ic('qr_scan',45),'halo');
 if(is('empty')&&has('WebDavPage')&&$('.pageInner'))$('.pageInner').innerHTML=empty('cloud','未配置 WebDAV','填写服务器地址和授权信息后可备份数据。','添加服务器');
 if(is('connected')&&$('.pageInner'))$('.pageInner').insertAdjacentHTML('afterbegin',row(ic('checkbox_circle',18)+txt('已连接客厅电视')+spacer+btn('断开','','plain'),'linkBand'));
 if(has('tvDual')&&$('.wall')){all('.cell')[0].classList.remove('aim','active');all('.cell')[1].classList.add('aim','active')}
 if(has('tvUpdate'))$('.actions .plain')?.classList.add('aim');
 if(plan.kind==='confirm')$('.actions .plain')?.classList.add('aim');
 if(has('tvReturn'))$('.tvSide .on')?.classList.add('aim');
 if(plan.kind==='preference'&&$('.prefFocus'))$('.prefFocus').classList.add('aim');
 if(has('tvLoad')&&$('.tvRail .current'))$('.tvRail .current').classList.add('aim');
 if(has('safe','areaSafe')&&$('.feed'))$('.feed').scrollTop=180;
 if(id==='ui.tv.appearance')$('.tvBody .item')?.classList.add('aim');
 if(id==='route.Initial'&&!tv)app.querySelector('.filterline')?.insertAdjacentHTML('afterbegin',act('refresh','刷新'));
 if(id==='route.Recorder'&&$('.pageInner'))$('.pageInner').insertAdjacentHTML('afterbegin',tabs('任务|文件|录制设置',is('files')?1:0));
 if(mode.startsWith('scroll'))continuation();
}
function continuation(){
 let body=$('.panelScroll')||$('.tvBody')||$('.pageInner')||$('.feed');
 if(!body)return;
 const step=Number(mode.slice(-1));
 let more='';
 if(plan.kind==='record'&&!has('RecordSettings'))more=label('已保存文件')+many(28,i=>mediaRow(i,'11 月 '+(28-i)+' 日  ·  468 MB',act('more_2','更多'),show(i)[2]+'  ·  '+(i+1)+'.mp4'));
 if(has('RecordSettings')||id.startsWith('category.')){
  const cat=has('RecordSettings')?'recording':entry.categoryKey;
  const refs=data.searchOnly.filter(x=>x.categoryKey===cat&&!body.innerText.includes(x.title));
  if(refs.length)more=grouped(refs,'cluster',x=>prefControl(x));
  if(cat==='accounts')more+=label('平台授权')+siteList();
  if(cat==='iptv')more+=label('频道与节目单')+many(9,i=>mediaRow(i,'节目单 · 今天 '+(10+i)+':30'));
  if(cat==='backupSync')more+=label('备份历史')+list(many(8,i=>item('file_zip','本地备份  ·  11 月 '+(28-i)+' 日','268 KB')))
 }
 if(has('SettingsAccount','SettingsHotAreas'))more=label('更多平台')+siteList();
 if(has('WebDavPage','Backup'))more=label('远程备份')+list(many(14,i=>item('file_zip','PureLive · 11 月 '+(27-i)+' 日','云端  ·  280 KB',act('more_2','备份操作'))));
 if(has('RemoteSync','PlaybackRemote'))more=label('同步内容')+list(['关注列表','分区与标签','播放设置','弹幕设置','观看记录','本地互动'].map(t=>item('checkbox_circle',t,'',toggle())).join(''))+label('最近连接')+list(item('tv','客厅电视','昨天 19:20')+item('computer','书房电脑','11 月 26 日'));
 if(has('look','more','local-style','danmaku-page'))more=label('弹幕样式')+list(['合并重复弹幕','滚动弹幕','顶部弹幕','底部弹幕','显示粉丝牌','显示等级','礼物特效','本地弹幕描边','自动调整行距'].map((v,i)=>item('chat_3',v,'',toggle(i<5))).join(''));
 if(has('reconnect','info'))more=label('连接记录')+list(many(8,i=>item('time','12:2'+i+'  ·  线路 '+(i%2+1),i%2?'已连接':'重试连接')));
 if(has('speed','speed-panel'))more=label('常用速度')+list(choices('0.5×|0.75×|1.0×|1.25×|1.5×|2.0×|3.0×',2));
 if(has('SettingsTags','card-tags'))more=label('标签下的直播间')+many(10,i=>mediaRow(i,'户外旅行'));
 if(has('hud'))more=label('其他信息')+list(item('time','时钟','',toggle())+slider('背景透明度',55,'55%')+slider('边缘留白',20,'12 px')+item('speed','网速单位','自动')+item('restart','恢复样式'));
 if(has('music-search','queue','picker','tvQueue','multi-confirm'))more=label('已选择')+many(10,i=>mediaRow(i));
 if(has('Iptv','iptv'))more=label('全部频道')+many(14,i=>mediaRow(i,'频道 '+(i+10)));
 if(has('Logs'))more=label('更早的记录')+list(many(22,i=>item('information','播放器 · 线路更新','11:45:'+String(59-i))));
 if(more)body.insertAdjacentHTML('beforeend',more);
 body.dataset.continuation=String(step)
}
