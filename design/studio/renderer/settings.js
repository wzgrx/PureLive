// Settings are derived from the pinned catalog. Preserve the containing group when revealing a deep link.
const prefIcons=['palette','menu','film','chat_3','record_circle','account_box','apps_2','tv','database_2','cast','settings_3','information'];
const prefValues={'主题模式':'跟随系统','主题颜色':'海蓝','切换语言':'简体中文','界面模式':'自动','字体':'系统默认','首选清晰度':'原画','移动网络清晰度':'高清','画面比例':'默认比例','优先视频编码':'自动','小窗大小':'中','文字大小':'100%','音量增强':'100%','最大同时显示数量':'120 条','列间距 (横向)':'8 px','行间距 (纵向)':'8 px','首选直播平台':'哔哩哔哩','缩略图刷新间隔':'5 分钟','本地观看记录':'保留 100 条','播放时匹配视频帧率':'自动','普通页布局模式':'自动','回看缓存容量':'256 MB','进入全屏时的方向':'跟随系统','当前缓存大小':'86.5 MB','应用定时退出':'关闭','关闭窗口时':'最小化到托盘','开机窗口尺寸':'上次窗口大小','统一弹幕颜色':'原始颜色','下载目录':'下载 / PureLive'};
const prefDesc={'导航与布局':'首页底栏、平板侧栏、多画面入口','外观与主题':'主题、语言、字号、卡片与加载动画','播放与解码':'清晰度、画面比例、小窗与回看','弹幕与屏蔽':'弹幕外观、关键字和屏蔽规则','平台与刷新':'平台顺序、首选直播平台与刷新间隔','录制设置':'清晰度、保存目录与空间限制','平台账号':'登录状态、授权与账号管理','通用与网络':'启动方式、代理、日志与缓存','IPTV 直播源':'频道列表、节目单与更新间隔','遥控与投屏':'连接设备、跨屏播放','备份与同步':'导入、导出、WebDAV','关于与更新':'版本记录、许可与开源项目','多画面':'从首页菜单同时打开多个直播间。','纯黑背景':'深色模式下使用纯黑页面背景。','文字大小':'调整界面文字大小，不改变直播弹幕字号。','播放信息常驻显示':'横屏全屏时在电池旁显示时间与网速。','后台播放':'离开播放页后继续收听声音。','启用播放代理':'仅对直播音视频请求生效。','全局静音':'打开直播间时默认关闭声音。','首选清晰度':'新直播间从这个清晰度开始播放。'};
function prefControl(x,a=false){
 const t=x.title,on=!/关闭|隐藏|禁用|高级|代理|纯黑|静音|启动|硬件|时长|滚动|实验/.test(t);
 const mainIcon=prefIcons[Math.max(0,data.surfaces.filter(y=>y.id.startsWith('category.')).findIndex(y=>y.categoryKey===x.categoryKey))%12];
 const icon=[[/主题|颜色/,'palette'],[/语言/,'translate_2'],[/字体|文字|字号/,'font_size'],[/界面|画面|布局/,'layout_2'],[/时间|间隔|定时/,'time'],[/音量|声音|静音/,'volume_up'],[/首页|导航/,'menu'],[/窗口|小窗/,'picture_in_picture_2'],[/图片|封面|背景/,'image'],[/解码|硬件/,'cpu'],[/网络|代理/,'global'],[/提醒|通知/,'notification_3'],[/文件|目录/,'folder'],[/刷新/,'refresh'],[/视频|清晰度/,'film'],[/弹幕|留言/,'chat_3'],[/登录|账号/,'user'],[/播放/,'play_circle']].find(([pattern])=>pattern.test(t))?.[1]||mainIcon;const value=prefValues[t],ex=prefDesc[t]||((x.availability&&x.availability!=='通用')?x.availability:'');
 let tail=ic('arrow_right_s',17);
 if(value)tail=row(txt(value,'meta')+ic('arrow_down_s',15),'prefValue');
 else if(x.control==='toggle'||/^(开启|自动|启用|允许|禁用|展示|只显示|使用|隐藏|保持|是否|纯黑|全局静音)|始终置顶|总开关/.test(t))tail=toggle(on);
 else if(x.control==='number'||x.control==='choice')tail=row(txt(x.control==='number'?'30':'自动','meta')+ic('arrow_down_s',16));
 if(t==='主题颜色')tail=box('','swatch blue');
 const isSlider=x.control==='slider'||/文字大小|间距 \(|数量上限/.test(t);
 return box(isSlider?slider(t,55,value||(/速度|延迟/.test(t)?'120 ms':'65%')):item(icon,t,ex,tail),'prefRow'+(a?' prefFocus':''))
}
function grouped(rows,by,draw){
 let groups=new Map();
 rows.forEach(x=>{let k=x[by]||x.section||'常规';if(!groups.has(k))groups.set(k,[]);groups.get(k).push(x)});
 return [...groups].map(([k,g])=>label(k)+list(g.map(draw).join(''))).join('')
}
function preferences(target=id){
 const allCats=data.surfaces.filter(x=>x.id.startsWith('category.')),s=data.items[target]||entry;
 const subkey=target.startsWith('subpage.')?target.slice(8):s.subpageKey;let category=s.categoryKey||allCats.find(c=>c.title===s.category)?.categoryKey||'appearance',at=allCats.findIndex(x=>x.categoryKey===category);
 const index=target==='route.Settings'||has('one-pane'),split=wide||tv;
 const categoryMenu=grouped(allCats,'navGroup',v=>item(prefIcons[allCats.indexOf(v)],v.title,split?'':prefDesc[v.title],v.categoryKey==='accounts'?tag('0 / 9'):split?'':ic('arrow_right_s',18),v.categoryKey===category&&split?'on':''));
 let query=target.startsWith('search.')||has('search'),q=query?(has('search')?'画质':s.title):'';
 const navBar=search('搜索设置',q)+categoryMenu;
 if(index&&!split)return page('设置',navBar);
 if(query){
  const items=[...data.searchOnly,...data.surfaces.filter(x=>x.id.startsWith('setting.'))].filter(x=>x.title.includes(q)||q==='画质'&&/画质|清晰度/.test(x.title));
  let results=label('搜索结果',items.length+' 项')+list(items.map(x=>item('search',x.title,[x.category,x.subpage,x.cluster].filter(Boolean).join('  ›  '),ic('arrow_right_s',18),x.id===id?'prefFocus':'')).join(''));
  if(target.startsWith('search.'))results+=label('定位到设置')+list(prefControl(s,true));
  return page('搜索设置',search('搜索设置',q)+results,btn('取消','','plain'),-1,'limited')
 }
 let rows=data.surfaces.filter(x=>x.id.startsWith('setting.')&&x.categoryKey===category&&(subkey?x.subpageKey===subkey:!x.subpageKey));
 if(target.startsWith('subpage.')&&!rows.length)rows=s.rows.map(t=>({id:'',categoryKey:category,title:t,cluster:s.title}));if(!rows.length)rows=data.searchOnly.filter(x=>x.categoryKey===category);
 let title=(target.startsWith('subpage.')?s.title:s.subpage)||allCats[at]?.title||'外观与主题';
 let content=grouped(rows,'cluster',x=>prefControl(x,x.id===target));
 if(!content&&allCats[at])content=list(allCats[at].rows.map(v=>item(prefIcons[at],v)).join(''));
 if(target.startsWith('ui.settings.')&&!has('two-pane','one-pane')||target.startsWith('route.')&&!index||target.startsWith('tv.')){
  content=preferenceDetail();title=s.title;category=has('pip','mpv','hud')?'playback':'appearance'
 }
 if(index)title='外观与主题';if(target.startsWith('setting.')&&!content.includes('prefFocus'))content=label(s.cluster||title)+list(prefControl(s,true))+content;
 if(!split)return page(title,content,act('search','搜索设置'));
 return shell(row(box(head('设置')+box(navBar,'sidePref'),'settingsTree')+box(head(title,act('more_2','更多'))+box(content,'pageInner'),'settingsMain'),'settingsSplit'),6)
}
function preferenceDetail(){
 const t=entry.rows,block=(a,k='settings_3')=>list(a.map((v,i)=>item(k,v,'',i%3===2?toggle(false):ic('arrow_right_s',17))).join(''));
 if(has('room-cards'))return label('实时预览')+grid(2,2)+label('房间卡片')+list(slider('每行卡片',40,'2 列')+item('time','显示已播时长','默认关闭',toggle(false))+item('text','文字滚动','',txt('不滚动','muted')))+label('样式')+chips('紧凑|标准|大封面',1)+btn('重置当前布局','restart','plain');
 if(has('hud','hudStyle'))return label('横屏预览')+box(media('fly_2.jpg','film')+row(ic('battery_2',16)+txt('12:28')+txt('1.8 MB/s'),'hud'),'poster')+label('常驻显示')+list(item('time','时钟','仅横屏全屏显示',toggle())+item('speed','实时网速','',toggle())+item('layout_top','显示位置','',txt('左上角','muted'))+slider('字号',35,'12 px'));
 if(has('typography','fonts','danmaku-fonts','scale'))return label('预览')+box(txt('山野阿澈的直播间','strong')+txt('沿着山脊，抵达云端。  12:28','words'),'fontPreview')+(has('fonts','danmaku-fonts')?search('搜索字体')+tabs('本地字体|云端字体')+list(choices('系统默认|思源黑体|系统衬线体')):label('精细调整')+list(slider('正文',55,'100%')+slider('标题',60,'110%')+slider('辅助文字',45,'95%')+slider('按钮',55,'100%')))+btn('恢复默认','restart','plain');
 if(has('pip','background','wallpaperPane'))return label('画面预览')+box(media('fly_4.jpg','film')+(has('pip')?mini():''),'poster')+label('显示方式')+chips('填充|适应|居中')+list(slider('遮罩透明度',48,'48%')+t.map(v=>item('image',v)).join(''));
 if(has('proxy','mpv','config'))return label(has('proxy')?'网络连接':'播放配置')+list(item('settings_3',t[0]||'自定义','',toggle(true)))+field(has('proxy')?'服务器':'视频输出',has('proxy')?'127.0.0.1':'auto','computer')+field(has('proxy')?'端口':'硬件解码',has('proxy')?'1080':'auto-safe')+note(t.slice(1).join(' · '))+actions('保存');
 if(has('loaders'))return label('正在载入')+row(many(4,i=>box(ic(['loader','loader_4','loader_5','refresh'][i],29),'halo')),'swatches')+label('颜色')+swatches()+block(t);
 if(has('audience-data'))return audienceRows63('info');
 if(has('SettingsHotAreas'))return label('直播平台')+list(many(12,i=>row(logo(i)+col(data.platforms[i].name),'item')));
 if(has('SettingsDanmuShield','DanmakuSettings','LocalInteraction'))return chips(t)+field('关键词','添加想要屏蔽的内容','add')+label('弹幕管理')+block(t,'chat_3');
 return label(entry.title)+block(t)
}
function swatches(){
 return row(['#5b93f5','#8060c2','#bc4671','#cc4b3c','#c37b19','#238362','#417388'].map((c,i)=>'<div class="swatch" style="background:'+c+'">'+(i?'':ic('check',19))+'</div>').join(''),'swatches')
}
