"""Publish Studio's editable scene descriptions for both UI implementations."""
import json,sys
from pathlib import Path
studio=Path(__file__).resolve().parent
def publish(name):
 assert name in {'shelves','tools','theater'}
 model=json.loads((studio/(name+'-model.json')).read_text('utf8'))
 if name=='tools':
  data=json.loads((studio/'tools-catalog.json').read_text('utf8'))
  for row in model:
   if row['layout']=='number':
    default,unit,lo,hi=row['note'].split()
    # The invalid-input illustration intentionally starts outside the range.
    choices=row['options'] if row['id']=='detail.transient' else [default,*row['options']]
    if any(int(x)<int(lo) or int(hi) and int(x)>int(hi) for x in choices):
     raise ValueError('Invalid numeric input: '+row['id'])
   if row['layout'] not in ('type','pip','wall','hud','cards','templates','contrast','loaders','motion'):continue
   sliders={x.split('=',1)[0]:int(x.split('=',1)[1]) for x in row['options'] if '=' in x}
   if row['layout']=='type' and set(sliders)!={'大标题','标题','大正文','正文','辅助文字'}:
    raise ValueError('Incomplete typography sample: '+row['id'])
   for label,value in sliders.items():
    bounds=data['sizes'].get(label)
    if not bounds or not bounds[0]<=value<=bounds[1]:
     raise ValueError('Invalid slider: '+row['id']+' '+label)
 atlas={}
 for item in model:
  key=item['id']+'@'+item['stage']
  assert key not in atlas and item['title']
  atlas[key]={k:v for k,v in item.items() if k not in ('id','stage')}
 raw=json.dumps(atlas,separators=(',',':'),ensure_ascii=False).replace('<','\\u003c')
 assert "'''" not in raw
 (studio/'renderer'/(name+'_data.js')).write_bytes(('const '+name+'Atlas63='+raw+';\n').encode())
 path=studio.parents[1]/'native/astra_ui/lib/src'/(name+'_index.dart')
 path.write_bytes(("// Generated from design/studio/"+name+"-model.json\nconst "+name+"Scenes = r'''"+raw+"''';\n").encode())
 if name=='tools':
  data['qr']=json.loads((studio/'television-model.json').read_text('utf8'))['qr']
  data['files']=[v for v in json.loads((studio/'runtime/releases.json').read_text('utf8'))[0]['files']if v['name'].startswith('PureLive-5.8.0-5152-')]
  data['target']={str(row['seq']):row['id'] for row in model}
  raw=json.dumps(data,separators=(',',':'),ensure_ascii=False).replace('<','\\u003c')
  assert chr(39)*3 not in raw
  with (studio/'renderer/tools_data.js').open('ab')as out:out.write(('const toolKit63='+raw+';\n').encode())
  with path.open('ab')as out:out.write(('const toolsCatalog = r'+chr(39)*3+raw+chr(39)*3+';\n').encode())
 if name=='theater':
  data=json.loads((studio/'theater-catalog.json').read_text('utf8'))
  data['target']={str(r['seq']):[r['id'],r['stage']] for r in model}
  raw=json.dumps(data,separators=(',',':'),ensure_ascii=False).replace('<','\\u003c')
  assert chr(39)*3 not in raw
  with (studio/'renderer/theater_data.js').open('ab')as out:out.write(('const playKit63='+raw+';\n').encode())
  with path.open('ab')as out:out.write(('const theaterCatalog = r'+chr(39)*3+raw+chr(39)*3+';\n').encode())
 print(name,len(atlas),'scenes')
if __name__=='__main__':
 for n in sys.argv[1:] or ['shelves']:publish(n)
