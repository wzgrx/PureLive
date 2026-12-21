"""Verify independent browser captures and write source/measurement links for Studio."""
from pathlib import Path
import json,sys,csv,hashlib,collections,struct
here=Path(__file__).resolve().parent
d=here.parent
if not __debug__:raise SystemExit('Run evidence validation with assertions enabled.')
where=Path(sys.argv[1]).resolve()
layout_only=sys.argv[2:]==['--layout']
if sys.argv[2:] and not layout_only:raise SystemExit('Expected checks.py directory [--layout]')
renderer=(where/'renderer.sha256').read_text('ascii').strip()
if len(renderer)!=64 or not all(c in '0123456789abcdef' for c in renderer):
 raise ValueError('Missing browser input digest')
def load(path):return json.loads(path.read_text('utf-8'))
def save(path,content):path.write_text(json.dumps(content,ensure_ascii=False,separators=(',',':')),'utf8')
def dimensions(b):
 assert b[:2]==b'\xff\xd8' and b[-2:]==b'\xff\xd9'
 i=2
 while i<len(b):
  if b[i] != 255:raise ValueError('Malformed JPEG')
  code=b[i+1]
  if code in (192,193,194):
   h,w=struct.unpack('>HH',b[i+5:i+9]);return w,h
  i+=2+int.from_bytes(b[i+2:i+4],'big')
 raise ValueError('Missing frame header')
plans=load(here/'blueprints.json');study=load(here/'reviews.json')
a=load(where/'results.json')
issues=load(where/'issues.json')
assert a and len(a)==len(plans)==len(study)
assert [i['key']for i in a]==list(plans)==list(study)
assert set(x['id']for x in a)==set(p['id']for p in plans.values())
assert not issues['errors'] and not issues['issues']
assert len(set(x['file']for x in a))==len(a)
same=collections.defaultdict(list)
for n,x in enumerate(a,1):
 k=x['key'];p=plans[k]
 assert x['no']==n==p['no'] and x['layers']>1 and x['visible']>0 and x['drawn']
 assert not any(x[t]for t in ['tags','fore','compact','missing']),(k,'flags')
 assert x['id']==p['id'] and x['profile']==k.split('--')[1] and x['stage']==p['stage'],k
 assert x['metrics']==[p['w'],p['h']] and x['tested']>=0,k
 if layout_only:continue
 image=(where/x['file']).resolve()
 assert image.is_relative_to(where)
 blob=image.read_bytes()
 assert tuple(x['metrics'])==(p['w'],p['h'])==dimensions(blob),k
 assert x['sha']==hashlib.sha256(blob).hexdigest(),k
 same[x['sha']].append(n)
# Measurements and JPEG evidence have different lifetimes. Never assign
# current source hashes to previously captured pictures or to visual reviews.
paths={v['key']:v['drawn'] for v in a}
meta=dict(renderer=renderer,rules=(where/'rules.sha256').read_text('ascii').strip(),
          paths=hashlib.sha256(json.dumps(paths,ensure_ascii=False,separators=(',',':')).encode()).hexdigest())
if meta['rules']!=hashlib.sha256((here/'measure.cjs').read_text('utf8').encode()).hexdigest():
 raise ValueError('Measurement rules have changed')
if layout_only:
 checks={x['key']:[x['layers']+1,x['tested']] for x in a}
 save(here/'drawn.json',paths)
 save(here/'layout-proof.json',dict(**meta,checks=checks))
 print('Layout only:',len(checks),'boards,',sum(v[1] for v in checks.values()),'solid text checks')
 sys.exit()
checks={}
with (d/'coverage.csv').open('w',encoding='utf-8-sig',newline='')as f:
 out=csv.writer(f);out.writerow(['编号','画布','标题','设备','宽度','高度','界面状态','设计任务','布局与操作','复核要点','参照','证据类型','原版文件','行','方法或类型','绘制路径','图层数','本次截图哈希','画面一致的其他编号','Studio'])
 for x in a:
  k=x['key'];p=plans[k];e=study[k];equals=[n for n in same[x['sha']]if n!=x['no']]
  checks[k]=dict(layers=x['layers']+1,tested=x['tested'],sha=x['sha'],shared=equals)
  out.writerow([x['no'],k,e['title'],x['profile'],p['w'],p['h'],p['stage'],e['reason'],e['action'],e['check'],e['image'],e['match'],p['source'],p['line'],p['method'],' › '.join(reversed(x['drawn'])),x['layers']+1,x['sha'],' '.join(map(str,equals)),'PureLive-Studio.html?review=1#'+k])
summary=dict(boards=len(a),entries=len({x['id']for x in a}),distinctCaptures=len(same),sharedGroups=sum(1 for v in same.values()if len(v)>1),extraIdentical=len(a)-len(same),profiles=len({x['profile']for x in a}),sources=len({x['id']for x in a if x['id'].startswith('site.')}),needsHost=sum(1 for q in plans.values()if q['needSystem']),dimensions=dict(collections.Counter(x['profile']for x in a)),checks=dict(viewports=len(a),verifiedImages=len(a),checkedSolidText=sum(x['tested']for x in a),flags=0))
save(here/'drawn.json',paths)
save(here/'render-proof.json',dict(**meta,checks=checks))
(d/'audit').mkdir(exist_ok=True)
save(d/'audit'/'rendered.json',summary)
print(summary)
