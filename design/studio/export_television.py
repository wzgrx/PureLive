"""Build the TV layout catalogue shared by the Studio preview and TelevisionHub.
Edit television-model.json for state, content and intent. Positions are in a
1280 x 720 design space with a wider 5-column variant for 1600 x 900.
"""
from pathlib import Path
import json
s=Path(__file__).resolve().parent
data=json.loads((s/'television-model.json').read_text('utf8'))
photos=json.loads((s/'runtime/fixtures.dart').read_text('utf8').split('const shows = ')[1].split(';')[0].replace(',\n]',']'))
ink='#f3f6ff'
dim='#abb7ce'
blue='#abc9ff'
live=['关注','热门','分区','已关注分区','链接播放','搜索','观看历史','网络电视','多画面','设置']
prefs=['外观与界面','导航与平台','播放与声音','弹幕设置','备份与同步','系统与诊断']
tunes=['夏日海岸','云朵的形状','沿河慢行','在路上','城市晚风','入夜','晨光','逆流','岛屿','遥望','冬日来信','落日航线']
artists=['北辰','云上乐团','日落放映社','林间的风','阿海','山野']
areas=['户外旅行','美食','聊天','汽车','音乐','生活','慢直播','绘画','体育','娱乐','摄影','科技']
navicons=['heart_3','fire','apps_2','pushpin_2','link','search','history','film','layout_grid','settings_3']
swatches=['#3869b8','#1483a5','#7157ae','#238671','#b24953','#bb5737','#ad7c27','#385ab0','#337a84','#aa4b83','#717d96','#454766']
scenic=[2,10,6,8,0,5,7,3,4,1,11,9]
description={
 5:'线路 1　·　正在获取播放地址',6:'按确定键重试，或尝试其他线路',7:'已锁定方向键，按确认解锁',9:'试试刷新，或到其他分区看看',11:'请检查网络后重新加载',15:'换一个关键词，或尝试其他平台',17:'连接失败，已保留原来的搜索词',
 20:'旧版云账号已停用，本机资料可通过备份或局域网迁移。',21:'尚无已保存的平台账号。确认后进入对应平台。',22:'每个平台独立管理，登录信息留在这台设备。',25:'可备份配置和关注列表，也可从云端恢复。',27:'接收端与发送端需要连接同一个局域网。',28:'选择同步内容后，在接收端核对配对码。',29:'让手机与电视连接同一局域网，开启后再用手机扫码配对。',31:'0 个来源　·　0 个频道　·　0 份节目单',33:'更改后从下一次录制生效。',35:'弹幕和本地身份只在此设备显示。',38:'导出前请核对地址和账号信息。',41:'本地预览　·　尚未检查更新',
 43:'可立即刷新，也可以编辑分类或安排任务。',45:'按电视本地时间执行。',46:'计划名称、重复间隔和启动倒计时分别编辑。',51:'支持直播间网址或整段分享内容。',70:'退出后当前播放将结束。',87:'恢复默认背景，保留原始图片。',98:'只清除本机观看历史，清空后不可恢复。',99:'缩短上限前会先提示需要清理的记录。',100:'仅保留最新的记录，超出的旧记录将被移除。',102:'不影响观看历史和关注列表。',103:'仅调整已加载的结果，后续加载可继续排序。',107:'从分享内容中识别直播间，核对后再加入。',108:'将替换这一格的内容，其他画面继续播放。',109:'确认后只改变第二格的直播间。',116:'方向键切换画面，确认键进入当前格操作。\n菜单键打开画质与线路，画面设置中可单独调整弹幕和比例。\n按返回关闭菜单，再次返回退出全屏。',117:'山野阿澈　·　斗鱼　·　只录制当前格',120:'调整画面布局不会更改其他房间的设置。',130:'移除后，匹配这项内容的弹幕会重新显示。',144:'左右调整音量或增益，按确定切换静音，按返回取消。',146:'本机将不再显示这个已关注分区。',156:'关联后可在直播间之间切换。',157:'保留房间与关注，仅解除分组关系。',163:'只取消当前任务，其他时段保持不变。',167:'只移除这条规则，标签和房间仍会保留。',171:'其他预设不会受到影响。',173:'其他主播开播后将不再提醒。',174:'本机关注列表将移除这间直播。',182:'可在设置中启用，记录只保存在本机。',185:'这两个房间会同时出现在关注列表里。',190:'前往平台账号完成登录后可继续。',205:'不影响已经保存的观看记录。',208:'创作者将从关注列表移除。',217:'不会删除视频本身。',222:'原始歌曲会保留在各自的专辑中。',231:'不影响已保存的歌单。',243:'按确定刷新，按上、下键换台。'
}
description[69]=data['notice']
description.update({253:'搜索正在直播的房间，关注后会出现在这里。',259:'原配对码已失效，仍可在电视上输入。',261:'电视模式使用方向键，返回设置可恢复自动选择。',264:'请先阅读版本说明。预览不会下载或安装软件。'})
description.update({205:'取消后从追番列表移除，保留观看历史。',208:'此操作会同步到当前哔哩哔哩账号。',217:'仅影响这一条本机记录，原视频、云历史和收藏仍会保留。'})
def _record(r):
 summary=' '.join(l.strip().lstrip('- ')for l in r['notes'].splitlines() if l.strip() and not l.startswith(('#','|')))
 return dict(version=r['version'],date=r['date'],summary=summary[:88]+('…' if len(summary)>88 else ''),
             files=[item['name'] for item in r['files'] if item['name'].endswith('.apk')])
releases={r['version']:_record(r) for r in json.loads((s/'runtime/releases.json').read_text('utf8'))}

def make(entry,wide):
 seq=entry['seq'];items=entry['opts'];layout=entry['type'];title=entry['title'];slug=entry['id'].split('.')[-1];later=entry['stage']=='scroll1'
 cells=[];focus=[];preferred=None
 def emit(kind,x,y,w,h,t='',sub='',*,act='',pic=-1,icon='',tone='',value='',size=0,sel=False):
  node=dict(k=kind,b=[round(a,1)for a in [x,y,w,h]])
  for key,z in dict(t=t,hint=sub,action=act,icon=icon,tone=tone,value=value,sz=size,selected=sel).items():
   if z:node[key]=z
  if pic>=0:node['pic']=pic
  if act:
   node['index']=len(focus);focus.append(node)
   assert x>=0 and y>=0 and x+w<=1280.1 and y+h<=720.1 and h>=40 and w>=40,(seq,node)
  cells.append(node)
  return node
 def text(x,y,w,h,t,size=19,c=''):
  emit('text',x,y,w,h,t,tone=c,size=size)
 def photo(i,x,y,w,h):
  emit('img',x,y,w,h,pic=i%12)
 def bg(i=10):
  photo(i,0,0,1280,720)
  emit('shade',0,0,1280,720)
 def top(left=50):
  text(left,32,1040,51,title,32)
  text(1112,37,135,44,'12:28',20,'right')
 def tip(t='方向键移动　　 确定  选择　　 返回  上一级'):
  text(50,656,1180,39,t,17,'tip')
 def buttons(words,x,y,w,selected=None,h=50):
  if not words:return
  gap=10;avail=w-(len(words)-1)*gap
  dims=[max(85,42+sum(10 if ord(c)<128 else 19 for c in a))for a in words]
  factor=min(avail/sum(dims),1.10)
  for i,(t,span)in enumerate(zip(words,dims)):
   emit('chip',x,y,span*factor,h,t,act=t,sel=i==selected,size=18 if factor>.92 else 16)
   x+=span*factor+gap
 def menu(words,x,y,w,bottom,active=-1,icons=None,kind='item'):
  step=min(80,(bottom-y)/max(1,len(words)))
  for j,word in enumerate(words):
   a,_,b=word.partition('=')
   if layout=='choice' and seq!=202:b='✓' if j==active else b
   if seq==202 and j==0:b='已收藏 · 移出'
   if layout=='platform':b='已显示'
   if layout=='icons':b='默认图标'
   if layout=='order'and not a.startswith('保存'):b=str(j+1)+'  ↕'
   if layout=='check'and a not in ['清空选择','保存','新建标签','全部平台']:b='已选'if j==0 else'未选'
   if slug=='song'and not j:b='紧接当前曲目'
   aicon=icons[j%len(icons)]if icons else ''
   if layout=='icons':aicon=navicons[live.index(a)]if a in live else 'settings_3'
   if layout=='form'and b:aicon='edit'
   if layout=='choice'and slug=='icon-picker':aicon=['heart_3','heart_3','star','fire','shapes','apps_2'][j]
   if layout=='tags'and b:aicon='price_tag_3'
   if a.startswith(('移出','删除','清空','清除','取消关注','解除关联')):tone='danger'
   else:tone=''
   emit(kind,x,y+j*step,w,max(44,step-(4 if seq==128 else 8)),a,act=a,icon=aicon,value=b,tone=tone,sel=j==active,
        size=19 if layout in ('list','settings','about','platform','wall','icons','tags') else 0)
 def grid(x,y,w,bottom,style,offset=0,count=0):
  cols=(5 if wide else 4)if style not in ('wallgrid','landscapes','albums','folders')else 4 if wide else 3
  if style=='home':cols=4 if wide else 3
  gap=18;cw=(w-(cols-1)*gap)/cols;ch=(bottom-y-gap)/2
  amount=min(count or cols*2,cols*2)
  for j in range(amount):
   i=(offset+j)%12
   u=x+j%cols*(cw+gap);v=y+(j//cols)*(ch+gap)
   _,name,host,views,caption,_=photos[i]
   name,host=host,name
   act='room:'+str(i);pill='直播'
   kind='tile'
   if style=='skeleton':emit('slab',u,v,cw,ch);continue
   if style=='long'and j==0:host='穿越雪山营地，一路向北探索山间小径和无人海岸的落日'
   if style=='areas':name,host,pill,act=areas[i],['哔哩哔哩','斗鱼','抖音','虎牙'][i%4],'已关注'if seq==50 else'进入分区','area:'+str(i)
   if style=='iptv':name,host,pill,act='频道 '+str(j+(45 if later else 1)),caption,'正在播出','channel:'+str(i)
   if style in ('video','detail','creator','history'):
    name,host=host,name
    pill=str((i+2)*3)+':0'+str(i%9)
    act='video:'+str(i)
    if seq==191:host+=' · '+str(i+1)+' 小时前'
    if seq==193:name=str(j+1)+'　'+name;host=views+' 次播放'
    if seq==195:pill='待看 · '+pill
    if style=='history':pill=('昨天 'if j>=3 else'今天 ')+str(19-j)+':28';host+=(' · 已看 40%'if seq==197 else ' · 直播')
    if seq==53:act='room:'+str(i)
    if seq in (210,211):name=str((21 if later else 1)+j)+'　'+name
   if style=='cinema':name,host,pill,act=caption,'更新至第 '+str(i+4)+' 集','已追'if seq in [198,199]else '剧集','season:'+str(i)
   if style in ('wallgrid','landscapes'):
    i=scenic[(offset+j)%(6 if style=='landscapes'else 12)];name,host,pill,act,kind=photos[i][4],'','','wall:'+str(i),'painting'
   if style in ('albums','folders'):
    name=tunes[i]if style=='albums'else ['稍后欣赏','户外纪录片','音乐现场','随身课堂','旅行计划','好吃的','游戏日记','电影'][j]
    host=artists[i%6]if style=='albums'else '收藏夹'
    pill=(str(j+1)+' 天前'if seq==225 else str(26-j*2)+(' 首'if style=='albums'else ' 个视频'))
    act=('album:'if style=='albums'else 'folder:')+str(i)
   emit(kind,u,v,cw,ch,name,host,act=act,pic=i,value=pill)
 def tracks(y=175,bottom=633,size=6):
  for j in range(size):
   i=(j+(6 if later else 0)+({232:4,226:2,224:1,219:3}.get(seq,0)))%12
   dy=(bottom-y)/size
   name=tunes[i]if seq!=218 else '海岸之声 · '+tunes[i]
   emit('item',54,y+dy*j,1172,dy-6,str(j+1+(6 if later else 0)).zfill(2)+'　  '+name,artists[i%6],act='song:'+str(i),pic=i,value='正在播放' if j==0 and seq==62 else '0'+str(3+i%3)+':'+str(12+i*3))
 def overlay():
  if 107<=seq<=122:
   for i in range(4):photo(i,(i%2)*640,(i//2)*360,640,360)
  elif seq==258:photo(0,0,0,1280,720)
  elif 123<=seq<=144 or 245<=seq<=247 or 213<=seq<=215:photo(2 if seq>=213 else 0,0,0,1280,720)
  elif 86<=seq<=97:photo(10,0,0,1280,720)
  elif 218<=seq<=242:
   photo(2,64,90,440,440)
   text(560,145,640,80,'夏日海岸',38)
   text(560,223,640,56,'北辰 · 海岸之声',24,'sub')
  else:
   text(54,33,1000,52,'我的视频'if 190<=seq<=217 else '观看历史'if seq in (98,99,100,249)else'关注',32)
   for j in range(8):photo(j,54+j%4*298,120+(j//4)*233,280,195)
  emit('veil',0,0,1280,720)
 if layout in ('play','wallpreview'):
  bg(10 if layout=='wallpreview'else 2 if seq==212 else 0)
  if seq in (3,5,6,7,243):
   emit('veil',0,0,1280,720)
   text(200,244,880,72,title,35,'center')
   if seq in description:text(140,315,1000,45,description[seq],20,'tip')
   buttons(items,528 if len(items)==1 else 478,389,352)
  elif seq in (4,244,251):
   cells.pop()
   if seq==244:emit('item',52,566,453,86,'02　山野阿澈','斗鱼 · 雪山之巅',act='房间列表',value='2 / 22')
   if seq==251:emit('chip',493,588,294,60,title,icon='check',act='关闭')
  else:
   text(56,39,1068,60,title,30)
   text(1120,42,115,52,'12:28',21,'right')
   if seq==212:
    text(725,122,428,43,'这段光线真好',23,'videoComment')
    text(256,458,768,58,'沿着海岸走，风从远处吹来。',27,'videoCaption')
    emit('progress',60,532,1160,40,'03:17',value='12:06')
    icons=['previous','pause_fill','next','rewind','seekAhead','episodes','','quality','line','dan','captions','discussion','fullscreen']
    sizes=[100,80,100,95,95,78,73,78,78,78,78,78,78]
    x=(1280-sum(sizes)-8*(len(items)-1))/2
    for word,w,icon in zip(items,sizes,icons,strict=True):
     emit('chip',x,583,w,62,word,act=word,icon=icon,sel=word in ('弹幕','字幕'),size=16)
     x+=w+8
    preferred=1
   else:
    if layout=='play':text(57,517,1094,53,'山野阿澈　·　斗鱼　　12.6 万人正在观看',21,'')
    buttons(items,54,583,1172,None,62)
   tip('左右选择　　 确定  操作　　 返回  隐藏控件')
 elif layout in ('full','multi'):
  full=layout=='full'
  if not full:top()
  for j in range(4):
   w=624 if full else 439;h=338 if full else 258
   emit('painting',(12 if full else 48)+(j%2)*(w+8),(16 if full else 99)+j//2*(h+8),w,h,str(j+1)+'  '+photos[j][2]+(' · 有声' if not j else''),act='slot:'+str(j),pic=j)
  if not full:menu(items,959,102,274,626);tip('选择画面后按确定打开操作菜单　　　 返回  退出')
 elif layout in ('drawer','chat','super','comments'):
  overlay()
  if 123<=seq<=132 or seq in (214,215,246,247):cells.pop()
  emit('panel',728,0,552,720)
  text(764,42,470,51,title,28)
  if seq==215:
   buttons(items,762,108,482,0)
   for j,line in enumerate(['这段海浪声很治愈','日落拍摄的时间是几点？','期待下期的海岛旅行','这集的调色真好看']):
    emit('item',762,174+94*j,482,86,('置顶 · ' if not j else '')+artists[j]+'　12:'+str(28-j),line,
       value=str(98-j*13)+' 赞 · '+str(6-j)+' 回复',act='message:'+str(j))
   buttons(['加载更多'],762,563,482)
  elif layout=='drawer':
   at=1 if seq==246 else len(items)-1 if later else 0
   menu(items,762,112 if seq==128 else 117,482,646 if seq==128 else 643,at);preferred=at
  else:
   buttons(items,762,112,482,0)
   messages=['下次还会来这里吗','这个机位好漂亮','谢谢分享，已经收藏','海风的声音听得很清楚','今天来得正好']
   for j,line in enumerate(messages[:3 if layout=='super'else 5]):
    hint=(('置顶 · 'if j==0 else '')+str(98-14*j)+' 赞　'+str(6-j)+' 回复')if layout=='comments' else ''
    emit('item',762,187+86*j,482,76,artists[j]+'　'+(('¥'+str(30+20*j))if layout=='super'else ''),line+'　'+hint,act='message:'+str(j))
  text(760,648,480,42,'上下选择　　 确定  打开　　 返回  关闭',17,'tip')
 elif layout in ('confirm','choice','dialog','form','order','check','matrix','help','notice','qr','colors','batch','one'):
  overlay()
  hint=description.get(seq,'')
  dialogW=1000 if seq==179 else 946 if layout in ('matrix','qr','notice','help','batch','one','colors')else 754 if layout in ('form','dialog')else 670
  if layout in ('confirm','help','notice','qr','colors','matrix','batch','one'):
   h=dict(confirm=241,help=349,notice=404,qr=454,colors=484,matrix=467,batch=588,one=588)[layout]
  else:h=min(640,136+len(items)*68+(54 if hint else 0))
  x=(1280-dialogW)/2;y=(720-h)/2;ww=dialogW-72
  emit('panel',x,y,dialogW,h)
  x+=36
  text(x,y+24,ww,50,title,28)
  y0=y+90
  if hint:
   text(x,y0-7,ww,(198 if layout=='notice'else 159 if layout=='help'else 46),hint,20 if layout in ('notice','help')else 18,'sub')
   y0+=51
  if layout in ('confirm','notice','help'):
   sizes=sum(max(85,42+len(t)*19)for t in items)*1.1+10*(len(items)-1)
   buttons(items,x+ww-sizes,y+h-89,sizes)
   if layout=='confirm'and (seq in [87,98,100,102,130,146,157,163,167,171,174,205,208,217,222,231]):focus[-1]['tone']='danger'
  elif layout=='qr':
   emit('qr',x,y+98,248,248)
   text(x+285,y+114,ww-300,82,items[0],22)
   text(x+285,y+196,ww-300,50,'演示码 · 未建立设备连接',19,'accent')
   address={105:'http://192.0.2.10:8888/preview',106:'https://live.bilibili.com/123'}.get(seq,'地址将在电视开启服务后显示。')
   text(x+285,y+252,ww-300,59,address,18,'sub')
   if seq==262:buttons(['重新生成','结束分享'],x+ww-343,y+h-86,343)
   else:buttons(['关闭' if seq in (105,106) else'取消'],x+ww-110,y+h-86,105)
  elif layout in ('colors','matrix'):
   cols=4
   for i,t in enumerate(items):
    emit('color'if layout=='colors'else'item',x+i%cols*(ww+12)/cols,y+102+(i//cols)*87,(ww+12)/cols-12,73,t,act=t,sel=not i,tone=swatches[i]if layout=='colors'else'',value=swatches[(i+1)%12]if seq==90 and i>5 else '')
   text(x,y+h-91,ww-138,52,'确定  应用所选项　　 返回  取消',18,'sub')
   buttons(['取消'],x+ww-112,y+h-89,109)
  elif layout in ('batch','one'):
   buttons(items,x,y0,ww,0)
   for j in range(4):
    u=(j+6 if later else j);name=photos[u][2];tag='房间 '+str(17+j if later else 1+j)
    if seq in (168,170):name='标签 · 户外' if j==0 else name;tag='开播时打开'
    if seq==234:name=tunes[j];tag=artists[j]
    emit('item',x,y0+77+j*82,ww,72,name,tag,act='select:'+str(u),pic=u,value='✓' if j==0 else '○',sel=not j)
   preferred=len(items)+(3 if later else 0)
   text(x,y+h-77,ww,47,('已选择 1 项　　 确定键选择　　 返回键关闭' if layout=='batch' else'按确认选择一个房间　　 返回键关闭'),18,'tip')
  else:
   active=(1 if seq in (99,261) else 0)if layout in ('choice','check')else-1
   if seq==179:
    half=(ww-16)/2
    menu(items[:9],x,y0,half,y+h-29,active)
    menu(items[9:],x+half+16,y0,half,y+h-29)
   else:
    menu(items,x,y0,ww,y+h-29,active)
   preferred=max(active,0)
 elif seq==37:
  top()
  text(54,98,1168,54,'只管理此设备的应用专用备份，清理应用数据前请先导出。',20,'sub')
  buttons(items,54,174,1168)
  for j,name in enumerate(entry['copies']):
   y=260+j*106
   emit('item',54,y,1038,94,name,['12 月 3 日　·　268 KiB','11 月 22 日　·　18 KiB'][j],act='localPreview:'+str(j))
   emit('item',1104,y,122,94,'更多',act='localMenu:'+str(j))
  preferred=4
  tip('确认  预览　　 右键、长按确认或菜单键  更多操作　　 返回  上一级')
 elif seq in (31,32):
  top()
  menu(items,50,104,420,634)
  text(502,104,700,48,'3 个列表 · 42 个频道 · 168 个节目',19,'sub')
  for j,name in enumerate(entry['playlists']):
   y=163+j*75
   emit('item',498,y,607,66,name,act='playlist:'+str(j),value='当前列表'if not j else'切换',sel=j==0,size=19)
   emit('item',1116,y,114,66,'更多',act='feedMenu:'+str(j),size=19)
  if later:preferred=len(items)-1
  tip('方向键移动　　 确定  打开或切换　　 返回  上一级')
 elif layout in ('list','about','settings','split','icons','tags','platform'):
  setting=layout=='settings'
  top()
  x=58;w=1164
  y=105
  if setting:
   side=0 if seq==68 else 2 if seq==256 else seq-72
   menu(prefs,50,y,275,586,side,['apps_2','pushpin_2','play_circle','subtitles','sync','information'])
   x=364;w=864
   preferred=0 if seq==68 else 9 if seq==256 else 6
  elif layout=='split':
   menu(items,50,109,305,590,0)
   emit('panel',383,110,847,485)
   entry0=releases[items[0]]
   text(415,141,768,64,'v'+entry0['version']+'  ·  '+entry0['date'],29)
   text(415,222,751,156,entry0['summary'],20,'sub')
   buttons(['更新说明','下载文件','打开发布页'],414,469,766,h=62)
   preferred=0
  else:
   x=148;w=984
   if seq in description:text(x,y-6,w,48,description[seq],19,'sub');y+=52
   if layout=='about':
    text(x,y,w,80,'PureLive    /    Astra 6.3   设计预览',29,'accent');y+=89
   if seq==81:buttons(['直播','视频','音乐','图标管理'],x,y,w,0);y+=72
  if layout!='split':
   menu(items,x,y,w,633,0 if setting and seq==68 else -1,(['heart_3','price_tag_3','search','apps_2'] if layout=='tags'else None))
   if later:preferred=len(focus)-1
  tip('确认 显示或隐藏　 ·　 长按确认或菜单键调序　 ·　 返回 退出'if layout=='platform' else'上下移动　　 确定  打开或切换　　 返回  上一级')
 elif layout=='state':
  text(216,202,848,89,title,33,'center')
  text(166,289,948,76,description[seq],21,'tip')
  bwidth=sum(max(85,42+len(t)*19)for t in items)*1.10+10*(len(items)-1)
  buttons(items,640-bwidth/2,400,bwidth)
  if seq in (9,11):text(54,34,680,51,'户外旅行 · 斗鱼',28)
  if seq in (15,17):text(54,34,850,51,'搜索　户外旅行 · 全部平台',28)
  tip()
 elif layout=='wall':
  top();menu(items,48,92,349,644)
  photo(10,428,110,797,449)
  text(428,576,780,53,'直播结束后按原设置恢复壁纸' if seq==260 else '当前背景　·　云上之城',22,'sub')
  tip('选择来源　　 确定  预览　　 返回  设置')
 elif layout=='songplayer':
  photo(2,85,83,430,405);text(578,119,646,72,title,34)
  text(578,205,640,42,'标准音质 · 顺序循环',19,'sub')
  text(578,277,640,73,'暂无歌词',22,'sub')
  text(578,399,640,46,'上键选择进度条，左右定位，长按加速',18,'sub')
  emit('progress',64,509,1152,49,'01:13',value='04:23',act='歌曲进度')
  x=55
  marks={'上一首':'previous','暂停':'pause_fill','下一首':'next','喜欢':'heart_3','播放队列':'episodes','播放设置':'equalizer'}
  for name,w in zip(items,[112,98,112,119,92,94,95,121,117,119],strict=True):
   emit('chip',x,587,w,61,name,act=name,icon=marks.get(name,''),sel=name=='歌词',size=16)
   x+=w+10
  preferred=2
 elif layout=='proxy':
  top()
  emit('item',132,136,1016,75,items[0].split('=')[0],value='关',act='启用代理')
  text(152,233,978,70,'代理地址和端口仅在启用后可编辑。',20,'sub')
  menu(items[1:],132,331,1016,567)
  tip()
 elif layout=='duo':
  top()
  for j in range(2):
   emit('painting',50+j*600,144,581,328,str(j+1)+'　'+photos[j][2]+(' · 有声' if not j else ''),pic=j,act='slot:'+str(j))
  buttons(items,50,529,1077)
  preferred=1
  tip('白框指示当前操作画面　　 声音来自标有「有声」的画面')
 elif layout=='edge':
  top(292);emit('panel',0,0,248,720);menu(live,19,70,211,680,2,navicons)
  buttons(items,292,100,920,0)
  grid(292,179,929,628,'home')
  preferred=13+(3 if wide else 2)
  tip('向左返回侧栏　　 确认  进入房间')
 elif layout=='home':
  emit('panel',0,0,255,720)
  text(36,25,193,52,'PureLive',28,'accent')
  menu(live,19,93,216,688,0,navicons)
  top(294)
  text(296,95,816,51,'直播中 · 8　　未开播 · 4',20,'sub')
  grid(295,167,942,623,'home')
  tip('右键进入房间区　　 确定  选择　　 返回  退出')
 else:
  top()
  y=100
  if seq==200:
   photo(2,52,105,586,328)
   text(54,448,584,48,'山野阿澈　 ·　12:06　 ·　12.6 万次播放',21,'sub')
   text(54,500,584,50,'沿着海岸线，从清晨走到黄昏。',21)
   buttons(['视频简介','相关推荐'],54,568,584)
   emit('slab',52,428,586,5,tone='sub')
   emit('slab',52,428,159,5,tone='accent')
   menu(['继续播放=第 1 集 · 03:17',*items],680,100,548,645)
   preferred=2
   tip('确认播放　　 方向键选择操作　　 返回  视频列表')
  elif layout in ('detail','episodes'):
   if not later:
    photo(0,53,107,356,186)
    text(445,118,768,61,'第 3 集  ·  看到 03:17'if layout=='episodes'else'山野阿澈　·　12.6 万播放',23,'sub')
    buttons(items,444,197,782,0)
    y=321
   else:buttons(items,54,100,1170,0);y=194
   if layout=='episodes':
    text(53,y,1076,44,'选集',22)
    for j in range(18):
     a=str((19 if later else 1)+j)
     emit('chip',55+196*(j%6),y+57+(j//6)*75,180,61,'第 '+a+' 集',act='episode:'+a,sel=(j==2 and not later))
    if later:preferred=len(focus)-1
   else:
    buttons(['第 1 段','第 2 段','第 3 段'],54,y,1065,0)
    text(54,y+58,1110,44,'相关视频',20,'sub')
    for j in range(5 if wide else 4):
     cw=(1174+16)/(5 if wide else 4)
     a=(j+1+(4 if later else 0))%12
     emit('tile',54+j*cw,y+107,cw-16,205,photos[a][1],photos[a][2],pic=a,value='12:06',act='video:'+str(a))
    if later:preferred=len(focus)-1
  elif layout in ('music','tracks','mini'):
   buttons(items,54,y,1170,0)
   if layout=='mini':
    tracks(185,513,4)
    emit('panel',45,559,1190,123);photo(2,70,574,98,94)
    text(194,587,466,60,'夏日海岸 · 北辰',22)
    emit('slab',194,659,1009,4,tone='sub')
    emit('slab',194,659,280,4,tone='accent')
    x=705
    for name,icon,w in [('打开播放器','',151),('上一首','previous',115),('暂停','pause_fill',94),('下一首','next',115)]:
     emit('chip',x,590,w,50,name,act=name,icon=icon,size=16)
     x+=w+10
    preferred=len(focus)-2
   else:tracks(171,639);tip()
  elif layout in ('search','people','recent'):
   buttons(items,54,y,1174,0);y=177
   if layout=='people':
    for j in range(6):
     name=artists[j]if seq in(228,229)else photos[j][2]
     emit('person',54,y+j*76,1172,69,name,('哔哩哔哩' if seq!=13 else ['斗鱼','虎牙','哔哩哔哩'][j%3]),pic=j,act='creator:'+str(j),value='关注'if seq==13 else'已关注')
    preferred=len(items)
   else:
    if layout=='search':
     text(56,y+14,950,48,'最近搜索',21,'sub')
     buttons(['户外旅行','音乐现场','游戏直播','清空历史'],54,y+74,1050)
     text(56,345,930,51,'搜索范围',21,'sub')
     buttons(['全部平台','哔哩哔哩','斗鱼','虎牙','抖音','快手']if seq!=57 else ['全部','影视','用户','番剧'],54,407,1092,0)
     text(56,522,943,51,'按确认输入，也可从手机发送关键词。',19,'sub')
    else:grid(54,184,1172,629,'grid')
   tip()
  else:
   buttons(items,54,y,1172,0)
   offset=(6 if later else {48:3,53:4,59:1,60:4,61:3,191:2,192:3,193:5,195:7,197:9,198:4,199:8,225:4}.get(seq,0))
   grid(54,175,1172,636,layout,offset,6 if seq in [50,211]else 0)
   if layout!='skeleton':preferred=len(focus)-1 if later else len(items)
   tip('按确认预览　　 返回  上一级'if layout in ('wallgrid','landscapes')else'方向键移动　　 确定  打开　　 返回  上一级')
 if not focus and seq!=4:raise ValueError(seq)
 index=preferred if preferred!=None else 0
 if len(focus):assert 0<=index<len(focus),(seq,index)
 return dict(nodes=cells,initial=index)
def area_panel(examples):
 # Hidden until the user opens the category picker. Retain the six-column
 # focus order and use the same design coordinates on both TV profiles.
 rows=[dict(k='shade',b=[0,0,1280,720]),dict(k='panel',b=[56,40,1168,640]),
       dict(k='text',b=[92,64,820,48],t='浏览分区 · 选择平台',sz=29)]
 for i,name in enumerate(examples):
  rows.append(dict(k='item',b=[92+i%6*184,135+i//6*76,170,62],t=name,action='sectionSite:'+name,index=i,sz=19))
 rows.append(dict(k='text',b=[92,606,910,46],t='示例分区　·　百度直播需要目录配置　·　返回键取消',tone='tip',sz=17))
 rows.append(dict(k='chip',b=[1048,600,144,54],t='返回',action='closeSites',index=len(examples),sz=19))
 return dict(nodes=rows,examples=examples)

def video_text_panel(labels):
 panel=[dict(k='panel',b=[860,-24,444,768]),
        dict(k='text',b=[890,38,365,52],t='字幕与视频弹幕',sz=24),
        dict(k='text',b=[898,250,350,42],t='沿用画面弹幕的屏蔽规则',tone='sub',sz=17),
        dict(k='text',b=[898,305,350,40],t='字幕轨',tone='trackHint',sz=17)]
 specs=[('视频字幕','videoCaptions',107,'captions'),('视频弹幕','videoDan',180,'dan'),
        (labels[0],'trackZh',351,''),(labels[1],'trackEn',424,''),('返回视频','closeText',538,'')]
 for i,(title,action,y,icon) in enumerate(specs):
  row=dict(k='item',b=[879,y,382,64],t=title,action=action,index=i,sz=19)
  if icon:row['icon']=icon
  panel.append(row)
 return panel

out=dict(rooms=photos,qr=data['qr'],routes=json.loads((s/'tv-navigation.json').read_text('utf8')),pages={})
for e in [*data['states'],*data.get('details',[])]:
 out['pages'][e['id']+'@'+e['stage']]=dict(type=e['type'],num=e['seq'],title=e['title'],normal=make(e,False),wide=make(e,True))
 if e['seq']==42:
  out['pages'][e['id']+'@'+e['stage']]['history']=[releases[k]for k in e['opts']]
 if e['seq']==49:
  out['pages'][e['id']+'@'+e['stage']]['areaPanel']=area_panel(e['examples'])
 if e['seq']==212:
  out['pages'][e['id']+'@'+e['stage']]['textPanel']=video_text_panel(e['tracks'])
text=json.dumps(out,separators=(',',':'),ensure_ascii=False)
(s/'renderer/television_data.js').write_bytes(('// Generated by export_television.py\nconst tvAtlas63='+text+';\n').encode())
(s.parents[1]/'native/astra_ui/lib/src/television_index.dart').write_bytes(("// Generated by design/studio/export_television.py\nconst tvAtlasData = r'''"+text+"''';\n").encode())
