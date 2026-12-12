"""Read a completed Flutter expanded test report. Run with an unmodified checkout after tests."""
import argparse,hashlib,json,re
from pathlib import Path
base=Path(__file__).resolve().parent
root=base.parents[1]
def load(f):return json.loads(f.read_text('utf-8-sig'))
def digest(f):return hashlib.sha256(f.read_bytes()).hexdigest()
parser=argparse.ArgumentParser()
parser.add_argument('sdk',type=Path)
parser.add_argument('analysis',type=Path)
parser.add_argument('results',type=Path)
args=parser.parse_args()
con=load(base/'bindings.json')
sdk=load(args.sdk)
coverage=load(root/con['matrix'])
assert 'No issues found' in args.analysis.read_text('utf-8-sig')
keys=[v['key']for v in coverage]
assert len(keys)==len(set(keys))
done={};behaviors=[]
for line in args.results.read_text('utf-8-sig').splitlines():
 match=re.search(r'^(?:\d+:)+\d+\s+\+(\d+): (.*)$',line.strip())
 if not match:continue
 n,title=match.groups()
 if title.startswith('loading '):continue
 if title=='All tests passed!':end=int(n);continue
 m=re.search(r'[/\\]test[/\\]([^/\\]+_test\.dart): (.*)$',title)
 if not m:raise ValueError('Expected expanded report with test paths')
 filename,title=m.groups()
 if title in keys:
  assert title not in done
  done[title]='native/astra_ui/test/'+filename
 else:behaviors.append(title)
assert set(done)==set(keys) and end==len(keys)+len(behaviors) and all(file in con['files'] for file in done.values())
results=dict(sdk=sdk['frameworkVersion'],dart=sdk['dartSdkVersion'],inputs={f:digest(root/f)for f in con['files']+['native/astra_ui/pubspec.yaml']},passed=keys,testFiles=done,behavior=behaviors,analysis='No issues found',suite=end)
(base/'component-checks.json').write_text(json.dumps(results,indent=1,ensure_ascii=False),'utf8')
print(len(keys),'boards',len(behaviors),'behaviors',end,'tests')
