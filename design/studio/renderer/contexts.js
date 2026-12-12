// Screen-specific compositions for viewers, embedded compact tools and host UI previews.
function contextDesign(){
 if(id==='detail.toast')return room()+panel('屏蔽管理',search('输入屏蔽词')+label('已屏蔽的关键词')+list(['签到','打卡','欢迎回来','分享直播间'].map(v=>item('forbid',v,'',act('delete_bin','删除'))).join(''))+toast('已移除屏蔽词“开播”','check','撤销'),'','');
 if(id==='ui.room.details')return room()+panel('直播间详情',row(avatar(6)+col('山野阿澈','哔哩哔哩  ·  户外旅行')+btn('已关注','heart_fill','pale'),'profile')+label('房间公告')+txt('沿着山谷去看雪线，今天下午四点继续出发。','words paragraph')+label('主播简介')+txt('徒步爱好者，记录沿途山川和日常。','words paragraph')+label('房间信息')+list(item('tv','房间号','135627',act('file_copy','复制'))+item('link','直播间链接','live.bilibili.com/135627',act('file_copy','复制')))+btn('分享直播间','share_forward','plain'));
 if(id==='ui.room.info')return room()+panel('播放信息',label('播放器')+list([['播放器内核','media_kit'],['视频输出','gpu'],['硬件解码','自动'],['视频编码','H.264  ·  60 fps'],['分辨率','1920 × 1080'],['音频编码','AAC  ·  48 kHz'],['线路','线路 1'],['下载速度','1.8 MB/s'],['缓冲时长','2.4 秒']].map(([t,v])=>item('',t,'',txt(v,'muted'))).join('')),'',actions('复制信息','关闭'));
 if(id==='ui.room.direct')return room()+panel('获取直播直链',label('清晰度')+chips('原画 1080P60|蓝光|高清')+label('线路')+chips('线路 1|线路 2')+field('当前播放地址','https://example.org/live/stream.m3u8','link',true),'',actions('复制直链'));
 if(id==='ui.room.external')return room()+panel('打开方式',choices('系统默认播放器|选择其他播放器|独立播放器窗口')+item('checkbox_blank','记住选择','',toggle(false)),'dialog',actions('打开'));
 if(id==='ui.room.jump-denied')return room()+askBox('暂时无法打开其他应用','请到系统应用信息检查跳转权限，再重新打开链接。','应用信息');
 if(id==='ui.chat.blocks')return room()+panel('已屏蔽的内容',search('筛选关键词')+chips('关键词  6|用户  2')+list(['签到','打卡','分享直播间','进入了直播间','关注主播','欢迎回来'].map(t=>item('forbid',t,'',act('delete_bin','删除'))).join('')),'',actions('添加关键词','清空'));
 if(id==='ui.replay.speed')return room(false,true)+panel('',label('播放速度','当前 1.0×')+choices('0.5×|0.75×|1.0×|1.25×|1.5×|1.75×|2.0×|2.5×|3.0×',2)+item('equalizer','精细调节'),'popup speedMenu');
 if(id==='ui.multi.picker')return multiview()+panel('第 2 格选台',search('查找主播或房间')+chips('关注|历史记录|热门')+grid(14,2,'switch'));
 if(id==='ui.multi.options')return multiview()+panel('当前画面',mediaRow(0,'主画面 · 正在播放','')+list(item('aspect_ratio','画面比例','默认比例')+item('layout_grid','画面框布局','2 × 2')+item('picture_in_picture_2','主辅叠加','',toggle(false))+item('film','房间画质','原画 1080P60')+item('route','播放线路','线路 1')+item('volume_up','声音来源','',toggle())+item('exchange','交换画面')+item('close','移除当前画面')));
 if(id==='ui.room.mini-player')return home('history')+box(media('fly_4.jpg','film')+row(act('fullscreen','返回房间')+spacer+act('close','关闭'),'vtop')+box(row(act('volume_mute','静音')+danIcon()+spacer+act('picture_in_picture_2','系统画中画'),'vbot'),'transport'),'miniPlayer');
 if(id==='ui.room.mini')return home('pop');
 if(id==='detail.voice')return room()+toast('语音直播 · 正在收听','headphone');
 if(id==='detail.network')return room()+toast('网络连接已中断','wifi_off','重试');
 if(id==='ui.record.running')return home()+box(row(logo('app')+txt('纯粹直播  ·  录制中')+spacer+txt('12:28','meta'))+mediaRow(0,'00:24:16   ·   1.42 GB','')+row(btn('停止录制','stop_circle','plain')+btn('录制中心','record_circle','plain'),'filterline'),'noticeTile');
 if(id==='ui.media.platforms')return archive()+panel('视频来源',search('搜索视频平台')+list([0,1,2,9,23].map((p,i)=>row(logo(p)+col(data.platforms[p].name)+toggle(i===0),'item')).join('')));
 if(id==='ui.tv.video-search')return tvShell(9,'视频搜索',search('搜索视频、用户、番剧')+chips('视频|用户|番剧|影视')+label('最近搜索')+chips('户外旅行|城市漫步')+label('热门搜索')+grid(8,4,'replay'));
 if(id==='ui.tv.wallpaper-preview')return tvShell(11,'壁纸预览',box(media('fly_4.jpg','film'),'poster')+chips('填充|适应|居中')+row(btn('沉浸预览','fullscreen')+btn('下一张','arrow_right')+btn('设为壁纸','check','primary')),'');
 if(id==='ui.tv.wallpaper-library'||id==='ui.tv.wallpaper-grid')return tvShell(11,has('wallpaper-library')?'壁纸图库':'风景壁纸',chips('风景|旅行|美食|城市',has('wallpaper-grid')?1:0)+box(many(24,i=>box(media(show(i+(has('wallpaper-grid')?2:0))[0]+'.jpg','film'),'card poster')),'wallpaperList'));
 if(id==='ui.tv.music-source')return music()+panel('每日推荐来源',choices('平台推荐|我的收藏夹|最近播放')+label('收藏夹')+item('music_2','通勤歌单','32 首'),'dialog',actions('确定'));
 if(id==='ui.tv.icons')return tvShell(11,'导航图标',label('主菜单')+list(tvNames.map((v,i)=>item(tvIcons[i],v,'',act('edit','更改图标'))).join('')));
 if(id==='ui.tv.multi-confirm')return multiview()+panel('关闭多画面？',note('以下直播间将停止播放。')+list(many(4,i=>mediaRow(i, i===0?'声音来源':'静音',''))),'dialog',actions('停止播放','继续观看',true));
 if(id==='ui.account.bili-accounts')return page('哔哩哔哩账号',label('当前使用')+list(row(avatar(6)+col('山野阿澈','已登录')+ic('check'),'item'))+label('其他账号')+list(item('add','添加账号')+item('refresh','检查登录状态')));
 if(id==='ui.chat.mini-chat')return home('history');
 if(id==='ui.chat.reconnect')return room()+panel('弹幕重连',note('连接已中断，5 秒后自动重试。')+label('重试策略')+list(item('refresh','断开后自动重连','',toggle())+slider('重试间隔',30,'5 秒')+slider('最多重试',40,'5 次')),'',actions('现在重试','停止'));
 return stateArtwork()
}
