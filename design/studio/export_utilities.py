"""Utility screens. Update vocabulary and control kinds here, export for both renderers."""
from pathlib import Path
import json
root=Path(__file__).resolve().parent
pages={}
def page(name,title,*actions,kit=False):
 global doc
 doc=dict(title=title,actions=list(actions),groups=[])
 pages[('kit.' if kit else 'route.')+name]=doc
def group(title,*rows):
 items=[]
 for row in rows:
  if isinstance(row,dict):items.append(row);continue
  ident,spec,content,*notes=row.split('|')
  icon,kind=spec.split(':')
  value=None
  opts=[]
  if kind.startswith('='):
   opts=kind[1:].split('/');value=opts[0];kind='pick'
  if kind in ('+','-'):value=kind=='+';kind='toggle'
  items.append(dict(id=ident,icon=icon,kind=kind,title=content,detail=notes[0] if notes else '',initial=value,options=opts,needs=notes[1] if len(notes)>1 else ''))
 doc['groups'].append(dict(title=title,rows=items))
def action(name,icon,title):
 return dict(id=name,icon=icon,title=title)
page('QrScan','扫描二维码',action('torch','flashlight','手电筒'),action('camera','camera_switch','切换镜头'))
page('WebDavPage','WebDAV 云端同步',action('refresh','refresh','刷新'))
group('当前服务器','server|database_2:go|家庭云盘|PureLive / 备份','upload|upload_2:primary|上传当前备份','auto|time:go|自动备份|尚未设置计划')
group('云端目录','folder|folder:go|收藏备份|文件夹 · 3 项',*[f'backup{i}|file_list_3:go|PureLive · {12-i} 月备份|配置与关注 · {268+15*i} KB' for i in range(10)])
page('VersionPage','检查与安装更新',action('check','refresh','重新检查'))
group('发布信息','source|global:go|GitHub 官方源|在应用内下载并校验，或交给浏览器','release|file_list_3:go|本次更新说明|功能与已知限制','history|history:go|版本历史|按版本、日期、文件名或关键词查找')
group('安装包','package|download_2:go|下载并校验|离线示例，不会下载真实文件','updateFolder|folder:go|下载目录|应用默认目录','updateAutomatic|refresh:+|自动检查更新','external|global:go|在浏览器中查看发布页','copy|file_copy:go|复制发布页地址')
for name in ['Recorder','RecordPage']:
 page(name,'录制中心',action('folder','folder_video','录制目录'),action('settings','settings_3','录制设置'))
page('RecordSettings','录制设置',action('reset','restart','恢复录制默认值'))
group('基础配置','recQuality|film:=原画/蓝光8M/蓝光4M/超清/流畅|默认录制清晰度','pinyin|folder:-|使用拼音文件夹名|以主播名创建目录','danmu|chat_3:-|同时录制弹幕|另存同名 XML，包含昵称和消息，可在录制中心导出','gift|gift:-|录制弹幕时包含礼物|保存弹幕时包含礼物连击和醒目留言，也适用于单独开启弹幕的房间',
 'remuxMP4|folder_video:+|完成后尝试转封装为 MP4',
 'clipLimitMB|database_2:=不限/256 MiB/512 MiB/1024 MiB/2048 MiB/4096 MiB/8192 MiB/16384 MiB|单个文件上限')
group('录制文件','location|folder:go|Pure Live 录制文件目录|使用应用默认目录','oldClips|folder_video:go|导入旧版录制|复制到当前录制库','cap|database_2:-|限制录制文件总大小','capacity|database_2:=1024 MiB/2048 MiB/4096 MiB/8192 MiB|总大小上限|限制录制目录容量|cap','usage|refresh:go|已占用|点击统计本机使用情况','clear|delete_bin:danger|清空录制文件目录|将删除文件，需确认')
group('性能与画质','best|film:+|优先录制原画轨道','timeout|time:=15 秒/30 秒/60 秒|网络读写超时','queue|database_2:=2048/512/1024/4096/8192|输入缓冲队列','segment|time:=5 分钟/1 分钟/2 分钟/3 分钟/10 分钟/15 分钟/30 分钟/60 分钟|临时分段时长|到达分段时长后继续录制，停止时合并。请预留合并空间。单个文件达到容量上限时会停止。','tasks|record_circle:=3 路/1 路/2 路/4 路/5 路/6 路/7 路/8 路/9 路/10 路|最大同时录制任务数')
group('自动重连','reconnect|refresh:+|自动断线重连','retry|refresh:=5 次/1 次/2 次/3 次/4 次/6 次/7 次/8 次/9 次/10 次/11 次/12 次/13 次/14 次/15 次/16 次/17 次/18 次/19 次/20 次|最大重试次数||reconnect','delay|time:=30 秒/5 秒/10 秒/15 秒/20 秒/45 秒/60 秒/90 秒/120 秒|重连间隔时间||reconnect')
group('开播检测','poll|time:-|启用开播检测|开始录制已预约的直播间','interval|time:=30 秒/10 秒/15 秒/20 秒/45 秒/60 秒/90 秒/120 秒/180 秒/240 秒/300 秒|检测间隔时间||poll','backoff|refresh:-|连续失败后逐步延长等待|开播检测或断线重连开启时可用','max|time:=5 分钟/10 分钟/15 分钟/20 分钟/30 分钟/40 分钟/60 分钟|最长等待时间||backoff','boot|restart:-|启动应用时继续等待和中断的任务')
page('WebSearch','网页搜索')
group('打开方式','browser|global:primary|使用系统浏览器打开','copy|file_copy:go|复制网页地址|仅复制当前页面的网址')
page('Iptv','IPTV 设置',action('sync','refresh','同步全部网络来源'))
group('播放列表','playlist|folder:go|导入播放列表|M3U、TXT 文件或订阅地址','popular|fire:go|热门页播放列表|选择要展示的频道来源','restore|restart:go|恢复内置热门源|也可以手动导入播放列表')
group('节目单','guide|file_list_3:go|导入节目单|XML、GZ、JSON 文件或订阅地址','selected|time:go|当前使用的节目单|尚未选择节目单','guideRetry|refresh:go|重试默认节目单|上次导入未完成')
group('同步和播放','syncOn|refresh:-|启动时同步网络来源','headers|settings_3:go|自定义直播源请求头|默认跟随播放列表','sync|refresh:go|同步全部网络来源|手动更新订阅和节目单')
page('SettingsTags','标签管理',action('add','add','添加标签'))
page('LocalInteraction','本地用户与互动')
group('本地互动','enable|chat_3:+|启用本地互动体验|本机可见，不发送到直播平台')
group('本地用户资料','name|user:edit|本地昵称|Pure Live|enable','badge|account_box:=新人/守护者/老观众/常驻|本地头衔||enable','growth|heart_3:go|本地成长|Lv.1 · 还需 500 经验升级|enable')
group('画面上的消息','overlay|chat_3:+|本地弹幕在画面上飞过||enable','identity|account_box:+|显示平台身份徽章||enable','level|user:+|显示本地体验等级||enable','replay|history:-|进房时回放本地弹幕||enable','effects|gift:+|显示本地礼物特效||enable','style|palette:go|本地弹幕样式||enable')
group('内容管理','phrases|chat_3:go|常用语|添加和编辑快捷消息|enable','packs|apps_2:go|平台体验资源包|预览各平台的本地效果|enable','localHistory|history:go|本地互动记录|查看、导出或清空记录')
page('Logs','日志管理',action('copy','file_copy','复制日志'),action('share','share','导出日志'),action('clear','delete_bin','清空日志'))
group('写入本机','logFile|file_list_3:-|启用本地日志|分享前请检查隐私信息','logLevel|settings_3:=信息/调试/警告/错误|记录级别|低于此级别的日志不会写入','logFolder|folder:go|打开日志目录|查看已保存的日志文件')
for k,t in [('type','色彩与文字'),('control','播放控制'),('media','直播卡片'),('nav','导航与筛选'),('chat','弹幕与留言'),('notice','提示与反馈')]:
 page(k,t,kit=True)
 if k=='control':
  group('画面与线路','quality|film:=原画1080P60/超清/高清/流畅|清晰度','line|global:=线路 1/线路 2/线路 3|播放线路','details|information:-|显示线路详细信息|关闭时仅显示线路序号','danmu|chat_3:+|显示弹幕','opacity|chat_3:=100%/80%/60%/40%/20%|弹幕不透明度||danmu')
 if k=='type':
  group('强调色','accent|palette:=海蓝/紫藤/薄荷/珊瑚|主题颜色|按钮与选中项')
 if k=='notice':
  group('操作反馈','save|file_list_3:go|保存偏好|显示短时确认和撤销操作')
 if k=='nav':
  group('常用入口','favorites|heart_3:go|关注','hot|fire:go|热门','areas|apps_2:go|分区','records|record_circle:go|录制中心')
spec=dict(pages=pages,tags=['户外','旅行','音乐','娱乐','影音','赛事','电台','技术','游戏','生活','绘画','美食'],states=['录制失败','录制中','等待开播','已保存','写入失败','已保存'],notes=['直播连接中断','00:32:07 · 1.42 GB','开播后自动开始','00:15:24 · 680 MB','录制目录不可用','00:21:16 · 842 MB'],ops=['重试','停止录制','取消等待','打开文件夹','更换目录','打开文件夹'],lines=['读取本地配置','加载直播平台','连接弹幕服务器','直播连接中断','正在重试连接','弹幕连接正常','更新关注状态','频道列表已更新','封面请求超时','保留上次的封面','停止自动刷新','播放会话结束'])
spec['faults']=[{"title":"播放失败 · Media3 · 1920×1080","detail":"type=decoder code=video_frame_stall_timeout requested=hardware output=media3Texture audioOnly=false video=1920x1080"},{"title":"播放失败 · mpv","detail":"type=transport code=buffering_stall_timeout requested=software output=mpvEmbedded audioOnly=true video=none"}]
text=json.dumps(spec,separators=(',',':'),ensure_ascii=False)
(root/'renderer/utilities_data.js').write_bytes(('// Generated by export_utilities.py\nconst utilitiesSpec63='+text+';\n').encode())
dart="// Generated by design/studio/export_utilities.py.\nconst utilitiesData = r'''"+text+"''';\n"
(root.parents[1]/'native/astra_ui/lib/src/utilities_index.dart').write_bytes(dart.encode())
