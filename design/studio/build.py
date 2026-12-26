"""Build PureLive Studio locally with Python 3.10+ and no network."""
from pathlib import Path
import argparse,base64,gzip,hashlib,json,mimetypes,re,tempfile,uuid
here=Path(__file__).resolve().parent
d=here.parent
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--output',type=Path)
parser.add_argument('--probe',type=Path)
parser.add_argument('--project',type=Path)
parser.add_argument('--evidence',type=Path,help='Optional local design/ directory with full Neon and runtime evidence')
parser.add_argument('--previews',type=Path,help='Desktop snapshot folder with run.jsonl and PNGs, for inspection only')
parser.add_argument('--local-playback',type=Path,help='Embed additional private playback runs in the local HTML only')
args=parser.parse_args()
if args.output and args.output.resolve().is_relative_to(here):
 raise SystemExit('Choose a destination outside studio sources.')
local=args.evidence.resolve() if args.evidence else None
if local and not all((local/name).is_file()for name in ['studio/neon-index.json','studio/reference-library.json','studio/sources.json','audit/runtime/index.json']):
 raise SystemExit('Expected a complete local design/ directory')

def read(p):return p.read_text('utf-8')
def load(n):
 if n in ('neon-index','reference-library','sources'):
  return json.loads(read(local/('studio/'+n+'.json') if local else here/(n+'.map.json')))
 return json.loads(read(here/(n+'.json')))
def js(v):return json.dumps(v,ensure_ascii=False,separators=(',',':')).replace('<','\\u003c')
def asset(p):return 'data:'+({'ttf':'font/ttf','otf':'font/otf','webp':'image/webp'}.get(p.suffix[1:]) or mimetypes.guess_type(p.name)[0])+';base64,'+base64.b64encode(p.read_bytes()).decode()
data={k:load(k) for k in ['catalog','inventory','providers','extension']}
# Reuse the offline client dictionaries for interactive settings and search.
# Design comparison and layer editing always retain the original labels.
language_codes=load('preferences-model')['languageCodes']
data['languageCodes']=language_codes
data['languageText']={}
languages=d.parent/'native/astra_ui/assets/languages'
for code in language_codes.values():
 if not re.fullmatch('[a-z]{2}(?:_Hant)?',code):raise ValueError('Invalid language tag')
 file=languages/(code+'.json')
 if code!='zh' and file.is_file():data['languageText'][code]=json.loads(read(file))
inv=data['inventory']
inv['scrolls']={}
for key,plan in load('blueprints').items():
 if plan['stage'].startswith('scroll'):
  prefix=key.rsplit('--',1)[0];inv['scrolls'][prefix]=max(inv['scrolls'].get(prefix,0),int(plan['stage'][6:]))
inv['plans']=load('blueprints');inv['symbols']=load('neon-symbols')
names=json.loads(re.search(r"const sourceNames=(\[.*?\]);",read(here/'editor/state.js'))[1].replace("'",'"'))
inv['platforms']=[dict(p,name=name) for name,p in zip(names,data['providers'],strict=True)]
trace=data['trace']=load('neon-index')
trace['matrix']=load('targets')
photos=data['assets']={p.name:asset(p) for p in sorted((d/'assets').iterdir()) if p.suffix in ['.jpg','.ttf','.otf','.webp']}
if local:
 photos['CustomIcons.ttf']=asset(local/'assets/CustomIcons.ttf')
 for item in json.loads(read(d/'assets/reference-marks.json'))['marks']:
  name=item['asset']
  if Path(name).name!=name or not name.startswith('mark_'):raise ValueError(name)
  photos[name]=asset(local/'assets'/name)
else:
 # Use a text fallback when a standalone checkout lacks platform artwork.
 from html import escape
 def badge(label):
  body='<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48"><rect rx="12" width="48" height="48" fill="#234f96"/><text fill="white" x="24" y="32" font-size="23" font-family="sans-serif" text-anchor="middle">'+escape(label)+'</text></svg>'
  return 'data:image/svg+xml;base64,'+base64.b64encode(body.encode()).decode()
 names={row['source_id']:row['name'][:1] for row in inv['platforms']}
 for item in json.loads(read(d/'assets/reference-marks.json'))['marks']:
  photos[item['asset']]=badge(names.get(item['asset'][5:-5],'P'))
 for i in range(4):photos['emoji_'+str(i)+'.png']=badge(['笑','赞','好','哇'][i])
# Reference screenshots remain in the archive. Use current client marks in editable boards.
client_icons = d.parent/'apps/client/assets'
from runtime.picture_samples import reactions
samples=reactions(client_icons)
inv['sampleReactions']=list(samples)
for name,body in samples.items():
 photos[name]='data:image/webp;base64,'+base64.b64encode(body).decode('ascii')
data['badgeKeys']=[]
for file in sorted((client_icons/'platforms').glob('*.webp')):
 photos['mark_'+file.name]=asset(file)
 data['badgeKeys'].append(file.stem)
# Read only published artwork. Missing client assets remain absent in a
# standalone Studio checkout rather than masquerading as current exports.
client=client_icons.parent
icons=data['clientArtwork']={}
for path in [
 *['assets/icons/windows/'+file.name for file in sorted((client_icons/'icons/windows').glob('tray_*.png'))],
 'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
 'android/app/src/main/res/drawable-xhdpi/banner.png',
 'android/app/src/main/res/drawable-v26/ic_launcher_foreground.xml',
 'android/app/src/main/res/drawable-v33/ic_launcher_monochrome.xml',
 'android/app/src/main/res/values/launcher_colors.xml',
 'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png',
 'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png',
 'windows/runner/resources/app_icon.ico','linux/runner/purelive.png',
 *['assets/icons/tray_'+kind+tone+'.png' for kind in ['template','recording'] for tone in ['','_dark']]
]:
 file=client/path
 if file.is_file():
  icons[file.name]={'path':'apps/client/'+path,'src':asset(file)}
# Keep density variants under their relative path. Android uses identical
# basenames in multiple folders, so a name alone would lose several sizes.
library=data['iconExports']=[]
for group,pattern in [
 ('android','android/app/src/main/res/mipmap-*/ic_launcher.png'),
 ('android','android/app/src/main/res/drawable-*/launch_image.png'),
 ('android','android/app/src/main/res/drawable-xhdpi/banner.png'),
 ('android','android/app/src/main/res/mipmap-anydpi-v*/ic_launcher.xml'),
 ('android','android/app/src/main/res/drawable-v*/ic_launcher_*.xml'),
 ('android','android/app/src/main/res/values/launcher_colors.xml'),
 ('android','android/app/src/main/res/drawable/shortcut_*.xml'),
 ('android','android/app/src/main/res/drawable/ic_live_notice.xml'),
 ('android','android/app/src/main/res/drawable/astra_recording.xml'),
 ('apple','ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png'),
 ('apple','ios/Runner/Assets.xcassets/LaunchImage.imageset/*.png'),
 ('apple','macos/Runner/Assets.xcassets/AppIcon.appiconset/*.png'),
]:
 for file in sorted(client.glob(pattern)):
  relative=file.relative_to(client).as_posix()
  full='apps/client/'+relative
  entry=dict(group=group,name=file.name,path=full,folder=file.parent.name)
  if file.suffix=='.png':
   raw=file.read_bytes()
   entry['width']=int.from_bytes(raw[16:20],'big')
   entry['height']=int.from_bytes(raw[20:24],'big')
  if icons.get(file.name,{}).get('path')==full:
   entry['native']=file.name
  else:
   entry['src']=asset(file)
  library.append(entry)
for path in ['native/astra_ui/assets/PureLiveMedia.ttf','native/astra_ui/assets/brand.png']:
 file=d.parent/path
 if file.is_file():icons[file.name]={'path':path,'src':asset(file)}
photos['mark_app.webp']='data:image/svg+xml;base64,'+base64.b64encode((here/'brand.svg').read_bytes()).decode()
photos['astra-brand.svg']=photos['mark_app.webp']
for i,p in enumerate(x for x in trace['images'] if x.endswith('.png') and 'emo/images/bilibili/' in x):
 if i>=4:break
 photos['emoji_'+str(i)+'.png']='data:image/png;base64,'+trace['images'][p]
data['licenses']={p.name:read(p) for p in sorted((d/'assets').glob('*.txt'))}
e=load('reviews')
stamp=here/'render-proof.json'
# The browser expands the base catalogue with provider templates and extensions.
# All three collections use the same keys as the Flutter preview host.
matrix=json.loads(read(here.parents[1]/'native/astra_ui/test/boards.json'))
if len(inv['plans'])!=len(matrix) or {b['key'] for b in matrix}!=set(inv['plans']):
 raise ValueError('Duplicate, missing or unexpected Flutter board key')
proof=load('render-proof') if stamp.is_file() else {}
if not e or list(inv['plans'])!=list(e):raise ValueError('Inconsistent design and review keys')
data['audit']=dict(pictures=load('reference-library'),sources=load('sources'),catalog=e,rev=trace['summary']['rev'],summary=[format(len(e),',')+' 张图按设备、状态和源码入口重排。每张图都可单独编辑，标记与备注只随本机项目保存。','Neon 参照包含客户端截图、组件测试和同类入口。配对图不能证明该设备已运行。','设计分析依赖源码、原图与布局规则。自动检查不会标为人工已复核。系统菜单、权限、外部登录与真实播放仍需原生验收。'])
assert all(r['image'] in data['audit']['pictures'] for r in e.values())
trace['summary'].update(extra=4206,allBoards=len(e),addedScenes=103,allEntries=len({r["id"] for r in inv["plans"].values()}),adaptations=3661,referenceCount=len(data['audit']['pictures']))
traced={};trace['renderer']={}
css=[];code=[read(d/'assets/icons.js'),read(here/'media-icons.js')]
for path in sorted((here/'renderer').iterdir(),key=lambda p:('0' if p.stem in ('base','core') else '2' if p.stem=='render' else '1',p.name)):
 body=read(path);fn=path.relative_to(d).as_posix();trace['renderer'][fn]=body
 if path.suffix=='.css':css.append(body);continue
 code.append(body)
 for m in re.finditer(r'(?m)^function (\w+)\s*\(',body):
  if m[1] not in ('ic','reflowPage','focusMark'):
   assert m[1] not in traced
   traced[m[1]]=[fn,body[:m.start()].count('\n')+1]
for s in ['previews/preview.js','previews/review-preview.js','previews/browse-preview.js','previews/live-preview.js','previews/multiview-preview.js','previews/find-preview.js','previews/options-preview.js','previews/vault-preview.js','previews/remote-preview.js','previews/info-preview.js','previews/history-preview.js','previews/account-preview.js','previews/danmaku-preview.js','previews/platforms-preview.js','previews/archives-preview.js','previews/stations-preview.js','previews/locator-preview.js','previews/preferences-preview.js','previews/utilities-preview.js','previews/television-preview.js','previews/shelves-preview.js','previews/tools-preview.js','previews/theater-preview.js','runtime/proof.js','runtime/main.dart','runtime/fixtures.dart','editor/stage.js','editor/state.js','editor/main.js','editor/inspector.js','editor/review.js','editor/io.js','editor/trace.js']:trace['renderer']['studio/'+s]=read(here/s)
data['styles']='\n'.join(css)
data['source']='\n;\n'.join(code)+';\nwindow.drawnBy=new Set();\n'
for name in traced:
 data['source']+=f'{{const render={name};{name}=function(...args){{const result=render.apply(this,args);if(result)window.drawnBy.add("{name}");return result}}}}\n'
trace['functions']=traced

# Hash the exact browser input, including the current client artwork, fonts,
# instrumentation and profiles. Do this before media packing replaces data URIs.
probe=js(dict(styles=data['styles'],code=data['source'],assets=photos,
              inventory=inv,profiles=data['catalog']['profiles'])).encode('utf8')
if args.probe:args.probe.write_bytes(probe)
renderer=hashlib.sha256(probe).hexdigest()
del probe
layout=load('layout-proof') if (here/'layout-proof.json').is_file() else {}
def current_report(report):
 return (report.get('renderer')==renderer and
         report.get('rules')==hashlib.sha256(read(here/'measure.cjs').encode()).hexdigest() and
         report.get('paths')==hashlib.sha256(read(here/'drawn.json').encode()).hexdigest())
if current_report(proof):
 if list(proof['checks'])!=list(e):raise ValueError('Incomplete screenshot evidence')
 for key,row in proof['checks'].items():e[key].update(row)
elif current_report(layout):
 if list(layout['checks'])!=list(e):raise ValueError('Incomplete layout evidence')
 for key,(layers,tested) in layout['checks'].items():
  e[key].update(layers=layers,tested=tested)
 print('Verified browser layout measurements:',len(e),'(no screenshot credit)')
elif local:print('Design changed. Hiding stale geometry results until refreshed.')
else:print('Source edition: letter badges and code index. Use --evidence for the original reference comparison.')
from studio_links import combine
combine(here,trace,inv['plans'],e,data['audit']['pictures'],export=False,local=local)
data['audit']['delivery']=json.loads(read(d/'audit/review-progress.json'))
if not local:
 archives=data['audit']['pictures']
 data['audit']['pictures']={}
 for key,note in trace['verification']['notes'].items():
  base=proof['checks'].get(key,{}) if stamp.exists() else {}
  note['archived']=bool(base.get('sha') and note['revised']==base['sha'] and note['ref']==inv['plans'][key]['ref'] and e[key]['image']==note['reference'] and note['referenceSha']==archives[note['reference']]['sha256'])

 data['audit']['sourceOnly']=True

 data['audit']['summary'][1]='当前为源码工作区。用 --evidence 指向本地 design 目录可载入 Neon 原图和已核验的运行图。'



from client_links import attach
attach(d.parent.resolve(),trace,inv['plans'])
data['runtime']=trace.pop('runtime',{})
if args.previews:
 from studio_links import preview_frames
 data['runtime']['previews']=preview_frames(args.previews,args.output or d/'PureLive-Studio.html',matrix)
tpl=read(here/'editor/screen.html').replace('<!--brand-->',read(here/'brand.svg').replace('width="1024" height="1024"','width="32" height="32"'))
marks={fn.stem:read(fn) for fn in sorted((here/'icons').glob('*.svg'))}
data['iconCutouts']={name:read(here/'cutouts'/f'{name}.svg') for name,src in marks.items() if '#fff' in src}
marks.update(brand=read(here/'brand.svg'),template=read(here/'brand-template.svg'),trayWindows=read(here/'brand-tray.svg'))
tpl=tpl.replace('<!--icon-data-->','<script id="iconData" type="application/json">'+js(marks)+'</script>')
tpl=tpl.replace('<!--styles-->','<style>'+read(here/'editor/icon-library.css')+'\n'+read(here/'editor/studio.css')+'\n'+read(here/'editor/review.css')+'\n'+read(here/'editor/trace.css')+'\n'+read(here/'runtime/proof.css')+'</style>')
# Package the reference sheets once. Load the viewer only on explicit request.
view=here/'translation'
translation=read(view/'index.html').replace('/*client-styles*/',read(view/'clients.css')).replace('/*client-script*/',read(view/'clients.js'))
sheets=json.loads(read(view/'mapping.json'))
assert len(sheets)==6
sheet_images,links,sources=[],[],{}
for item in sheets:
 filename=item['file']
 assert translation.count('./'+filename)==1
 sheet_images.append(asset(view/filename))
 locations=[]
 targets=[]
 for file,anchor in item['refs']:
  path=(d.parent/file).resolve()
  companion_source = path.parent == (d.parent/'apps/companion').resolve() and path.name in {'engine.py','pairing.py','server.py'}
  linux_host = path == (d.parent/'apps/client/linux/runner/my_application.cc').resolve()
  if not path.is_relative_to(d.parent.resolve()) or (not companion_source and not linux_host and path.suffix not in ('.dart','.kt','.swift')):
   raise ValueError('Invalid translation source path')
  source=read(path)
  sources[file]=source
  if source.count(anchor)!=1:raise ValueError(f'Translation anchor missing or ambiguous: {file} {anchor}')
  line=source[:source.index(anchor)].count(chr(10))+1
  targets.append(f'{file}:{line} · {anchor}')
  locations.append([file,line,anchor.strip()])
 links.append(locations)
 item['refs']=targets
data['translation']={'html':translation,'sheets':sheets,'images':sheet_images,
 'links':links,'sources':sources,
 'originals':[read(view/'originals'/f'sheet_0{i}.html') for i in range(1,7)],
 'renderer':{'studio/translation/'+name:read(view/name) for name in ('boards.js','clients.js','clients.css','artboards.js','artboards.css')},
 'spec':read(d.parent/'docs/live-translate/purelive_studio_translate_ui_spec.md')}
# Linked client files already have an exact copy in the shared source viewer.
# Keep the translation references intact without serializing the text twice.
shared_sources=sorted(path for path,body in sources.items() if trace['renderer'].get(path)==body)
data['translation']['sharedSources']=shared_sources
for path in shared_sources: del sources[path]
# Shared samples keep their existing asset keys in project files. Store each
# identical data URL once, then restore aliases when the editor opens.
owners={}
aliases=data['assetAliases']={}
for key,value in list(photos.items()):
 owner=owners.setdefault(value,key)
 if owner!=key:
  aliases[key]=owner
  del photos[key]
# Keep large ASCII data out of the UTF-16 catalog. Positions count ASCII
# characters, so offsets agree between Python and DOM text nodes.
block_size = 512 * 1024
media = {}
media_size = 0
def pack_media(value):
 global media_size
 if not isinstance(value, str) or len(value) < 1024:
  return value
 if not value.isascii() or any(ch in value for ch in ('<', '\r', '\n', '\0')):
  return value
 if value not in media:
  media[value] = [media_size, len(value)]
  media_size += len(value)
 return media[value]

for picture in data['audit']['pictures'].values():
 if 'data' in picture:picture['data']=pack_media(picture['data'])
for unit in data['trace']['files'].values():
 if 'z' in unit:unit['z']=pack_media(unit['z'])
for table in (data['trace']['images'], data['assets']):
 for key,value in table.items():table[key]=pack_media(value)
data['translation']['images']=[pack_media(value) for value in data['translation']['images']]
# Only the editor and its rendering rules need synchronous source lookups.
# Keep each application file independently addressable for the code viewer.
# Store long gzip payloads in the same ASCII blocks as the Neon sources.
for table in (trace['renderer'],sources):
 for path,body in table.items():
  if path.startswith('studio/') or len(body)<1024:continue
  payload=base64.b64encode(gzip.compress(body.encode('utf-8'),compresslevel=6,mtime=0)).decode('ascii')
  if len(payload)+32<len(body):table[path]={'z':pack_media(payload)}
# A playback run documents the actual local composition. Keep it
# separate from device acceptance and from per-board review status.
data['videoRuns']=[]
playback_hosts={
 'android':'Android 模拟器','windows':'Windows','linux':'Linux',
 'macos':'macOS','iphone':'iPhone 模拟器','ipad':'iPad 模拟器',
}
indexes=sorted((here/'runtime').glob('*/index.json'))
if args.local_playback:
 root=args.local_playback.resolve()
 extra=sorted(root.glob('*/index.json'))
 if not extra:raise SystemExit('Expected local playback folders with index.json')
 if any(not p.resolve().is_relative_to(root) or
        p.parent.name.partition('-')[0] not in playback_hosts for p in extra):
  raise ValueError('Invalid local playback folder')
 print('Private playback captures included. Keep this HTML local.')
 indexes.extend(extra)
for index in indexes:
 folder=index.parent
 host=folder.name.partition('-')[0]
 if host not in playback_hosts:continue
 run=json.loads(read(index))
 run['platform']=playback_hosts[host]
 if not run['inputs'] or not run['frames'] or any(
     not (d.parent/path).resolve().is_relative_to(d.parent) for path in run['inputs']):
  raise ValueError('Invalid playback evidence in '+folder.name)
 run['stale']=any(not (d.parent/path).is_file() or
     hashlib.sha256(read(d.parent/path).encode()).hexdigest()!=digest
     for path,digest in run['inputs'].items())
 for key,item in run['frames'].items():
  if not re.fullmatch('[a-z0-9]+',key) or item['board'] not in e:
   raise ValueError('Unknown video sample '+key)
  image=folder/(key+'.png')
  if not image.resolve().is_relative_to(folder.resolve()):raise ValueError('Invalid playback image '+key)
  raw=image.read_bytes()
  if hashlib.sha256(raw).hexdigest()!=item['sha']:
   raise ValueError('Video sample changed: '+key)
  item.update(src=pack_media(asset(image)),os=host,
              w=int.from_bytes(raw[16:20],'big'),h=int.from_bytes(raw[20:24],'big'))
 data['videoRuns'].append(run)
data['mediaBlocks']={'version':1,'width':block_size,'size':media_size}
tpl=tpl.replace('<!--payload-->','<script id="atlasData" type="application/json">'+js(data)+'</script><!--studio-media-->',1)
logic='\n;\n'.join(read(here/p) for p in ['editor/state.js','translation/clients.js','translation/artboards.js','translation/boards.js','editor/icon-library.js','editor/stage.js','editor/inspector.js','editor/io.js','editor/review.js','previews/review-preview.js','previews/browse-preview.js','previews/live-preview.js','previews/multiview-preview.js','previews/find-preview.js','previews/options-preview.js','previews/vault-preview.js','previews/remote-preview.js','previews/info-preview.js','previews/history-preview.js','previews/account-preview.js','previews/danmaku-preview.js','previews/platforms-preview.js','previews/archives-preview.js','previews/stations-preview.js','previews/locator-preview.js','previews/preferences-preview.js','previews/utilities-preview.js','previews/television-preview.js','previews/shelves-preview.js','previews/tools-preview.js','previews/theater-preview.js','runtime/proof.js','previews/preview.js','editor/trace.js','editor/main.js'])
assert '</script' not in logic.lower()
tpl=tpl.replace('<!--logic-->','<script>'+logic+'</script>')
dst=args.output or d/'PureLive-Studio.html'
if args.project:
    if not args.output or dst.resolve()==(d/'PureLive-Studio.html').resolve():
        raise SystemExit('Use --output to create a separate editable HTML file')
    if dst.exists():
        raise SystemExit('Choose a new output file')
    seed=json.loads(args.project.read_text(encoding='utf-8-sig'))
    if seed.get('project',{}).get('format')!='purelive-studio/1':
        raise SystemExit('Unsupported project format')
    seed['project']['project']=str(uuid.uuid4())
    ids=set(data['audit']['catalog'])
    missing=[key for key in seed['project']['canvas'] if not key.startswith(('custom.','site.','kit.','translation.')) and key not in ids]
    if missing:print('Review missing keys:',missing)
    tpl=tpl.replace('<script id="seed" type="application/json">null</script>','<script id="seed" type="application/json">'+js(seed)+'</script>',1)
if dst.suffix.lower()!='.html':
    raise SystemExit('Use .html for the output')
# Never join the entire binary archive into a single Unicode page.
head,tail=tpl.split('<!--studio-media-->',1)
digest=hashlib.sha256()
tmp=None
try:
 with tempfile.NamedTemporaryFile(dir=dst.parent, suffix='.tmp', delete=False) as out:
  tmp=Path(out.name)
  def emit(raw):
   digest.update(raw)
   out.write(raw)
  emit(head.encode())
  emit(b'<div id="atlasMedia" hidden>')
  used=0
  for value in media:
   offset=0
   while offset<len(value):
    if not used:emit(b'<script type="application/octet-stream">')
    size=min(block_size-used,len(value)-offset)
    emit(value[offset:offset+size].encode('ascii'))
    used+=size
    offset+=size
    if used==block_size:
     emit(b'</script>')
     used=0
  if used:emit(b'</script>')
  emit(b'</div>')
  emit(tail.encode())
 tmp.replace(dst)
finally:
 if tmp is not None:tmp.unlink(missing_ok=True)
print(dst.name,dst.stat().st_size,digest.hexdigest())
