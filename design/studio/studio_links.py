"""Build the verifiable connection between a Studio board and checked-in sources."""
from pathlib import Path
import json,re,hashlib

def file_hash(f):
 return hashlib.sha256(f.read_bytes()).hexdigest()
def preview_frames(folder,output,matrix):
 # An unreviewed host run is useful for inspection even without a signed-off
 # Studio comparison. Do not put these in items, evidence or platform counts.
 import os,struct,urllib.parse
 folder=folder.resolve()
 sizes={row['key']:(row['width'],row['height']) for row in matrix}
 frames={}
 for line in (folder/'run.jsonl').read_text('utf-8-sig').splitlines():
  row=json.loads(line)
  key=row['key']
  if key not in sizes or key in frames or row['os'] not in ('windows','linux','macos'):
   raise ValueError('Unexpected preview frame '+key)
  path=(folder/(key+'.png')).resolve()
  if path.parent!=folder:raise ValueError(key)
  payload=path.read_bytes()
  if (payload[:8]!=bytes.fromhex('89504e470d0a1a0a') or payload[12:16]!=b'IHDR'
      or not payload.endswith(bytes.fromhex('0000000049454e44ae426082'))
      or struct.unpack('>II',payload[16:24])!=sizes[key] or sizes[key]!=(row['width'],row['height'])):
   raise ValueError('Wrong preview image '+key)
  relative=Path(os.path.relpath(path,output.resolve().parent)).as_posix()
  frames[key]=dict(src=urllib.parse.quote(relative),os=row['os'],sha=hashlib.sha256(payload).hexdigest(),w=row['width'],h=row['height'])
 if not frames:raise ValueError('Empty runtime preview')
 return frames

def component_inputs(root):
 # Classes linked from the catalogue are only a subset of the Flutter package.
 # Keep the test fingerprint independent of navigation and code excerpts.
 ui=root/'native/astra_ui'
 paths=[ui/'pubspec.yaml',ui/'pubspec.lock']
 for folder,patterns in [('lib',['*.dart']),('test',['*.dart','*.json']),('assets',['*'])]:
  for pattern in patterns:
   paths.extend(p for p in (ui/folder).rglob(pattern) if p.is_file())
 return sorted(p.relative_to(root).as_posix() for p in paths)

def combine(base,trace,plans,reviews,pictures,export=False,local=None):
 root=base.parents[1]
 def read(n):return json.loads((base/n).read_text('utf8'))
 notes=read('visual-notes.json')
 drawn=read('drawn.json')
 con=read('bindings.json')
 assert set(drawn)==set(plans) and set(notes)<=set(plans)
 actual={};cases={};snippets={}
 for rel in con['files']:
  path=(root/rel).resolve()
  if not path.is_relative_to((root/'native/astra_ui').resolve()) or path.suffix not in ('.dart','.json'):
   raise ValueError(rel)
  snippets[rel]=path.read_text('utf8')
  if rel.endswith('boards.json'):cases={s['key']:s for s in json.loads(snippets[rel])}
 for route,links in con['routes'].items():
  actual[route]=[]
  for symbol,f in links:
   result=re.search(r'(?m)^class '+re.escape(symbol)+r'\b',snippets[f])
   if not result:raise ValueError('Missing Flutter class '+symbol)
   actual[route].append([symbol,f,1+snippets[f].count('\n',0,result.start())])
 test=read('component-checks.json')
 inputs=component_inputs(root)
 current=set(test['inputs'])==set(inputs) and all(test['inputs'][f]==file_hash(root/f) for f in inputs)
 checked=set(test['passed']) if current else set()
 assert checked<=set(cases)
 for k,v in drawn.items():
  if not v or any(fn not in trace['functions'] for fn in v):raise ValueError('Incomplete Studio code '+k)
 import base64
 for pic in pictures.values() if local else []:
  if hashlib.sha256(base64.b64decode(pic['data'].split(',',1)[1])).hexdigest()!=pic['sha256']:raise ValueError('Unexpected original image data')
 # Index the matrix once. Scanning the entire file per board scales quadratically.
 matrix_lines={}
 for i,row in enumerate(snippets[con['matrix']].splitlines(),1):
  if row.lstrip().startswith('"key":'):
   k=json.loads(row.partition(':')[2].strip().rstrip(','))
   if k in matrix_lines:raise ValueError('Duplicate matrix key '+k)
   matrix_lines[k]=i
 if set(matrix_lines)!=set(cases):raise ValueError('Unindexed test case')
 for k,n in notes.items():
  if n['no']!=plans[k]['no'] or not n['observation'] or not n['decision']:raise ValueError(k)
  n['active']=n['revised']==reviews[k].get('sha') and n['ref']==plans[k]['ref'] and reviews[k]['image']==n['reference'] and pictures[n['reference']]['sha256']==n.get('referenceSha')
  n['client']=actual.get(plans[k]['id'],[])
  if plans[k]['id']=='route.LivePlay':
   state=plans[k]['stage']
   landscape=plans[k]['w']>plans[k]['h'] and plans[k]['h']<500
   live_components=['LiveRoomSurface']
   if state not in ('pip','loading','error','clean','lock'):live_components.append('LiveControlBar')
   if not landscape and state not in ('pip','full','clean','vertical','lock'):live_components.append('LocalMessageBar')
   n['client']=[a for a in n['client'] if a[0] in live_components]
   if state=='pip':
    n['client'].extend(actual['route.Favorite'])
    n['limit']='这里只核对应用内停靠。系统画中画与跨应用浮窗需逐端验证。'
   if state=='vertical':n['limit']='原图用于核对竖屏结构、控制区、锁定与手势边界。画面内容为本地示例。'
   if state=='super':n['limit']='参照中有空记录或独立历史面板。当前画布展示本场已有留言时的布局。'
  n['test']=k in checked
  n['spec']=test.get('testFiles',{}).get(k,con['test'])
  meta=plans[k]
  if meta['id'] in ('route.Areas','route.FavoriteAreas','route.Popular','route.AreaRooms'):
   count=meta['cols']+int(meta['id'] in ('route.Areas','route.FavoriteAreas'))
   detail=('状态提示居中，操作保持在可见区域内。' if meta['stage'] in ('error','empty') else '当前网格 '+str(count)+' 列，'+('分区名在标记下方。' if meta['id'] in ('route.Areas','route.FavoriteAreas') else '房间标题与主播分行。'))
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+detail
  if meta['id']=='route.Search':
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('紧凑输入和筛选，结果单列。' if meta['w']<600 else '结果双列，输入区随窗口宽度调整。')
   reviews[k]['action']='同一输入框接受关键词和直播间直链。切换类型保留关键词，加载时可以取消。离线预览使用本地样例。'
  if meta['id']=='route.Settings':
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('单栏列表滚动，搜索入口常驻。' if meta['w']<900 else '目录和详情分开滚动，使用一个返回键。')
   reviews[k]['action']='输入关键词查看平台适用项，选择设置查看详情。清空还原原分类位置。侧栏账户状态为本地示例。'
  if meta['id']=='route.Backup':
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('双列分别展示操作和本地文件。' if k.split('--')[1] in ('windows','mac','padmini','ipad','iosland') else '依次展示设备、本机操作、目录与文件。')
   reviews[k]['action']='合并、覆盖及仅关注恢复分开处理。当前目录和文件为本地样例，不访问磁盘或云端。原版 BackupPage 第 316–485 行定义分组和入口。'
   n['limit']='Neon 参照来自 Android 或 Linux。原图展示空目录或读取中，右侧使用四条示例文件核对恢复范围。'
  if meta['id'] in ('route.RemoteSync','route.PlaybackRemote','route.ScreenMirror'):
   mirror=meta['id']=='route.ScreenMirror'
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('接收画面按原比例完整显示，固定停止入口。' if mirror else '本机与对方分栏。' if meta['w']>=660 else '先显示当前任务，连接成功后移除配对入口。')
   reviews[k]['action']='停止和返回都先确认，退出交给宿主。' if mirror else ('手动连接使用示例地址与六位示例码。' if meta['stage']=='scroll1' else '配对或重连后才显示传输和控制命令。所有动作在离线样例内演示。')
   n['limit']='左侧为等待画面的组件样例，右侧为收到首帧后的本地示意。' if mirror else '同步和遥控使用不同的连接状态。参照的设备或连接阶段可能不同，未接入真实会话。'
  if meta['id'] in ('route.About','route.VersionHistory'):
   about=meta['id']=='route.About'
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('横向将产品与操作分列，手机纵向压紧版本信息。'if about else '宽屏列表与详情分开，短横屏展示两列历史。')
   reviews[k]['action']='自动检查和手动入口分开，声明按需展开。'if about else '搜索版本、构建号或说明，选择后保留列表位置，附件仅预览。'
   n['limit']='Astra 6.3 是设计标识。版本记录来自 Neon 源码快照中的 231 条归档，未读取实时更新源。'
  if meta['id'] in ('route.History','route.WatchJournal'):
   log=meta['id']=='route.WatchJournal'
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('宽屏将日志偏好与事件列分开，手机依次展示。'if log else '按可用宽度换列，空页和失败页保留完整主按钮。')
   reviews[k]['action']='时间与事件筛选叠加，暂停保留已有事件。清空需确认。'if log else '从最近访问进入直播间，支持筛选、排序和批量选择。'
   n['limit']='原图主要展示历史卡片的起止信息。记录偏好与日期筛选另对照 WatchJournalPage，示例事件不写入设备。' if log else '原图可能是不同状态的历史列表。数量、主播、时段均使用内置样例。'
  if meta['id'] in ('route.Mine','route.SignIn','route.UserManage','route.FollowBatch'):
   batch=meta['id']=='route.FollowBatch'
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('宽屏显示两列候选，紧凑高度合并筛选和来源栏。'if batch else '按设备宽度排一栏或两栏，标题对应原来的进入路径。')
   reviews[k]['action']='修改来源、筛选、反选和处理未指定平台，合并前始终展示完整选中数。'if batch else '转到平台账号、备份、设备同步或 WebDAV，返回到原入口。'
   n['limit']='Neon 参照为单项导入预览。新稿使用十二行本地示例，涵盖重复、失败、待选平台和已关注。' if batch else 'Neon 的三个旧入口共用 AuthPage。仅在设计预览中验证导航，未操作真实账号。'
  if meta['id'] in ('route.SettingsDanmuShield','route.SettingsHotAreas','route.DanmakuSettings'):
   order=meta['id']=='route.SettingsHotAreas'
   allDm=meta['id']=='route.DanmakuSettings'
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('列表限制可读宽度，隐藏平台保留手柄占位。' if order else '宽屏保留左栏，右栏按小组滚动。')
   reviews[k]['action']='可拖动或用方向键排序，首选被隐藏时切换到首个仍可见的平台。'if order else '通过主开关、预设与滑块调节样式，小窗另有设置入口。'if allDm else '查看名单、增删屏蔽词、调整等级或展开相似过滤。'
   n['limit']='显示 34 个平台，另有一项隐藏示例。实际可用项由宿主传入。'if order else 'Neon 参照为直播间侧栏或弹层。独立设置页另核对 DanmakuSettingsBody 和设置目录源码。' if allDm else '参照为屏蔽管理组件。词条使用示例，预览不写入真实房间或用户资料。'
  if meta['id'] in ('route.SettingsAccount', 'route.BiliBiliQRLogin', 'route.BiliBiliWebLogin', 'route.Toolbox', 'route.HuyaCookie', 'route.DouyuAccountCookie', 'route.DouyinCookie', 'route.TwitchCookie', 'route.YyCookie', 'route.Soop', 'route.DouyuCookie', 'route.KuaishouCookie'):
   hub=meta['id']=='route.SettingsAccount'
   link=meta['id']=='route.Toolbox'
   bili=meta['id'].startswith('route.BiliBili')
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。手机纵向排列，宽屏分为两栏。'
   reviews[k]['action']='切换地区并打开对应平台账号。' if hub else '粘贴分享文字，确认房间或依次选择画质和线路。' if link else '切换扫码和填写方式，码失效后可刷新。' if bili else '检查平台，查看说明，用示例值演示粘贴、清空和保存。'
   n['limit']='9 个可用平台。宽屏续页聚焦海外分组，手机保留滚动位置。' if hub else '本地解析常见直播间长链接。直链和自动操作仅演示，不访问直播服务。' if link else '预览显示扫码占位与浏览器缺失时的表单，未接入平台登录。' if bili else '演示表单不读取真实 Cookie。旧 DouyuCookie 保持指向抖音，斗鱼使用 DouyuAccountCookie。'
  if meta['id'] in ('route.VideoCatalog', 'route.DouyuVod', 'route.HuyaArchives', 'route.ReplayArchives', 'route.ArchivePlayer'):
   player=meta['id']=='route.ArchivePlayer'
   video=meta['id']=='route.VideoCatalog'
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('竖屏下方、桌面右侧显示选集，横屏在控件内切换。' if player else '手机按宽度收起部分平台，网格随可用宽度重排。')
   reviews[k]['action']='拖动时间轴、快进或回退十秒，切换倍速与画质，点选集或弹幕列表。'if player else '切换分类、搜索作者或标题、换一批，打开视频。'if video else '选择主播、按日期和关键词过滤，点封面进入回放。'
   n['limit']='Neon 折叠布局参照不含真实视频帧。此处使用本地画面，媒体解码、投屏、小窗和平台弹幕由宿主提供。' if player else '参照图包含测试占位或初始查询页。列表采用本地示例，不代表平台实时数据。自定义日期与分页请求接口在 Flutter 组件中提供。'
  if meta['id'].startswith('site.'):
   code=meta['id'].split('.')[1]
   guide=code=='iptv'
   radio=code in ('missevan','kilakila')
   tv=k.split('--')[1]=='tv'
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('遥控器从主操作开始，方向键移动焦点。' if tv else '全屏时收起列表，返回可恢复当前房间。')
   reviews[k]['action']=('导入或更新本地节目单示例，使用频道源切换。' if guide else '使用音质、线路和暂停控制，切换列表并发送本地弹幕。' if radio else '切换画质与线路、进入全屏或锁定控制条，失败时重试。') if not tv else '方向键选择，确认执行，返回退出。加载优先返回，失败优先重试。'
   n['limit']=('节目单来自本地演示。' if guide else '语音封面根据源类型显示。' if radio else 'Neon 参考按布局复用，部分是其他房间、方向或设置状态。')+'媒体和消息为本地示例。播放、登录、弹幕投递及系统能力须由平台适配器接入。'
  if meta['id'].startswith('search.'):
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('左栏定位分类，右栏独立滚动。' if meta['w']>=760 else '标题和路径分行，搜索框常驻顶部。')
   reviews[k]['action']='搜索词用空格组合，按回车进入首项。相关入口单列，清除查询可浏览分类，返回保留搜索。'
   n['limit']='参照展示的是设置所在页面或同组入口，搜索行只负责导航。实际开关、权限和命令在目标页处理。预览按站点和标题定位，Flutter 回调另传设置编号和原始目标参数。'
  if meta['id'].startswith(('category.','setting.','subpage.')):
   narrow=meta['w']<760 or meta['h']<=480
   reviews[k]['device']=reviews[k]['device'].split('。')[0]+'。'+('保留分类标题，控件说明按行折叠。' if narrow else '左栏切换分类，右栏独立滚动。')
   reviews[k]['action']='点击开关、调整滑块或选择选项。浅色提示指向上级开关，重置需确认。设置预览在当前设备布局内共享。'
   n['limit']='参照可能为分类首屏或关联控件，部分不是同一设备。展示值来自设置目录与预览样例。账号、授权、系统设置和文件操作由宿主接入。'
  if meta['id'] in ('route.QrScan', 'route.WebDavPage', 'route.VersionPage', 'route.RecordPage', 'route.Recorder', 'route.RecordSettings', 'route.WebSearch', 'route.Iptv', 'route.SettingsTags', 'route.LocalInteraction', 'route.Logs', 'kit.type', 'kit.control', 'kit.media', 'kit.nav', 'kit.chat', 'kit.notice'):
   summary={'route.QrScan':'恢复四角取景、手电、切换镜头与手动输入，预览保留相机边界','route.WebDavPage':'配置单独打开，云目录保留导航路径、上传和自动备份','route.VersionPage':'标明演示状态，把检查、历史与来源放在可滚动的同一列','route.RecordPage':'沿用录制中心入口和固定筛选，始终在同一个任务集合中浏览','route.Recorder':'分开状态说明、原因和下一步，按宽度排列任务，文件独立切换','route.RecordSettings':'恢复分组与默认值，限额、礼物、重试和检测分别检查依赖','route.WebSearch':'展示目标来源和明确的外部打开操作，保留返回与复制','route.Iptv':'恢复频道概况、源与节目单的独立恢复路径，再显示同步策略','route.SettingsTags':'保留计数和色点，露出置顶与编辑，拖动或按键排序，移除先确认','route.LocalInteraction':'先显示本地互动开关，再安排资料、成长、画面和常用语','route.Logs':'本地记录策略和本次会话分开，显示时间、级别与完整事件并保留筛选','kit.type':'同时列出应用名、标题、正文、辅助字样与强调色名称','kit.control':'给长画质和弹幕按钮分别留出范围，简洁线路与详细线路可切换','kit.media':'展示多列有封面与回放状态，主播行独立，时长默认关闭','kit.nav':'同步选中的入口，窄屏底栏、宽屏侧栏与电视焦点分别排列','kit.chat':'重建弹幕和醒目留言切换，底部固定本地发送区域并强调只对自己可见','kit.notice':'分开演示空列表、失败重试和操作反馈，避免互相遮挡'}
   reviews[k]['action']=summary[meta['id']]+'。'
   n['limit']='部分参照来自近似状态或其他尺寸。样例仅在预览中操作。相机、外部网页、录制、文件处理和同步由客户端接入。'
  if meta['id'].startswith(('tv.','ui.tv.','detail.tv')):
   reviews[k]['action']='方向键移动，确认选择。长按或菜单键进入调序，返回取消。'+n['decision'].split('。')[0]+'。'
   n['limit']='原版参照可能为其他尺寸或近似状态。改稿与 Flutter 使用离线样例，扫码、播放和账号操作由客户端接入。Fire TV 采用 Linux 目标尺寸预览。'
  if meta['id'] in ["ui.home.phone", "ui.home.rail", "ui.home.actions", "ui.home.platforms", "ui.home.refresh", "ui.home.refresh-view", "ui.home.refresh-job", "ui.home.refresh-delete", "ui.home.refresh-range", "ui.home.refresh-tag", "ui.home.refresh-view-editor", "ui.home.refresh-job-editor", "ui.home.refresh-date", "ui.home.refresh-time", "ui.home.clear-history", "ui.home.history-menu", "ui.home.history-limit", "ui.home.tag-editor", "ui.home.tag-detail", "ui.home.tag-delete", "ui.home.batch", "ui.home.export", "ui.home.list-order", "ui.home.bind-special", "ui.home.create-special", "ui.home.organize", "ui.home.follow-and-tag", "ui.home.batch-tags", "ui.home.manual-order", "ui.home.edit-text", "ui.home.choose-tags", "ui.home.alert-limit", "ui.home.room-note", "ui.home.room-tags", "ui.home.cards", "ui.home.card-menu", "ui.home.unfollow", "ui.home.pre-follow", "ui.home.card-tags", "ui.home.related", "ui.home.relate-merge", "ui.home.relate-remove", "ui.home.paging", "ui.home.direct-quality", "ui.home.direct-line", "ui.home.presets", "ui.home.remove-presets", "ui.home.add-queue", "ui.home.preset-by-tag", "ui.home.preset-actions", "ui.home.preset-delete", "ui.home.edit-targets", "ui.home.queue", "ui.home.queue-confirm", "ui.home.live-policy", "ui.home.fallback", "ui.home.fallback-scope", "ui.home.fallback-followed", "ui.home.fallback-platform", "ui.home.fallback-area", "ui.home.appointment-remove", "ui.home.appointment-type", "ui.home.appointment-time", "ui.home.appointment", "ui.home.remove-one", "ui.home.history-filter", "ui.home.live-notice", "ui.home.jump", "ui.home.cellular", "ui.home.login-required", "detail.refresh", "detail.refreshStop", "detail.longName", "detail.cardFallback", "detail.batchFile", "detail.batchSkip", "detail.undoDelete", "detail.foldHome", "detail.split", "detail.safe", "ui.discover.platforms", "ui.discover.area-platforms", "ui.discover.area-platform", "ui.discover.area-actions", "ui.discover.custom-area", "ui.discover.custom-name", "ui.discover.custom-follow", "ui.discover.default-platform", "detail.areaSafe", "detail.platformCold", "ui.search.scope", "ui.search.missing-webview", "ui.search.platforms", "ui.search.history", "ui.search.options", "ui.search.rooms", "ui.search.anchors", "ui.search.sort", "ui.search.coverage", "ui.search.link", "ui.search.room-banner", "ui.search.web-error", "detail.picarto", "detail.searchPartial", "detail.searchEmpty", "detail.shareSelect", "detail.clipboardCancel"]:
   reviews[k]['action']=n['decision'].split('。')[0]+'。'
   n['limit']='本地样例核对布局和操作状态，站点请求、系统通知与导入写入由客户端接入。折叠屏为模拟画布。'
  if meta['id'] in ["ui.settings.two-pane", "ui.settings.one-pane", "ui.settings.search", "ui.settings.color", "ui.settings.language", "ui.settings.spacing", "ui.settings.typography", "ui.settings.font-reset", "ui.settings.loaders", "ui.settings.loader-reset", "ui.settings.loader-color", "ui.settings.room-cards", "ui.settings.card-reset", "ui.settings.page-size", "ui.settings.audience-data", "ui.settings.background-guide", "ui.settings.background", "ui.settings.background-clear", "ui.settings.background-color", "ui.settings.background-fit", "ui.settings.cache", "ui.settings.config", "ui.settings.fonts", "ui.settings.font-delete", "ui.settings.font-style", "ui.settings.font-menu", "ui.settings.danmaku-fonts", "ui.settings.hud", "ui.settings.hud-choice", "ui.settings.hud-reset", "ui.settings.mini-size", "ui.settings.mpv", "ui.settings.playback-reset", "ui.settings.pip", "ui.settings.room-defaults", "ui.settings.separate-window", "ui.settings.reset-window", "ui.settings.prefer-platform", "ui.settings.platform-search", "ui.settings.twitch", "ui.settings.proxy", "ui.settings.window-size", "ui.settings.close", "ui.settings.value-choice", "ui.settings.value-number", "ui.settings.value-color", "ui.settings.templates", "detail.scale", "detail.contrast", "detail.reduce", "detail.wallpaperPane", "detail.transient", "ui.system.download-dir", "ui.system.release", "ui.system.download-confirm", "ui.system.progress", "ui.system.new-version", "ui.system.download-source", "ui.system.close", "ui.system.quit-record", "ui.system.desktop-title", "ui.system.mac-title", "ui.system.tray", "ui.system.mini-window", "ui.system.mac-app", "ui.system.mac-file", "ui.system.mac-edit", "ui.system.mac-view", "ui.system.mac-play", "ui.system.mac-window", "ui.system.mac-help", "ui.system.open-link", "ui.system.failure", "ui.system.browser", "ui.system.battery", "ui.system.notification", "ui.system.notification-disabled", "ui.system.record-notice", "ui.system.all-files", "ui.system.remote-input", "ui.system.pip", "ui.system.android-float", "ui.system.installer-permission", "ui.system.lan-permission", "ui.system.native-notice", "ui.system.native-battery", "ui.system.notification-system", "ui.system.native-storage", "ui.system.ios-keys", "ui.system.ios-share", "ui.system.windows-install", "ui.system.windows-blocked", "ui.system.licenses", "ui.system.details", "ui.system.native-window", "ui.system.share", "ui.system.files", "ui.system.save", "ui.system.directory", "detail.updateError", "detail.updateComplete", "detail.desktopHide", "detail.winKey", "detail.iosBars", "detail.iosRemote", "detail.androidPermission", "detail.dragFile", "detail.macControls", "detail.shortcuts", "detail.restoreWindow", "ui.data.clear-session", "ui.data.clear-journal", "ui.data.backup-delete", "ui.data.restore-mode", "ui.data.files", "ui.data.contents", "ui.data.overwrite", "ui.data.logs-clear", "ui.data.log-level", "ui.data.tv-address", "ui.data.tv-scan", "ui.data.auto", "ui.data.auto-interval", "ui.data.auto-content", "ui.data.auto-count", "ui.data.webdav-config", "ui.data.webdav-help", "ui.data.webdav-illustration", "ui.data.webdav-delete", "ui.data.webdav-restore", "ui.data.webdav-actions", "ui.data.preview", "detail.journal", "detail.journalRange", "detail.restoreAsk", "detail.webdavConflict", "ui.account.sign-out", "ui.account.douyu-editor", "ui.account.web", "ui.account.xhs", "ui.account.manual", "ui.account.douyu-renew", "ui.account.bili-accounts", "ui.account.qr-status", "detail.qrExpired", "detail.qrWait", "detail.cookieBad", "detail.loginCloud", "ui.remote.address", "ui.remote.pair-code", "ui.remote.send-parts", "ui.remote.receive-preview", "ui.remote.allow", "ui.remote.mode", "ui.remote.capture-hint", "ui.remote.receiver", "ui.remote.sender", "ui.remote.dpad", "ui.remote.push", "ui.remote.screen", "ui.remote.choose-screen", "ui.remote.capture", "ui.remote.cast", "ui.remote.phone-form", "ui.remote.phone-result", "ui.remote.phone-read", "ui.remote.web-pair", "ui.remote.web-remote", "ui.remote.web-mirror", "ui.remote.screen-notice", "ui.remote.manual", "detail.remoteRefuse", "ui.iptv.channels", "ui.iptv.source-action", "ui.iptv.origin", "ui.iptv.path", "ui.iptv.replace", "ui.iptv.url", "ui.iptv.text", "ui.iptv.guide", "ui.iptv.delete", "ui.iptv.popular", "ui.iptv.interval", "ui.iptv.ua", "ui.iptv.epg", "ui.iptv.epg-wide", "ui.iptv.catchup", "detail.iptvEmpty", "detail.iptvSync", "detail.iptvRtp", "ui.record.badge", "ui.record.panel", "ui.record.filters", "ui.record.polling", "ui.record.delete", "ui.record.task", "ui.record.reason", "ui.record.player", "ui.record.speed", "ui.record.erase", "ui.record.directory", "ui.record.max-size", "ui.record.quality", "ui.record.timeout", "ui.record.buffer", "ui.record.stop-alert", "ui.record.running", "detail.recWait", "detail.recFinish", "detail.recFail", "detail.recLimit"]:
   reviews[k]['action']=n['decision'].split('。')[0]+'。'
   n['limit']='本地样例核对界面与交互。系统菜单、权限和通知为模拟界面，登录、传输、写入、播放和录制需由宿主接入。'
  if meta['id'] in ["ui.room.rotation", "ui.room.switch-pref", "ui.room.pick", "ui.room.pick-many", "ui.room.clipboard-room", "ui.room.portrait", "ui.room.details", "ui.room.top", "ui.room.bottom", "ui.room.playback-status", "ui.room.failure", "ui.room.audio-only", "ui.room.catch-up", "ui.room.portrait-fit", "ui.room.lock", "ui.room.portrait-tip", "ui.room.portrait-diagnostics", "ui.room.swipe", "ui.room.zoom", "ui.room.hud", "ui.room.mini", "ui.room.mini-player", "ui.room.jump-denied", "ui.room.menu", "ui.room.menu-panel", "ui.room.stream", "ui.room.external", "ui.room.info", "ui.room.orientation", "ui.room.sleep", "ui.room.volume", "ui.room.direct", "ui.room.fit", "ui.room.gain", "ui.room.switch", "ui.room.rotation-list", "ui.room.media-notice", "ui.room.rewind", "ui.room.quality-menu", "ui.room.line-menu", "ui.room.merged-menu", "ui.room.float-tip", "detail.foldRoom", "detail.switchIme", "detail.switchEmpty", "detail.switchEdge", "detail.qualityTight", "detail.portraitInfo", "detail.voice", "detail.portraitStream", "detail.buffer", "detail.offline", "detail.network", "detail.gainRail", "detail.hudLeft", "detail.hudStyle", "detail.unreadOff", "detail.grab", "detail.floating", "detail.shot", "detail.handOff", "detail.desktopNew", "ui.chat.mini-chat", "ui.chat.chat-wide", "ui.chat.chat-full", "ui.chat.conversation", "ui.chat.drawer", "ui.chat.look", "ui.chat.filter", "ui.chat.more", "ui.chat.message", "ui.chat.keyword", "ui.chat.super", "ui.chat.running", "ui.chat.portrait", "ui.chat.blocks", "ui.chat.connection-number", "ui.chat.connection-time", "ui.chat.marks", "ui.chat.mark-style", "ui.chat.mark-note", "ui.chat.mark-actions", "ui.chat.composer", "ui.chat.local", "ui.chat.top-up", "ui.chat.gifts", "ui.chat.nickname", "ui.chat.local-history", "ui.chat.phrase", "ui.chat.local-style", "ui.chat.gift-effect", "ui.chat.preview", "ui.chat.gift-banner", "ui.chat.diagnostics", "ui.chat.reconnect", "detail.toast", "detail.verticalChat", "detail.guest", "detail.chatMixed", "detail.giftCombo", "detail.superUnread", "detail.superEmpty", "detail.chatBackoff", "detail.messagePlus", "detail.localSend", "detail.emote", "detail.miniColor", "ui.multi.mode", "ui.multi.portrait", "ui.multi.landscape", "ui.multi.wide", "ui.multi.projection", "ui.multi.chrome", "ui.multi.chat", "ui.multi.restore", "ui.multi.selected", "ui.multi.picker", "ui.multi.options", "ui.multi.settings", "ui.multi.frame", "ui.multi.aspect", "ui.multi.area", "ui.multi.overlay", "ui.multi.presets", "ui.multi.style", "ui.multi.danmaku", "ui.multi.number", "ui.multi.border", "ui.multi.focus", "detail.multiMute", "detail.multiSwap", "detail.wallDetach", "ui.replay.collection", "ui.replay.date", "ui.replay.douyu", "ui.replay.clear", "ui.replay.speed", "ui.replay.speed-panel", "ui.replay.scenes", "ui.replay.seek", "ui.replay.controls", "ui.replay.creator", "ui.replay.date-range", "detail.archiveFind", "detail.archiveEmpty", "detail.archiveMore", "detail.archiveEnd", "detail.seek", "ui.media.filter", "ui.media.author-order", "ui.media.platforms", "detail.videoBrowser"]:
   reviews[k]['action']=n['decision'].split('。')[0]+'。'
   n['limit']='本地样例核对布局和操作。视频使用封面，弹幕和礼物只在预览会话内变动。真实播放、系统窗口与联网操作由宿主接入。'
  if 'limit' in n:pass
  elif meta['id']=='route.FavoriteAreas':n['limit']='原图为分区目录或排序样例。仅比较导航和卡片，已关注分区的交互另查 FavoriteAreasView。'
  elif meta['id']=='route.AreaRooms' and 'loaded-area-sorted' not in n['reference']:n['limit']='原图显示上级分区入口，未展示这一步的直播间列表。当前页交互另查 AreaRoomsPage。'
  elif meta['stage'] not in ('main',) and not reviews[k].get('sameScene'):n['limit']='左图用于核对上下文和布局。当前状态需单独对照代码与交互。'
  elif not reviews[k].get('sameScene'):n['limit']='原图仅作布局参照，设备、主题或数据可能不同。'
  n['testLine']=matrix_lines.get(k,0)
 runs=(local or base.parent)/'audit/runtime/index.json'
 captures=json.loads(runs.read_text('utf8')) if local and runs.exists() else {}
 if captures:
  def valid(path,expected):
   if local and (str(path).startswith('design/audit/runtime/')or str(path).startswith('design/assets/mark_')):
     fp=(local.parent/path).resolve()
     return fp.is_relative_to(local) and fp.is_file() and file_hash(fp)==expected
   fp=(root/path).resolve()
   return fp.is_relative_to(root.resolve()) and fp.is_file() and file_hash(fp)==expected
  if not all(valid(path,h)for path,h in captures['inputs'].items()):captures={'stale':True}
  else:
   for k,v in list(captures['items'].items()):
    if k not in checked or not notes.get(k,{}).get('active') or notes[k]['revised']!=v['studio']['sha']:
     captures['items'].pop(k);continue
    for role in ('studio','linux','android','windows'):
     if role in v and not valid('design/'+v[role]['src'],v[role]['sha']):raise ValueError('Missing or modified '+role+' image '+k)
   active=captures['items'];captures['counts']={'all':len(active),'linuxTarget':sum(k.split('--')[1]=='linux'for k in active),'android':sum('android'in a for a in active.values()),'windows':sum('windows'in a for a in active.values())}
 # A Linux-sized preview for an iPhone is not evidence from an Apple runtime.
 evidence={}
 for key,item in captures.get('items',{}).items():
  profile=key.split('--')[1]
  android=profile in ('android','androidDark','narrow','phone360','land','pad','padmini','fold','short','large')
  if profile in ('tv','tvwide') and item.get('android',{}).get('environment')=='android-tv':kind='android'
  elif android and 'android' in item:kind='android'
  elif profile in ('windows','miniwin') and 'windows' in item:kind='windows'
  elif profile=='linux' and 'linux' in item:kind='linux'
  elif 'linux' in item or 'windows' in item:kind='layout'
  else:continue
  evidence[key]=kind
 captures['evidence']=evidence
 if captures.get('items') and (base/'runtime/tv-remote.json').exists():
  route=read('runtime/tv-remote.json')
  if all(valid('design/'+v['src'],v['sha']) for v in route['steps']):captures['tvRemote']=route
 if local:
  for item in captures.get('items',{}).values():
   for role in ('studio','linux','android','windows'):
    if role in item:item[role]['src']=(local/item[role]['src']).as_uri()
  for step in captures.get('tvRemote',{}).get('steps',[]):step['src']=(local/step['src']).as_uri()
 trace['runtime']=captures
 trace['renderer'].update(snippets)
 trace['verification']=dict(componentCases=len(checked),testedVersion=test['sdk'],notes=notes,drawn=drawn,tests=con['test'],matrix=con['matrix'],summary=read('roadmap.json'))
 if export:
  import collections
  groups=collections.defaultdict(list)
  for k,v in plans.items():groups[v['id']].append(k)
  def facts(keys):
   reviewed=[k for k in keys if notes.get(k,{}).get('active')]
   return dict(total=len(keys),reviewed=len(reviewed),pending=len(keys)-len(reviewed),usedReferences=len({reviews[k]['image'] for k in reviewed}),referenceTypes=dict(collections.Counter(reviews[k]['match']for k in reviewed)),tested=sum(k in checked for k in keys),next=next((k for k in keys if not notes.get(k,{}).get('active')),None))
  summary=facts(list(plans))
  summary["captures"]=captures.get("counts",{})
  summary['byProfile']={}
  for device in dict.fromkeys(k.split('--')[1]for k in plans):
   keys=[k for k in plans if k.split('--')[1]==device]
   summary['byProfile'][device]={**facts(keys),'proofs':dict(collections.Counter(evidence.get(k,'pending')for k in keys))}
  summary['proofs']=dict(collections.Counter(evidence.get(k,'pending')for k in plans))
  proofLabel={'android':'Android 模拟器系统截图','windows':'Windows 组件图','linux':'Linux 组件图','layout':'桌面模拟目标尺寸','pending':'待采集'}
  summary['byRoute']={k:facts(keys)for k,keys in groups.items()}
  (base.parent/'audit'/'review-progress.json').write_text(json.dumps(summary,ensure_ascii=False,indent=1),'utf8')
  import csv
  with (base.parent/'board-code.csv').open('w',encoding='utf-8-sig',newline='')as f:
   out=csv.writer(f)
   out.writerow(['编号','画布键','逐图审阅','设计观察','本轮修改','参照范围','Neon 图','Neon 源码','Studio 函数和行','Astra Flutter 组件和行','测试矩阵','组件验证','生产接入','在 Studio 中定位','Linux 组件运行图','Android 模拟器系统截图','Windows 组件运行图','目标平台证据'])
   for k,p in plans.items():
    r=reviews[k];n=notes.get(k,{})
    active=n.get('active')
    app=' | '.join(f'{symbol} @ {file}:{line}'for symbol,file,line in n.get('client',[]))
    matrix=(con['matrix']+':'+str(n['testLine'])) if n.get('testLine') else ''
    funcs=' | '.join(f"{fn} @ {trace['functions'][fn][0]}:{trace['functions'][fn][1]}" for fn in reversed(drawn[k])) if r.get('layers') else '需重新渲染'
    out.writerow([p['no'],k,'已看原图和改稿'if active else '版本变化待复核'if n else '待逐图查看',n.get('observation',''),n.get('decision',''),r['match']+(' · '+n['limit'] if n.get('limit') else ''),p['ref'],p['source']+':'+str(p['line']),funcs,app or '待实现',matrix,'通过' if n.get('test')else '待验证','待接入','PureLive-Studio.html?review=1#'+k,*[captures.get('items',{}).get(k,{}).get(platform,{}).get('src','待采集')for platform in ('linux','android','windows')],'Android TV 36 模拟器系统截图' if captures.get('items',{}).get(k,{}).get('android',{}).get('environment')=='android-tv' else proofLabel[evidence.get(k,'pending')]])
 return trace
