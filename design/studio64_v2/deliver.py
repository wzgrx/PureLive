"""Assemble reviewed batches. No candidate can overwrite failed rows without a later good run."""
import argparse,csv,json,hashlib,shutil,struct,os,re,subprocess,sys
from collections import defaultdict,Counter
from pathlib import Path
from batch import _safe_name
from prepare import here,root
def sha(data):return hashlib.sha256(data).hexdigest()
def merge(srcs,out):
    boards=json.loads((here/'assets/catalog.json').read_text('utf-8-sig'))
    index={_safe_name(row[0]):row for row in boards['boards']}
    lock=(here/'inventory.sha256').read_text().strip()
    if len(index) != 10139 or len(boards['boards']) != len(index):
        raise ValueError('Expected 10139 unique catalog keys')
    if sha('\n'.join(sorted(index)).encode()) != lock:
        raise ValueError('Catalog does not match inventory.sha256')
    latest={}
    merged_issues={}
    for n,src in enumerate(srcs):
        issues = {}
        report = src/'issues.json'
        if report.is_file():
            issues = json.loads(report.read_text('utf-8-sig'))
            if not isinstance(issues, dict):
                raise ValueError(f'Invalid batch issues in {report}')
            if '__suite__' in issues:
                raise ValueError(f'Suite failure recorded in {report}: {issues["__suite__"]}')
        digest = src/'catalog.sha256'
        if not digest.is_file() or digest.read_text().strip() != lock:
            raise ValueError(f'Missing or mismatched catalog.sha256 in {src}')
        observed=set()
        walk_verified = set()
        visits_path = src / 'walk' / 'visits.json'
        if visits_path.is_file():
            visits_data = json.loads(visits_path.read_text('utf-8-sig'))
            if isinstance(visits_data, dict):
                walk_verified = {
                    vk for vk, vv in visits_data.items()
                    if isinstance(vv, dict) and vv.get('steps') and vk not in issues
                }
        for run in sorted(src.glob('run-*.jsonl')):
            for line in run.read_text('utf8').splitlines():
                rec=json.loads(line);k=rec['key']
                if k not in index or k in observed:raise ValueError(('unexpected or duplicate',k))
                observed.add(k);latest[k]=(src,rec)
                if not rec.get('issues') and k not in issues and k in merged_issues:
                    remaining = [
                        e for e in merged_issues[k]
                        if e in ('missing or failed interaction path', 'missing action image')
                        and k not in walk_verified
                    ]
                    if remaining:
                        merged_issues[k] = remaining
                    else:
                        merged_issues.pop(k, None)
        for vk in walk_verified:
            if vk in merged_issues:
                remaining = [
                    e for e in merged_issues[vk]
                    if e not in ('missing or failed interaction path', 'missing action image')
                ]
                if remaining:
                    merged_issues[vk] = remaining
                else:
                    merged_issues.pop(vk, None)
        for k, errs in issues.items():
            if errs:
                merged_issues[k] = list(errs)
        if n == 0 and set(index) != observed:
            raise ValueError(f'Incomplete first pass in {src}')
        print(src.name,len(observed))
    bad={k:r['issues'] for k,(_,r) in latest.items() if r['issues']}
    for k, errs in merged_issues.items():
        bad.setdefault(k, errs)
    if bad:raise ValueError((len(bad),'unresolved',list(bad.items())[:1]))
    dst=out/'frames';dst.mkdir(exist_ok=True,parents=True)
    records=[];groups=defaultdict(list)
    for k,row in index.items():
        src,_=latest[k]
        png=src/'frames'/(k+'.png')
        data=png.read_bytes()
        if not data.startswith(b'\x89PNG\r\n\x1a\n') or data[-8:-4]!=b'IEND':raise ValueError(k)
        w,h=struct.unpack('>II',data[16:24])
        if abs(w-row[1]*.35)>1 or abs(h-row[2]*.35)>1:raise ValueError((k,w,h))
        target=dst/png.name
        digest=sha(data)
        need_write = (
            not target.is_file()
            or target.stat().st_nlink > 1
            or sha(target.read_bytes()) != digest
        )
        if need_write:
            tmp = dst / f'.{png.name}.{os.getpid()}.tmp'
            tmp.write_bytes(data)
            os.replace(tmp, target)
        groups[digest].append(k)
        records.append([k,boards['entries'][k.split('--')[0]]['title'],row[4],row[5],row[1],row[2],w,h,digest,src.name])
    if {x.stem for x in dst.glob('*.png')}!=set(index):raise ValueError('unexpected thumbnails')
    with (out/'boards.csv').open('w',encoding='utf-8-sig',newline='') as f:
        sheet=csv.writer(f);sheet.writerow(['画布键','名称','场景类别','状态','逻辑宽','逻辑高','缩略宽','缩略高','图像摘要','渲染批次','相同图数量','审阅状态'])
        for row in records:sheet.writerow([*row,len(groups[row[-2]]),'未人工签收'])
    twins=[v for v in groups.values() if len(v)>1]
    (out/'pixel-groups.json').write_text(json.dumps(twins,ensure_ascii=False,indent=2),encoding='utf8')
    print('rendered',len(records),'distinct PNGs',len(groups),'shared groups',len(twins),'items sharing',sum(map(len,twins)))
def web(out):
    www=here/'build/web'
    if not (www/'main.dart.js').is_file():
        raise ValueError(f'Missing main.dart.js in {www}')
    shutil.copytree(www,out/'web',dirs_exist_ok=True,ignore=shutil.ignore_patterns('*.map','.last_build_id'))
    for name in ('serve.py', 'Start.cmd', 'inventory.sha256'):
        shutil.copyfile(here/name, out/name)
    review = here/'review'
    queue=out/'web/native'
    if (review/'queue.html').is_file():
        queue.mkdir(exist_ok=True)
        shutil.copyfile(review/'queue.html', queue/'queue.html')
    flow = review/'flow.py'
    if (flow.is_file() and (out/'区域入口验证.csv').is_file()
            and all((queue/name).is_file() for name in ('frames.json','captures.json','visits.json'))):
        subprocess.run([sys.executable,'-B','-X','utf8',str(flow),str(out)],check=True)
    for name in ('ZONES.md', 'SURFACES.md'):
        source = here.parent/'blueprint64'/name
        if source.is_file():
            shutil.copyfile(source, out/name)
    if (review/'WORKFLOW.md').is_file():
        doc = (review/'WORKFLOW.md').read_text('utf8').replace('../../blueprint64/', '')
        doc = re.sub(r'在 design/\S+ 下使用', f'在 {here.relative_to(root).as_posix()} 下使用', doc)
        (out/'WORKFLOW.md').write_text(doc, encoding='utf8')
    if (here/'README.md').is_file():
        doc = (here/'README.md').read_text('utf8').replace('../blueprint64/', '').replace('review/WORKFLOW.md', 'WORKFLOW.md')
        (out/'README.md').write_text(doc, encoding='utf8')
    fingerprint={p.relative_to(root).as_posix():sha(p.read_bytes()) for base in [here/'lib',root/'native/astra_ui/lib']for p in base.rglob('*.dart')}
    fingerprint['design/studio64_v2/assets/catalog.json']=sha((here/'assets/catalog.json').read_bytes())
    (out/'sources.json').write_text(json.dumps(fingerprint,indent=2),encoding='utf8')
if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('output',type=Path)
    ap.add_argument('batches',type=Path,nargs='*')
    args=ap.parse_args()
    args.output.mkdir(exist_ok=True,parents=True)
    if args.batches:merge(args.batches,args.output)
    web(args.output)
