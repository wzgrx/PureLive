function operating(){
 const mac=part.startsWith('mac-'),win=has('native-window','windows-install','tray','desktop-title');
 const file=has('files','save','directory','dragFile'),share=has('share','ios-share','iosRemote'),download=has('download-confirm','progress','new-version','download-source','failure','updateError','updateComplete');
 if(has('pip','android-float','mini-window','desktopHide'))return home()+mini()+ (has('desktopHide')?toast('已最小化到托盘，音频继续播放','headphone','恢复'):'');
 if(win||mac){
  const bar=row(logo('app')+['纯粹直播','文件','编辑','显示','播放','窗口','帮助'].map((t,i)=>txt(t,'appMenu '+(i===['mac-app','mac-file','mac-edit','mac-view','mac-play','mac-window','mac-help'].indexOf(part)?'here':''))).join('')+spacer+ic('wifi',16)+txt('12:28'),'desktopMenu');
  const menu=(entry.rows?.length&&!id.startsWith('detail.')?entry.rows:has('macControls')?['播放 / 暂停','上一个房间','下一个房间','全屏']:['还原','移动','大小','最小化','最大化','关闭']);
  if(has('windows-install'))return home()+panel('安装纯粹直播',row(logo('app')+col('已准备好安装','关闭正在运行的客户端后继续。'),'profile')+field('安装位置','应用程序 / PureLive','folder'),'dialog',actions('安装'));
  return home()+(mac?bar:'')+(has('mac-title','desktop-title')?'':panel('',menu.map((t,i)=>item('',t,'',mac?txt(['⌘ ,','⌘ O','⌘ W','⌘ Q'][i]||'','meta'):'','menuItem'+(has('macControls')?' disabled':''))).join(''),'popup systemMenu '+part))
 }
 if(download){
  const fail=has('failure','updateError'),done=has('updateComplete'),running=has('progress')||done||fail;
  return versions()+panel(running?fail?'下载中断':done?'下载完成':'正在下载':'发现新版本',row(logo('app')+col('纯粹直播','安装包  ·  58.4 MB'),'profile')+(running?label(done?'58.4 MB / 58.4 MB':'34.6 MB / 58.4 MB',done?'100%':'59%')+track(done?100:59)+note(fail?'网络连接已断开，已保留下载进度。':done?'安装文件已保存到下载目录。':'下载完成后可以手动安装。'):has('download-source')?choices('GitHub Releases|备用下载源'):txt('修复播放控制栏布局，优化小窗和电视遥控器操作。','words paragraph')),'dialog',actions(fail?'重试':done?'打开文件':running?'暂停':'下载',running?'稍后':'取消'))
 }
 if(file)return home()+panel(has('directory')?'选择目录':has('save')?'保存到':'选择文件',(has('save')?field('文件名','PureLive-backup.json'):'')+label('本机  /  下载')+list(item('folder','PureLive')+item('folder','录制文件')+item('file_list_3','PureLive-backup.json','268 KB',tag('JSON')))+(has('dragFile')?note('无法导入此文件。请选择 JSON 备份文件。','error_warning'):''),'',actions(has('save')?'保存':'选择'));
 if(share)return room()+panel('分享直播间',mediaRow(0,'哔哩哔哩 · 直播中','')+row(['file_copy','link','qr_code','more'].map((n,i)=>box(ic(n,23)+txt(arr('复制|链接|二维码|更多')[i]),'shareAct')).join(''),'shareRow')+list(item('external_link','在浏览器打开')+item('share_forward','通过其他应用分享')));
 if(has('licenses'))return page('开放源代码许可',search('筛选组件')+label('依赖与字体')+list(['Flutter','Dart','Noto Sans SC','Material Icons','Remix Icon','media_kit'].map(t=>item('file_list_3',t)).join('')),'',-1,'limited');
 if(has('browser'))return room()+askBox('在外部浏览器打开？','https://live.bilibili.com/135627','打开');
 if(has('ios-keys'))return room()+panel('键盘快捷操作',choices('播放或暂停    空格|打开列表    ⌘ L|退出全屏    Esc'),'dialog');
 return home()+panel('关闭窗口',choices('最小化到托盘|退出应用')+item('checkbox_blank','记住选择','',''),'dialog',actions('确认'))
}
function components(){
 const samples={
 type:()=>label('主题色')+swatches()+label('文字层次')+list(['直播间标题','页面正文','主播与来源','状态和时间'].map((t,i)=>row(txt(t,['strong','name','words','muted'][i])+spacer+txt([18,15,14,12][i]+' px','meta'),'item')).join('')),
 control:()=>label('搜索与输入')+search()+field('主播备注','旅行区主播','edit')+label('设置项')+list(item('chat_3','显示弹幕','仅在播放器内显示',toggle())+slider('弹幕透明度',82,'82%'))+actions('保存'),
 media:()=>label('直播卡片')+grid(2,2)+label('播放队列')+list(mediaRow(0)+mediaRow(1)),
 nav:()=>label('平台选择')+platforms(0,false,5)+label('标签页')+tabs('关注|热门|分区')+label('筛选')+chips('全部|直播中|未开播|特别关注')+label('导航栏')+box(nav(1),'navPreview'),
 chat:()=>chat(),notice:()=>note('切换直播间后，播放设置将自动保存。')+empty('history','暂无观看记录','打开直播间后，最近看过的内容会显示在这里。','去看看')+toast('已保存','check')
 };
 return page(entry.title,samples[part](),'',-1,'limited kit')
}
