// Long-running tasks: make progress and the next safe operation legible.
function records(){
 if(has('player'))return room(false,true);
 if(has('RecordSettings'))return page('录制设置',grouped(data.searchOnly.filter(x=>x.categoryKey==='recording'),'cluster',x=>prefControl(x)),act('restart','恢复默认'),-1,'limited');
 let active=has('recWait')?2:has('recFinish')?1:has('recFail')?3:0;
 const statuses=['录制中','正在保存','等待开播','保存失败','已完成'],amount=['1.42 GB  ·  00:32:07','写入文件中  ·  92%','开播时自动开始','录制目录不可用','680 MB  ·  00:15:24'];
 let lead=has('recLimit')?note('可用空间仅剩 1.2 GB，约可继续录制 18 分钟。','error_warning'):has('recFail')?note('无法写入当前目录，请选择可用文件夹。'):'';
 let body=lead+many(5,j=>{
  const i=(j+active)%5;
  return list(mediaRow(j,amount[i],tag(statuses[i],i===3?'alert':''))+(i<2?track(i===1?92:38):'')+row(txt(i===4?'今天  12:03':'原画 · 1080P','meta')+spacer+btn(['停止','正在保存','取消等待','更换目录','播放'][i],['stop_circle','loader_4','time','folder','play'][i],'plain')+act('more_2','更多'),'filterline'),'job')
 });
 if(is('files'))body=label('本地录制')+list(many(8,i=>mediaRow(i,'2026-11-18  ·  480 MB',act('play','播放'),show(i)[2]+'.mp4')));
 if(is('empty','error'))body=empty('folder_video',is('error')?'无法读取录制目录':'暂无录制任务','在直播间菜单中选择录制，任务会出现在这里。',is('error')?'选择目录':'');
 let h=shell(head('录制中心',act('folder_video','本地文件')+act('settings_3','设置')+act('search','搜索'),'menu')+box(chips('全部 5|进行中 2|等待开播 1|已保存 1|异常 1')+body,'pageInner limited'),3);
 if(has('panel','task','filters'))h+=panel(entry.title,has('filters')?choices('全部|进行中|等待开播|已保存|异常'):mediaRow(0,'原画  ·  线路 1')+list(entry.rows.map((t,i)=>item(['film','folder','time','settings_3'][i%4],t)).join('')),'',actions('完成'));
 return h
}
function multiview(){
 const orientation=!wide&&!tv&&!land,duo=is('duo')||has('tvDual'),over=is('overlay')||has('multiSwap'),mute=has('multiMute');
 const count=duo||over?2:4,focus=is('alternate')||has('selected','multiSwap')?1:0,emptySlot=is('add');
 const wall=box(many(count,i=>{
  const add=emptySlot&&i===1;
  return box((add?box(ic('add_circle',31)+txt('点击选台'),'slot'):media(show(i+(has('multiSwap')?4:0))[0]+'.jpg','film')+row(txt((i+1)+'  '+show(i)[2])+spacer+ic(mute||i!==focus?'volume_mute':'volume_up',18),'cellLabel')),'cell'+(i===focus?' active aim':''))
 }),'wall '+(over?'overlayWall':duo?'duoWall':''));
 const controls=row(chips('单画面|2 × 1|2 × 2|1 + 3',duo?1:over?3:2)+spacer+act(mute?'volume_mute':'volume_up','声音')+act('stack','布局'),'multibar');
 const pick=box(label('第 '+(focus+1)+' 格选台','点击切换')+search('搜索主播、标题或房间号')+chips('关注|历史记录|热门')+many(6,i=>mediaRow(i,'直播中',ic(i===focus?'checkbox_circle_fill':'add_circle',22))),'pickList');
 const w=box(wall+pick,'multiContent '+(orientation?'vertical':'horizontal'));
 return shell(head('多画面',act('more_2','菜单')+act('equalizer','设置')+act('fullscreen','全屏'))+controls+w)+(has('wallDetach')?toast('外接屏已断开，画面移回主窗口'):has('mode')?panel('画面布局',choices('单画面|双画面|四画面|主辅画面',2)):'')
}
function iptv(){
 let content=search('搜索频道')+chips('全部频道|收藏|卫视|体育|纪录片')+label('正在播出')+many(9,i=>row(txt((i+1).toString().padStart(2,'0'),'meta')+media(show(i)[0]+'.jpg','thumb')+col(arr('旅行卫视|城市频道|体育频道|人文纪实|少儿频道|电影频道|生活频道|新闻频道|音乐频道')[i],(11+i%2)+':30  ·  '+show(i)[1])+act(i%3?'star':'star_fill','收藏'),'mediaRow'));
 if(has('iptvSync'))content=note('节目单更新失败，仍使用昨天的节目单。')+btn('重试','refresh','plain')+content;
 if(is('empty','error'))content=empty('tv','还没有可播放的频道','导入网址、本地文件或粘贴频道列表。','添加直播源');
 const guide=has('epg','epg-wide','catchup','iptvEmpty');
 const epg=chips('昨天|今天|明天|周六|周日',1)+(has('iptvEmpty')?empty('calendar_2','未匹配节目单','请核对频道名称或选择其他节目源。','匹配节目单'):list(many(9,i=>item(i===2?'play_circle':'time',(10+i)+':00   '+show(i)[1],'',i===2?tag('直播中'):i<2?btn('回看','replay_10','plain'):txt('预约','link')))));
 let html=page('IPTV 直播源',guide?wide?row(box(content,'feed')+box(epg,'feed'),'foldGrid'):epg:content,act('add','添加')+act('more_2','更多'));
 if(!guide&&!has('Iptv','channels','popular','iptvSync')){
  let a=has('origin')?choices('网络链接|本地文件|粘贴文本'):has('interval')?choices('手动更新|每 6 小时|每天|每周',2):has('delete','replace')?txt(has('delete')?'移除这个直播源及其节目单？其他直播源不受影响。':'保留匹配频道的收藏，替换已有频道列表。','words paragraph'):has('iptvRtp')?list(item('tv','旅行卫视','RTP · 组播频道',tag('已识别'))+item('tv','城市频道','UDP · 组播频道',tag('已识别')))+note('需要在支持组播的局域网内播放。'):field('名称','家庭电视')+field(has('ua')?'User-Agent':has('path')?'文件':has('text')?'频道文本':'链接',has('ua')?'默认':has('path')?'频道列表.m3u':has('text')?'旅行卫视, https://example.org/live.m3u8':'https://example.org/tv.m3u','',has('text'));
  html+=panel(entry.title,a,'dialog',actions(has('delete')?'移除':'确认','取消',has('delete')))
 }
 return html
}
function codeGraphic(labelText='使用手机扫码'){
 // Decorative, non-scannable fixture. No token or address is embedded.
 return box(box(many(23*23,i=>{let x=i%23,y=i/23|0,q=x>=16?x-16:x,r=y>=16?y-16:y;let ink=(q<7&&r<7&&!(x>=16&&y>=16))?Math.max(Math.abs(q-3),Math.abs(r-3))!==2:Math.sin(i*i*23.17)>0;return '<s class="'+(ink?'ink':'')+'"></s>'}),'matrix')+txt(labelText,'words muted'),'scan')
}
function accounts(){
 const login=has('BiliBiliQRLogin','qr-status','qrExpired','qrWait','QrScan');
 const expired=has('qrExpired'),wait=has('qrWait','qr-status');
 let content=label('已登录  1 / 9')+note('登录后可使用平台提供的清晰度、弹幕和关注同步。')+label('国内平台')+list([0,1,2,3,4,15,8,5,6].map((p,i)=>row(logo(p)+col(data.platforms[p].name,i===0?'已登录 · 山野阿澈':'未设置')+ic('arrow_right_s',17),'item')).join(''));
 let title='平台账号';
 if(login){
  title=has('QrScan')?'扫码登录':'哔哩哔哩登录';
  content=box(logo(0)+txt(wait?'已扫码，请在手机上确认':expired?'二维码已过期':'使用哔哩哔哩扫码登录','strong')+(wait?box(ic('smartphone',40),'halo'):codeGraphic(expired?'此二维码已失效':'请使用手机上的扫一扫'))+btn(expired?'刷新二维码':wait?'重新扫码':'切换登录方式','refresh','pale'),'centerTask')
 }else if(has('Mine','UserManage','loginCloud')){
  title='我的';content=row(avatar(6)+col('本地用户','已关注 32 个直播间'),'profile')+(has('loginCloud')?note('云账号已停用，可将本地数据导出或迁移到 WebDAV。'):'')+label('数据管理')+list(item('user','平台账号')+item('database_2','本地备份')+item('cloud','WebDAV 同步')+item('history','观看记录'))
 }else if(!has('SettingsAccount','bili-accounts','sign-out')){
  title=entry.title;
  const web=has('BiliBiliWebLogin','web','xhs','SignIn','Soop');
  content=web?row(ic('lock',17)+txt('平台登录页')+spacer+ic('refresh',18),'address')+box(logo(has('xhs')?15:0)+txt('请在平台完成登录','strong')+btn('继续登录','external_link','primary')+note('登录成功后返回应用。'),'centerTask'):(has('cookieBad','douyu-renew')?note('当前登录信息已失效，请重新登录。','error_warning'):'')+label('登录方式')+chips('手动填写|网页登录')+field('Cookie','粘贴平台登录信息','key_2',true)+note('登录信息只在本机使用，请勿分享。')+actions('验证并保存');
 }
 return page(title,content,act('question','帮助'),-1,'limited')+(has('sign-out')?askBox('退出登录','清除此设备上的登录信息？本地关注和观看记录将保留。','退出',true):'')
}
function backup(){
 const restore=has('restore-mode','restoreAsk','preview','overwrite','receive-preview'),cloud=has('WebDavPage','webdav-config','webdavConflict','webdav-help','webdav-illustration');
 let content=label('数据备份')+list(item('download','导出到本地','保存在你选择的位置')+item('upload','从文件恢复')+item('cloud','WebDAV 同步')+item('time','自动备份','',toggle()))+label('最近的备份')+list(many(4,i=>item('file_zip','PureLive · 11 月 '+(27-i)+' 日','本地备份  ·  268 KB',act('more_2','更多'))));
 if(cloud)content=(has('webdavConflict')?note('验证失败。云端没有写入新内容，请检查地址与授权。','error_warning'):'')+field('服务器地址','https://example.org/dav','cloud')+field('用户名','本地账号','user')+field('密码','••••••••','lock')+field('远程目录','/PureLive','folder')+row(btn('测试连接','link','plain')+spacer+btn('保存','','primary'),'filterline')+(has('webdav-help','webdav-illustration')?note('使用服务商提供的 WebDAV 地址与专用授权密码，先测试连接再保存。'):'');
 let html=page(cloud?'WebDAV':'备份与同步',content,'',-1,'limited');
 if(restore||has('contents','send-parts','auto-content'))html+=panel(restore?'确认恢复内容':'选择备份内容',(restore?chips('合并数据|覆盖本机',has('overwrite')?1:0)+note(has('overwrite')?'将替换所选本机数据，请先备份。':'添加缺少的内容，保留本机已有记录。'):'')+box(['关注的直播间  ·  32','分组标签  ·  6','观看记录  ·  128','应用设置  ·  48','本地弹幕  ·  15'].map((t,i)=>choice(t,i<3,'checkbox_circle')).join(''),'choices'),'',actions(restore?'恢复':'保存'));
 if(has('auto','auto-interval','auto-count'))html+=panel(entry.title,has('auto-count')?choices('最近 3 份|最近 7 份|最近 30 份',1):choices('每天|每周|每月|不自动备份',1),'dialog',actions('应用'));
 if(has('tv-scan'))html+=panel('从电视接收',codeGraphic('在同一局域网内扫码配对'),'dialog');
 return html
}
function remote(){
 if(has('send-parts','receive-preview'))return backup();
 const dpad=has('PlaybackRemote','dpad','web-remote','phone-read'),mirror=has('screen','ScreenMirror','web-mirror'),manual=has('manual','address','phone-form','pair-code','web-pair'),rejected=has('remoteRefuse','tvPair')||is('error','lost');
 let content=label('附近的设备')+list(item('tv','客厅电视',rejected?'连接已断开':is('connected')||dpad?'已连接':'同一局域网',tag(rejected?'重连':'连接'))+item('computer','书房电脑','等候连接'))+label('配对方式')+list(item('qr_scan','扫码配对')+item('key_2','输入配对码')+item('link','手动输入地址'));
 if(dpad)content=mediaRow(0,'客厅电视 · 正在播放',act('pause_fill','暂停'))+box(many(9,i=>[1,3,4,5,7].includes(i)?i===4?btn('确定','','primary'):act(({1:'arrow_up_s',3:'arrow_left_s',5:'arrow_right_s',7:'arrow_down_s'})[i]):'<s></s>'),'dpad')+row(act('arrow_go_back','返回')+act('home_4','主页')+act('menu','菜单'),'remoteKeys')+slider('电视音量',55,'55%');
 else if(mirror)content=box(media('fly_2.jpg','film'),'poster')+list(item('shareScreenActive','客厅电视','屏幕镜像 · 1080P',btn('停止','','plain')))+note('共享期间，设备上的通知也可能出现在电视上。');
 else if(manual)content=(has('pair-code','web-pair')?codeGraphic('也可以使用手机扫码'):field('设备地址','192.168.1.12','computer'))+field('配对码','3  8  1  4  0  2','key_2')+actions('连接');
 else if(has('allow','sender','receiver','push'))content=label('等待授权')+list(item('smartphone','客厅手机','请求连接到当前设备'))+choices(entry.rows)+actions('允许','拒绝');
 else if(rejected||has('phone-result'))content=empty('link_unlink',rejected?'连接请求未通过':'已配对',rejected?'请在电视端确认，或重新发起连接。':'现在可以使用手机遥控电视。',rejected?'重试':'开始遥控');
 return page(dpad?'播放遥控':mirror?'屏幕镜像':entry.title,content,act('refresh','刷新'),-1,'limited')
}
function versions(){
 if(has('Splash'))return shell(box(logo('app')+txt('纯粹直播','strong'),'splash'));
 if(has('VersionHistory','VersionPage'))return page('版本记录',search('查找版本')+label('当前版本')+list(item('check','6.0.0','界面与播放体验更新',tag('当前')))+label('历史版本')+list(['5.8.0','5.7.0','5.6.6','5.6.5'].map(t=>item('history',t,'查看更新说明')).join('')),'',-1,'limited');
 return page('关于',box(logo('app')+txt('纯粹直播','strong')+txt('Astra 6.3  ·  设计预览','muted'),'centerTask')+list(item('refresh','检查更新')+item('history','版本记录')+item('github','项目主页')+item('file_list_3','开源许可')),'',-1,'limited')
}
function utility(){
 if(has('Iptv'))return iptv();
 if(has('WebDavPage','Backup'))return backup();
 if(has('FollowBatch'))return home();
 if(has('WebSearch'))return discover();
 let content=list(entry.rows.map((t,i)=>item(['settings_3','database_2','tools','file_list_3'][i%4],t)).join(''));
 if(has('WatchJournal','journal','journalRange'))content=chips('今天|近 7 天|近 30 天|自定义',has('journalRange')?3:1)+(has('journalRange')?field('统计范围','11月 1 日   —   11月 30 日','calendar_2'):'')+label('观看时长','累计 12 小时 36 分')+box(many(7,i=>'<div><s style="height:'+([38,70,98,52,87,105,65][i])+'px"></s>'+txt('一二三四五六日'[i],'meta')+'</div>'),'statbars')+label('常看主播')+many(6,i=>mediaRow(i,(6-i)+' 小时 '+(14+i)+' 分钟',txt('# '+(i+1),'link')));
 if(has('Logs','diagnostics','tvLogs'))content=search('筛选日志')+chips('全部|播放|弹幕|网络|错误')+list(many(15,i=>item(i%4?'information':'error_warning',arr('加载播放线路|弹幕连接完成|读取本地配置|恢复播放器')[i%4],'12:28:'+String(58-i).padStart(2,'0'))));
 if(has('SettingsTags'))content=tagsList();
 return page(entry.title,content,act(has('Logs')?'share_forward':'add','更多'),-1,'limited')
}
