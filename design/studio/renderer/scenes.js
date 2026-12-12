// Every exceptional scene has its own route, affordance or recovery state.
function scenario(){
 switch(part){

 case 'refresh':return home();
 case 'refreshStop':return home()+toast('2 个平台刷新失败','wifi_off','重试');
 case 'longName':case 'cardFallback':case 'batchFile':case 'batchSkip':case 'foldHome':case 'split':return home();
 case 'journal':return utility()+toast('观看记录已暂停','pause_circle','恢复');
 case 'journalRange':return page('观看统计',chips('今天|近 7 天|近 30 天|自定义',3)+field('统计范围','11 月 1 日至 11 月 3 日','calendar_2')+empty('bar_chart','这段时间没有观看记录','换个时间范围再看看。','查看最近 30 天'));
 case 'undoDelete':return home('history')+toast('已删除这条观看记录','delete_bin');
 case 'foldRoom':return room();
 case 'scale':return page('文字大小',preferenceDetail());
 case 'contrast':return page('外观与主题',label('颜色和对比度')+swatches()+list(item('moon','深色模式','已开启',toggle())+item('contrast','增强对比度','已开启',toggle()))+label('效果预览')+grid(2,2));
 case 'reduce':return home()+panel('直播间操作',list(item('heart_3','取消关注')+item('price_tag_3','管理标签')+item('notification_3','开播提醒','',toggle())));
 case 'safe':case 'areaSafe':return home(has('safe')?'fav':'area')+box(act('arrow_up','回到顶部'),'backTop');
 case 'platformCold':return shell(listingTop('area')+box(many(18,()=>box('','genre bone')),'genres bones'),2);
 case 'picarto':return room()+panel('主播简介',row(avatar(4)+col('小陆画室','Picarto  ·  数字绘画')+btn('关注','heart_3','pale'),'profile')+txt('一起画一座海边的彩色小镇。每周六晚八点分享速写和上色过程。','words paragraph')+chips('中文|插画|速写'));
 case 'searchPartial':case 'searchEmpty':return discover();
 case 'shareSelect':return home()+panel('使用分享内容',mediaRow(0,'来自哔哩哔哩','')+choices('打开直播间|添加到多画面|复制直播链接'),'',actions('打开'));
 case 'clipboardCancel':return home()+toast('已忽略这条剪贴板链接','clipboard');
 case 'switchIme':case 'switchEmpty':return switchRoom();
 case 'switchEdge':return room(true)+box('','edgeGuide');
 case 'qualityTight':case 'portraitInfo':case 'voice':case 'portraitStream':case 'buffer':case 'offline':case 'network':case 'hudLeft':case 'verticalChat':case 'guest':case 'chatMixed':case 'giftCombo':case 'superUnread':case 'superEmpty':case 'chatBackoff':case 'localSend':case 'emote':case 'unreadOff':case 'grab':return room();
 case 'gainRail':return room(true)+box(ic('volume_up',18)+box('<s></s>','meter')+txt('85%'),'gainRail');
 case 'hudStyle':return page('常驻播放信息',preferenceDetail());
 case 'messagePlus':return chatPanel();
 case 'miniColor':return home()+panel('小窗弹幕颜色',box(media('fly_2.jpg','film')+txt('今天的雪山真美','fly two'),'poster')+swatches()+slider('透明度',88,'88%'),'',actions('应用'));
 case 'floating':return home();
 case 'shot':return room()+panel('截取视频帧',box(media('fly_2.jpg','film'),'poster')+label('原始画质','1920 × 1080'),'',actions('保存到相册','分享'));
 case 'archiveFind':case 'archiveEmpty':case 'archiveMore':case 'archiveEnd':case 'videoBrowser':return archive();
 case 'seek':return room(false,true)+toast('正在定位到 24:18','loader_4');
 case 'recWait':case 'recFinish':case 'recFail':case 'recLimit':return records();
 case 'iptvEmpty':case 'iptvSync':case 'iptvRtp':return iptv();
 case 'multiMute':case 'multiSwap':case 'wallDetach':return multiview();
 case 'qrExpired':case 'qrWait':case 'cookieBad':case 'loginCloud':return accounts();
 case 'restoreAsk':case 'webdavConflict':return backup();
 case 'remoteRefuse':return remote();
 case 'updateError':case 'updateComplete':case 'desktopHide':case 'dragFile':case 'macControls':return operating();
 case 'winKey':return room()+panel('播放快捷键',list([['播放或暂停','Space'],['切换全屏','F'],['弹幕开关','D'],['调整音量','↑   ↓'],['退出全屏','Esc']].map(a=>item('keyboard',a[0],'',tag(a[1]))).join('')),'dialog');
 case 'iosBars':return room(true)+box('','homeHandle');
 case 'iosRemote':return box(media('fly_10.jpg','wallImage')+txt('12:28','lockTime')+box(mediaRow(0,'纯粹直播 · 正在播放','')+track(46)+row(act('skip_back_fill')+act('pause_fill')+act('skip_forward_fill'),'remoteKeys'),'systemPlayer'),'lockScreen');
 case 'androidPermission':return remote()+askBox('无法访问本地网络','连接电视需要本地网络权限。请在系统设置中为纯粹直播开启此权限。','打开设置');
 case 'tvLoad':case 'tvEmpty':case 'tvLong':case 'tvEdge':case 'tvReturn':case 'tvProxy':case 'tvMotion':return television();
 case 'tvLine':return room(true)+panel('画质与线路',label('仅提供一种清晰度')+choice('原画 1080P',true)+label('线路')+choices('线路 1|线路 2'),'dialog');
 case 'tvPair':return remote();
 case 'tvRestore':return tvSettings()+panel('切换界面模式',choices('自动|电视模式|手机模式',1)+note('若无法操作，可按返回键恢复原来的界面。'),'dialog',actions('应用'));
 case 'tvLogs':return utility()+panel('导出诊断日志',codeGraphic('使用同一网络下的手机扫码接收')+note('不包含登录信息。分享前请检查日志内容。'),'dialog',actions('关闭',''));
 case 'tvDual':return multiview();
 case 'tvUpdate':return television('fav')+panel('有新版本可用',label('纯粹直播','电视客户端')+txt('改进直播间切换和遥控器焦点，安装完成后重启应用。','words paragraph'),'dialog',actions('下载更新','稍后'));
 case 'shortcuts':return home()+panel('',list(item('heart_3','我的关注')+item('search','搜索直播')+item('history','观看记录')),'popup');
 case 'restoreWindow':return home()+toast('窗口已移回当前显示器','computer');
 case 'wallpaperPane':return page('自定义背景',preferenceDetail());
 case 'transient':return home()+panel('新建标签',field('标签名称','特别关注')+note('这个标签已存在，请换一个名称。','error_warning'),'dialog',actions('保存'));
 case 'handOff':return room()+askBox('找不到可用的播放器','可以继续在纯粹直播播放，或复制地址后在其他应用打开。','继续播放');
 case 'desktopNew':return home()+box(headerRoom(1)+video(1),'floatingWindow');
 default:throw Error('Unresolved scene '+key)
 }
}
