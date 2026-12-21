"""Read a completed Flutter JSON or serial expanded test report. Run with an unmodified checkout after tests."""
import argparse,hashlib,json,re
from pathlib import Path
from studio_links import component_inputs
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
done={};behaviors=[];end=None;known=set(keys)
def record(filename,title):
 if title in known:
  assert title not in done
  done[title]='native/astra_ui/test/'+filename
 else:behaviors.append(title)

def read_machine(lines):
 suites={};running={};seen=set();finished=False;count=0
 for line in lines:
  if finished:raise ValueError('More than one report')
  event=json.loads(line)
  # flutter test --machine also emits daemon process notifications.
  # They are not test cases. Reject every other non-reporter envelope.
  if isinstance(event,list):
   if (len(event)==1 and isinstance(event[0],dict) and
       event[0].get('event')=='test.startedProcess' and isinstance(event[0].get('params'),dict)):
    continue
   raise ValueError('Unexpected Flutter daemon notification')
  kind=event['type']
  if kind=='suite':
   suite=event['suite']
   suites[suite['id']]=Path(suite['path'].replace(chr(92),'/')).name
  elif kind=='testStart':
   case=event['test']
   if case['id'] in seen:raise ValueError('Duplicate test ID')
   seen.add(case['id'])
   running[case['id']]=(suites[case['suiteID']],case['name'])
  elif kind=='testDone':
   file,title=running.pop(event['testID'])
   if event['result']!='success' or event['skipped']:raise ValueError(title)
   if not event['hidden']:
    record(file,title)
    count+=1
  elif kind=='error':
   raise ValueError('Test error at ID '+str(event['testID']))
  elif kind=='done':
   finished=event['success'] is True
 if running or not finished:raise ValueError('Missing successful end of suite')
 return count

lines=[line.strip() for line in args.results.read_text('utf-8-sig').splitlines() if line.strip()]
if lines and lines[0].startswith(('{','[')):
 end=read_machine(lines)
else:
 for line in lines:
  match=re.search(r'^(?:\d+:)+\d+\s+\+(\d+): (.*)$',line.strip())
  if not match:continue
  n,title=match.groups()
  if title.startswith('loading '):continue
  if title=='All tests passed!':end=int(n);continue
  m=re.search(r'[/\\]test[/\\]([^/\\]+_test\.dart): (.*)$',title)
  if not m:raise ValueError('Expected expanded report with test paths')
  filename,title=m.groups()
  record(filename,title)
if set(done)!=known or end!=len(keys)+len(behaviors) or not set(done.values())<=set(con['files']):
 raise ValueError('Incomplete board coverage or unknown test files')
results=dict(sdk=sdk['frameworkVersion'],dart=sdk['dartSdkVersion'],inputs={f:digest(root/f)for f in component_inputs(root)},passed=keys,testFiles={k:done[k] for k in keys},behavior=sorted(behaviors),analysis='No issues found',suite=end,
             runs=[dict(kind='full',cases=len(keys),tests=end,reportSha=digest(args.results))],scope='full',lastRun=end)
(base/'component-checks.json').write_text(json.dumps(results,indent=1,ensure_ascii=False),'utf8')
print(len(keys),'boards',len(behaviors),'behaviors',end,'tests')
