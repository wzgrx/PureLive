// Context matters: transient UI is always drawn over its originating task.
function tagsList(){
 return list(arr('特别关注|户外旅行|音乐|游戏|美食|本地生活').map((t,i)=>row(box('','dot g'+i)+col(t,(11-i)+' 个直播间')+(has('SettingsTags')?act('more_2','更多'):toggle(i===0||i===1)),'item')).join(''))
}
function siteList(){
 return list(many(35,i=>row(logo(i)+col(data.platforms[i].name)+ic(i===0?'checkbox_circle_fill':'checkbox_blank_circle',19),'item')))
}
function organize(){
 let h=home();
 if(has('actions'))return h+panel('',list([['user','我的账号'],['layout_grid','多画面'],['history','观看记录'],['film','直播回放'],['tv','IPTV 直播源'],['settings_3','设置']].map(a=>item(...a)).join('')),'popup');
 if(has('tag-delete'))return h+askBox('删除“户外旅行”标签？','会解除 10 个直播间与此标签的关联，保留对主播的关注。','删除',true);
 let content=tagsList();
 if(has('tag-editor'))content=field('标签名称','户外旅行','price_tag_3')+field('备注','写下分组说明','edit',true)+label('标签颜色')+swatches();
 if(has('tag-detail'))content=label('户外旅行','10 个直播间')+list(many(6,i=>mediaRow(i,'直播中',act('more_2','更多'))));
 if(has('platforms'))content=search('搜索平台')+siteList();
 if(has('cards'))content=label('卡片大小')+chips('XS|S|M|L|XL',2)+grid(4,2)+slider('卡片间距',40,'8 px');
 if(has('manual-order'))content=note('拖动手柄，或使用上下箭头调整顺序。')+many(7,i=>row(ic('draggable',19)+avatar(i)+col(show(i)[2])+act('arrow_up','上移')+act('arrow_down','下移'),'item'));
 if(has('list-order'))content=choices('默认排序|最近开播|人气优先|手动排序')+label('直播卡片')+list(item('time','显示已播时长','',toggle(false))+item('text','文字滚动','',txt('不滚动','muted')));
 if(has('batch-tags','room-tags','card-tags','choose-tags'))content=label('已选 3 个直播间','新建标签')+chips('加入标签|移除标签')+tagsList();
 return h+panel(entry.title,content,'',actions('保存'))
}
function section(){
 if(group==='home')return home();
 if(group==='chat')return has('local-history')?room()+panel('本地弹幕记录',search('查找本地弹幕')+list(many(6,i=>item('message_3',talk[i][1],'今天 12:2'+i)))):has('diagnostics')?utility():room();
 if(group==='multi')return multiview()+panel(entry.title,choices(entry.rows)+slider('透明度',75,'75%'),'',actions('应用'));
 return home('area')+panel('选择平台',siteList())
}
function sourcePage(){
 if(group==='tv'){
  if(part.startsWith('music-')||has('song'))return music();
  if(part.startsWith('multi-'))return multiview();
  if(has('room-settings','quality','line','gain','switch','timer','rewind','chat','super','screenshot','controls','channel','playback-state'))return room(true);
  if(part.startsWith('video-'))return television('video-home');
  if(has('mode','icon-picker','colors','wallpaper-send','wallpaper-display','platforms','wallpaper-clear'))return tvSettings();
  return television('fav')
 }
 if(group==='settings')return preferences('route.Settings');
 if(group==='data')return backup();
 if(group==='multi')return multiview();
 if(group==='iptv')return iptv();
 if(group==='search')return discover();
 if(group==='replay')return has('clear')?archive():room(false,true);
 if(group==='record')return records();
 if(group==='room'||group==='chat'||group==='remote')return room();
 if(group==='discover')return home('area');
 if(part.includes('history'))return home('history');
 return home()
}
function confirmAction(){
 const reset=/reset|defaults/.test(part),destructive=/delete|remove|unfollow|clear|erase|cache|cancel|prune/.test(part);
 const messages={
  'clear-history':'清空此设备的观看记录？已关注的主播和录制文件将保留。',
  'clear-session':'清除本场直播已保存的留言和弹幕记录？',
  'clear-journal':'清空本地观看时长与统计数据？清除后无法恢复。',
  'alert-limit':'以后只有选中标签里的主播开播时才会提醒你。',
  'unfollow':'取消关注山野阿澈后，这个直播间将从关注列表中移除。',
  'pre-follow':'设置标签前需要先关注此主播。现在关注山野阿澈？',
  'follow-and-tag':'关注山野阿澈并添加到“户外旅行”？',
  'relate-merge':'合并两个平台的直播间？之后可从同一张卡片选择来源。',
  'relate-remove':'解除关联后，两个直播间将恢复为独立卡片。',
  'custom-follow':'将“户外旅行”分区加入关注列表？',
  'default-platform':'下次打开热门或分区时将优先显示哔哩哔哩。',
  'clear':'仅清空本机斗鱼回放的观看记录和进度。直播历史、其他平台和录制文件会保留。',
  'delete':'将“雪山之巅”从录制列表移除。已保存的录像文件仍保留。',
  'erase':'同时删除本地录像与记录？文件删除后无法恢复。',
  'cache':'释放约 86 MB 缓存。下次查看直播列表时将重新获取封面。',
  'exit':'退出纯粹直播？当前播放将停止。',
  'multi-confirm':'离开多画面并停止当前播放？',
  'wallpaper-clear':'恢复默认背景。原始图片会继续保存在设备上。',
  'installer-permission':'安装更新需要允许此来源安装应用，请到系统设置中确认。',
  'lan-permission':'连接同一局域网内的电视，需要允许访问本地网络。',
  'native-notice':'是否允许纯粹直播发送开播与录制通知？',
  'native-storage':'选择可写入的文件夹，用于保存录制文件。',
  'native-battery':'允许应用在后台继续播放或录制？',
  'notification-system':'系统通知已关闭。可以在系统设置中开启直播通知。',
  'windows-blocked':'系统未能启动安装程序。可打开下载目录并手动检查安装文件。'
 };
 const yes=reset?'重置':destructive?has('unfollow')?'取消关注':/clear|cache/.test(part)?'清空':'删除':group==='system'?'前往设置':'确定';
 const body=messages[part]||(reset?'当前自定义设置将恢复为默认值。其他设置不变。':destructive?'确认'+entry.title.replace('确认','')+'？该操作无法撤销。':'确定要'+entry.title.replace('确认','')+'吗？');
 return askBox(entry.title,body,yes,destructive)
}
function formLayer(){
 const fields=entry.rows.filter(t=>!['保存','确认','确定','取消','清空','完成','删除','添加','清除'].includes(t));
 const clock=/time|position/.test(part)&&!has('connection-time','timer-number');
 let form=clock?box(chips('每天|工作日|自定义')+row(btn('19','arrow_down_s')+txt('时')+btn('30','arrow_down_s')+txt('分'),'timePick')+note('按设备本地时间执行。')):'';
 if(!clock)form=(fields.length?fields:['名称']).map((t,i)=>{
  if(/预览|说明/.test(t))return note(t);
  if(/平台|类型|范围|选择|模式|筛选/.test(t))return item('list_check',t,'',ic('arrow_down_s',16));
  const v=/数字|时长|次数|容量|大小|上限|间隔|秒|分钟|数值/.test(t)||part.includes('number')?'30':/链接|地址|网址|url/i.test(t+part)?'https://example.org/live':/昵称|备注|标题|名/.test(t)?'户外旅行':'请输入'+t;
  return field(t,v,i===0?'edit':'',/文本|备注|短语/.test(t))
 }).join('');
 if(has('directory'))form=field('录制目录','下载 / PureLive','folder')+btn('选择目录','folder_open','plain');
 if(/refresh-(job|view)-editor/.test(part))form+=chips('全部关注|指定标签|当前分组');
 return panel(entry.title,form,'dialog',actions('保存'))
}
function selectionLayer(){
 if(plan.kind==='speed'){
  const rates=['0.5','0.75','1.0','1.25','1.5','1.75','2.0','2.5','3.0'];
  return panel('播放速度',box(rates.map((t,i)=>btn(t+'×','',i===2?'pale rate':'rate')).join(''),'rates')+slider('自定义倍速',20,'1.00×')+btn('恢复正常速度','restart','plain'))
 }
 let v=entry.rows.filter(t=>!['确定','确认','保存','取消','完成','返回'].includes(t));
 const map={
  'quality':'原画 1080P60|蓝光|超清|高清','direct-quality':'原画 · 1080P60|蓝光|超清|高清','direct-line':'线路 1|线路 2|线路 3','line':'线路 1|线路 2','multi-line':'线路 1|线路 2','video-quality':'1080P|720P|480P','music-quality':'标准|高品质|无损音质','music-mode':'列表循环|单曲循环|随机播放','history-limit':'最近 50 条|最近 100 条|最近 500 条|不限制','timer':'15 分钟|30 分钟|60 分钟|自定义','page-size':'自动|每页 12 个|每页 24 个|每页 48 个','language':'跟随系统|简体中文|繁體中文|English','font-style':'常规|中等|粗体','mode':'自动|手机|平板|电视','spacing':'紧凑|标准|宽松','paging':'自动|12 条|24 条|48 条','window-size':'记住上次大小|1280 × 720|1440 × 900|自定义','background-fit':'填充|适应|拉伸|居中','scope':'全部平台|当前平台|选择平台','close':'最小化到托盘|直接退出|每次询问','refresh-date':'每天|工作日|周末|自定义日期','timeout':'30 秒|60 秒|120 秒|自定义','max-size':'1 GB|2 GB|4 GB|不限制','rewind':'30 秒|1 分钟|3 分钟|5 分钟'
 };
 if(map[part])v=arr(map[part]);
 let content=choices(v);
 if(/tag/.test(part))content=chips('全部|已选择')+tagsList();
 if(has('platforms','area-platforms','fallback-platform','prefer-platform','platform-search','phone-view'))content=search('搜索平台')+siteList();
 if(/color/.test(part))content=label('预览')+swatches()+slider('饱和度',76,'76%')+slider('亮度',90,'90%')+field('颜色值','#5B93F5');
 if(has('queue','add-queue','related','open-link','shared-overlay','overlay-choice'))content=field('直播间链接','https://live.bilibili.com/135627','link')+mediaRow(0,'已识别直播间',tag('可打开'))+chips(v);
 if(has('queue-confirm','switch','room-list','picker','picker-source','automation-targets','fallback-area','fallback-followed','order-shared','room-order','list-choice'))content=search('搜索直播间')+chips('全部|关注|历史')+grid(8,2,'switch');
 if(has('timer','gain','rotation-order','multi-overlay','overlay-preset','multi-layout','multi-quality'))content+=slider(v[0]||'数值',60,'60%');
 if(has('wallpaper-send','phone-input','lan-permission'))content=codeGraphic('请在同一网络下使用手机扫码')+content;
 if(has('icons','icon-picker'))content=box(tvIcons.map((k,i)=>btn(tvNames[i],k,i===0?'pale':'')).join(''),'rates');
 if(has('multi-danmaku','room-settings','chat','super','music-queue','video-comments','video-parts','scenes','direct','cast','keyword','local-style','overlay','details','portrait','volume')){
  content=has('video-comments','super')?many(8,message):has('music-queue','video-parts','scenes')?many(7,i=>mediaRow(i,'第 '+(i+1)+' 段')):has('cast')?list(item('tv','客厅电视','同一局域网')+item('refresh','重新搜索')):has('keyword')?search('输入关键词')+choices(v):has('direct')?field('播放地址','https://example.org/live.m3u8','link')+btn('复制链接','file_copy','plain'):list(v.map((t,i)=>item('settings_3',t,'',toggle(i%2===0))).join(''))
 }
 if(has('notification','notification-disabled','record-notice','battery','all-files','release','download-dir','quit-record'))content=note(entry.title,'information')+content;
 return panel(entry.title,content,plan.kind==='sheet'?'':'dialog',actions(has('open-link')?'打开':'确定'))
}
function overlay(){
 if(has('mini','mini-player','mini-chat'))return home();
 if(has('restore','multi-full'))return multiview()+toast('已恢复上次的画面布局');
 if(has('music-mini'))return television('fav')+box(mediaRow(0,'播放中 · 01:28',act('pause','暂停'),'晴天'),'miniMusic');
 if(has('jump','link'))return discover()+panel('识别到直播链接',mediaRow(0,'哔哩哔哩 · 直播中',''),'dialog',actions('进入直播间'));
 if(has('history-filter'))return home('history')+panel('筛选观看记录',search('主播或直播间')+chips('今天|近 7 天|近 30 天')+platforms(-1,true,5),'',actions('筛选'));
 if(has('login-required','cellular','stop-alert','capture','video-login'))return sourcePage()+askBox(entry.title,has('cellular')?'正在使用移动数据，继续播放会消耗流量。':has('capture')?'屏幕内容将共享给已连接的接收端。':has('stop-alert')?'录制结束后文件将写入本地目录。':'请登录对应平台后再试。',has('stop-alert')?'停止录制':'继续');
 if(has('live-notice','media-notice','screen-notice','coverage','screenshot','float-tip'))return sourcePage()+toast({'live-notice':'山野阿澈开播了','media-notice':'当前正在后台播放','screen-notice':'已开始共享屏幕','coverage':'正在搜索 7 个平台','screenshot':'截图已保存','float-tip':'拖动小窗可移动位置'}[part],'information');
 return room()
}
function layer(){
 if(plan.kind==='overlay')return overlay();
 if(group==='room'&&has('portrait','details','volume'))return watchPanel();
 const base=sourcePage();
 if(plan.kind==='confirm')return base+confirmAction();
 if(plan.kind==='form')return base+formLayer();
 if(plan.kind==='menu')return base+panel('',entry.rows.map((t,i)=>item(/删除|清空/.test(t)?'delete_bin':/分享/.test(t)?'share':/关注/.test(t)?'heart_3':['settings_3','edit','list_check','file_copy','time'][i%5],t,'','','menuItem')).join(''),'popup');
 return base+selectionLayer()
}
