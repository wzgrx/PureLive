"""Extend tested coverage for new, isolated components. Invalidate if shared inputs changed."""
from pathlib import Path
from studio_links import component_inputs
import sys,re,json,hashlib
base=Path(__file__).resolve().parent
root=base.parents[1]
def read(p):return json.loads(p.read_text('utf-8-sig'))
def require(ok,msg):
 if not ok:raise ValueError(msg)
def digest(file):return hashlib.sha256((root/file).read_bytes()).hexdigest()
prior,sdk,report,analysis,testfile=sys.argv[1:]
prior=Path(prior).resolve()
old=read(prior/'design/studio/component-checks.json')
con=read(base/'bindings.json')
ver=read(Path(sdk))
require('No issues found' in Path(analysis).read_text('utf8'),'analyzer failed')
require(old['sdk']==ver['frameworkVersion'] and old['dart']==ver['dartSdkVersion'],'toolchain changed')
files=component_inputs(root)
require(set(old['inputs'])==set(component_inputs(prior)), 'previous fingerprint incomplete, run the full suite')
matrix=con['matrix'];barrel='native/astra_ui/lib/purelive_astra_ui.dart'
current=read(root/matrix);prefix=read(prior/matrix)
require(current[:len(prefix)]==prefix and len(current)>len(prefix),'non-additive board update')
export=(root/barrel).read_text('utf8')
before=(prior/barrel).read_text('utf8')
added=export[len(before):].strip().splitlines()
require(export.startswith(before) and added and all(re.fullmatch(r"export 'src/\w+\.dart';",line) for line in added),'changed public API')
for path,h in old['inputs'].items():
 require(path in files and hashlib.sha256((prior/path).read_bytes()).hexdigest()==h,path+' missing or mismatched')
 if path not in (matrix,barrel):require(digest(path)==h,'shared inputs changed: '+path)
allKeys=[r['key']for r in current]
require(len(set(allKeys))==len(allKeys) and set(allKeys[:len(prefix)])==set(old['passed']),'coverage drift')
new=allKeys[len(prefix):]
suite=Path(testfile).name
test='native/astra_ui/test/'+suite
require(test in con['files'] and test not in old['inputs'],'test input is not new')
added_files=set(files)-set(old['inputs'])
allowed={test,*('native/astra_ui/lib/'+line.split("'")[1] for line in added)}
require(added_files==allowed,'unexpected new dependencies, run the full suite')
titles=[];end=None
for line in Path(report).read_text('utf-8-sig').splitlines():
 m=re.match(r'^(?:\d+:)+\d+\s+\+(\d+): (.*)$',line.strip())
 if not m:continue
 count,title=m.groups()
 if title.startswith('loading '):continue
 if title=='All tests passed!':end=int(count);continue
 title=re.sub(r'^.*?[/\\]test[/\\]'+re.escape(suite)+r': ','',title)
 titles.append(title)
behavior=[x for x in titles if x not in new]
require(end==len(titles)==len(new)+len(behavior) and set(new)<=set(titles),'incomplete or duplicate cases')
runs=old.get('runs',[dict(kind='full',cases=len(prefix),tests=old['suite'])])
runs=[*runs,dict(kind='incremental',file=test,keys=new,tests=end,reportSha=hashlib.sha256(Path(report).read_bytes()).hexdigest())]
result=dict(sdk=old['sdk'],dart=old['dart'],inputs={f:digest(f)for f in files},passed=allKeys,testFiles={**old['testFiles'],**{k:test for k in new}},behavior=old['behavior']+behavior,analysis='No issues found',suite=old['suite']+end,runs=runs,scope='incremental',lastRun=end)
(base/'component-checks.json').write_text(json.dumps(result,indent=1,ensure_ascii=False),'utf8')
print(len(new),'new boards and',len(behavior),'new behaviors. Prior results retained for',len(prefix),'unchanged boards.')
