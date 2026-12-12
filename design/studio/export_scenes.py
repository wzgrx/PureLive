"""Publish Studio's editable scene descriptions for both UI implementations."""
import json,sys
from pathlib import Path
studio=Path(__file__).resolve().parent
def publish(name):
 assert name in {'shelves','tools','theater'}
 model=json.loads((studio/(name+'-model.json')).read_text('utf8'))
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
  data=json.loads((studio/'tools-catalog.json').read_text('utf8'))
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
