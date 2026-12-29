"""Local Studio work queue. Tasks are immutable catalog positions, not completion flags."""
import argparse
from contextlib import contextmanager
from functools import wraps
import errno
import os
import time
import csv
from collections import Counter, defaultdict
import json
from pathlib import Path
import shutil
import subprocess
import sys
from datetime import datetime, timezone

from native_frames import STUDIO, HERE, catalog, sha, write_json, checked
from attach_visits import LABELS
from baselines import REFERENCES, signatures

CAPACITY = 48

@contextmanager
def studio_writer(out):
    """Allow concurrent renders, but serialize all read/modify/write handoffs."""
    root = out / 'review-batches'
    root.mkdir(exist_ok=True, parents=True)
    with (root / '.index.lock').open('a+b') as handle:
        if os.name == 'nt':
            import msvcrt
            while True:
                handle.seek(0)
                try:
                    msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
                    break
                except OSError as exc:
                    if exc.errno not in (errno.EAGAIN, errno.EACCES, errno.EDEADLK):
                        raise
                    time.sleep(.25)
        else:
            import fcntl
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
        yield

def single_writer(fn):
    @wraps(fn)
    def serialized(out, target, data, **kw):
        with studio_writer(out):
            current = plan(out)
            require(current['inventory'] == data['inventory'], 'Catalog changed during handoff')
            return fn(out, target, current, **kw)
    return serialized

def read(path):
    return json.loads(path.read_text('utf8'))

def require(condition, message):
    if not condition:
        raise ValueError(message)

def packets(boards, entries, capacity=CAPACITY):
    """Keep a route and its breakpoints together, even if not adjacent in boards.csv."""
    groups = defaultdict(lambda: defaultdict(list))
    for index, board in enumerate(boards, 1):
        scene = board[0].partition('--')[0]
        groups[entries[scene]['group']][scene].append(index)
    serial = 0
    for group in groups.values():
        pending = []
        for ids in group.values():
            for start in range(0, len(ids), capacity):
                chunk = ids[start:start+capacity]
                if pending and len(pending) + len(chunk) > capacity:
                    serial += 1
                    yield f'B{serial:03}', pending
                    pending = []
                pending.extend(chunk)
        if pending:
            serial += 1
            yield f'B{serial:03}', pending

def task_state(key, digest, originals, comparisons, old, trace):
    reviewed = originals.get(key) == digest
    a,b,c = signatures(old)
    paired = bool(reviewed and a and b and c and comparisons.get(key)==(digest,a,b,c))
    count = len(trace.get('pictures', [])) if trace.get('base') == digest else 0
    stage = ('复看改图' if key in originals else '查看原图') if not reviewed else (
        '验证操作' if not count else '补旧图' if not (a and b and c) else
        '四版核对' if not paired else '三项齐备')
    return dict(reviewed=reviewed, paired=paired, journey=bool(count),
                old58=bool(a), old60=bool(b), old63=bool(c), actions=count, stage=stage)

def plan(out):
    root = out/'web/native'
    boards, lock = catalog()
    info = read(STUDIO/'assets/catalog.json')
    entries = info['entries']
    base = read(root/'frames.json')
    old = read(root/'captures.json')
    visits = read(root/'visits.json')
    with (out/'区域入口验证.csv').open(encoding='utf-8-sig',newline='') as stream:
        sources = {r[1]:r[4] for r in list(csv.reader(stream))[1:]}
    originals, comparisons = {}, {}
    for line in (HERE/'native.tsv').read_text('utf8').splitlines():
        i,k,h,note = line.split('\t')
        require(boards[int(i)-1][0]==k and note.strip() and k not in originals,k)
        originals[k] = h
    for line in (HERE/'compared64.tsv').read_text('utf8').splitlines():
        k,h,a,b,c = line.split('\t')
        require(k not in comparisons,k)
        comparisons[k] = h,a,b,c
    items = []
    for packet, ids in packets(boards,entries):
        for i in ids:
            key,w,h,*_ = boards[i-1]
            entry = entries[key.partition('--')[0]]
            require(base[key][:2]==[w,h],key)
            items.append(dict(id=i,key=key,batch=packet,title=entry['title'],
                group=info['groups'].get(entry['group'],entry['group']),
                source=sources[key], **task_state(key,base[key][2],originals,comparisons,
                old.get(key,[]),visits.get(key,{}))))
    items.sort(key=lambda row:row['id'])
    require([r['id'] for r in items]==list(range(1,len(boards)+1)),'missing or repeated task')
    require(len({r['key'] for r in items})==len(boards),'duplicate key')
    summary = dict(total=len(items),packets=len(set(r['batch'] for r in items)),
        reviewed=sum(r['reviewed'] for r in items),paired=sum(r['paired'] for r in items),
        journeys=sum(r['journey'] for r in items),intersection=sum(r['paired'] and r['journey'] for r in items),
        missing58=sum(not r['old58'] for r in items),missing63=sum(not r['old63'] for r in items),missing60=sum(not r['old60'] for r in items),
        stages=dict(Counter(r['stage'] for r in items)))
    return dict(inventory=lock,summary=summary,items=items)

def export(out, data):
    home = out/'review-batches'
    root = out/'web/native'
    home.mkdir(exist_ok=True)
    index = home/'inventory.json'
    # The sorted key digest does not protect numbering when boards are reordered.
    ids = {r['key']:[r['id'],r['batch']] for r in data['items']}
    if index.exists():
        previous = read(index)
        require(all(ids.get(k)==v for k,v in previous.items()),
                'Catalog order or packet membership changed. Migrate the index explicitly.')
    write_json(index, ids)
    by_batch = defaultdict(list)
    for row in data['items']:
        by_batch[row['batch']].append(row)
    with (home/'批次.csv').open('w',encoding='utf-8-sig',newline='') as stream:
        writer=csv.writer(stream)
        writer.writerow(['任务包','模块','画布数','原图待审','操作待验','对照待补','编号'])
        for name,rows in by_batch.items():
            writer.writerow([name,rows[0]['group'],len(rows),
                *[sum(not r[field] for r in rows) for field in ['reviewed','journey','paired']],
                ' '.join(str(r['id']) for r in rows)])
    for lane, predicate in [
        ('visual',lambda r:not r['reviewed']),
        ('actions',lambda r:not r['journey']),
        ('capture58',lambda r:not r['old58']),
        ('capture63',lambda r:not r['old63']),
        ('capture60',lambda r:not r['old60']),
        ('compare',lambda r:r['reviewed'] and r['old58'] and r['old60'] and r['old63'] and not r['paired']),
    ]:
        keys = [r['key'] for r in data['items'] if predicate(r)]
        (home/(lane+'.keys')).write_text(''.join(k+'\n' for k in keys),'utf8')
    write_json(root/'queue.json',data)
    if (HERE/'queue.html').exists():
        shutil.copyfile(HERE/'queue.html',root/'queue.html')
    print(json.dumps(data['summary'],ensure_ascii=False))

def select(data, batches, routes, force):
    available={r['batch'] for r in data['items']}
    require(set(batches)<=available,'Unknown packet')
    legal={r['key'].partition('--')[0] for r in data['items']}
    require(set(routes)<=legal,'Unknown route')
    rows=[r for r in data['items'] if (r['batch'] in batches or
          r['key'].partition('--')[0] in routes) and (force or not r['journey'])]
    require(rows,'No pending action in selection')
    return rows

def inspect_run(folder, rows, lock, *, save=True):
    # No visual sign-off here. Every accepted step has its own full-size image.
    require((folder/'catalog.sha256').read_text().strip()==lock,'Wrong catalog')
    events = [json.loads(s) for f in folder.glob('run-*.jsonl') for s in f.read_text('utf8').splitlines()]
    by_key={x['key']:x for x in events}
    visits=read(folder/'walk/visits.json')
    keys={r['key'] for r in rows}
    require(len(events)==len(keys) and keys==set(by_key)==set(visits),'Incomplete handoff')
    require(not read(folder/'issues.json'),'Failed rows, see retry.keys')
    result=[]
    dimensions={b[0]:tuple(b[1:3]) for b in catalog()[0]}
    for row in rows:
        k=row['key']
        steps=visits[k]['steps']
        require(not by_key[k]['issues'] and steps and not any(s.startswith('ERROR') for s in steps),k)
        raw=(folder/'frames'/(k+'.png')).read_bytes()
        require(checked(raw)==dimensions[k],k)
        pictures={}
        for step in steps:
            if step in ('tap-card','route.Areas'):
                continue
            require(step in LABELS or step.startswith(('region-','fit-')),step)
            image=(folder/'walk'/k/(step+'.png')).read_bytes()
            require(checked(image)==dimensions[k],k+'/'+step)
            pictures[step]=sha(image)
        require(pictures,k)
        result.append(dict(id=row['id'],batch=row['batch'],key=k,sha=sha(raw),actions=pictures))
    if save:
        write_json(folder/'handoff.json',dict(inventory=lock,stage='awaiting_review',items=result))
    return result

def packet_name(names):
    ordered=sorted(names)
    if len(ordered)==1:
        return ordered[0]
    numbers=[int(x[1:]) for x in ordered]
    if numbers==list(range(numbers[0],numbers[-1]+1)):
        return ordered[0]+'-'+ordered[-1]
    return '+'.join(ordered)


def require_handoff(saved,requested):
    sequence=[row['key'] for row in saved]
    require(len(requested)==len(set(requested))==len(sequence) and
            set(sequence)==set(requested),'Incomplete or duplicate handoff')
    return sequence


def apply_drawings(out,attempt,keys):
    # The queue is keyed by global ID, even when render jobs are grouped by module.
    # Validate the complete thumbnail set before touching the existing gallery.
    from native_frames import publish
    dest=out/'boards.csv'
    with dest.open(encoding='utf-8-sig', newline='') as f:
        table=list(csv.reader(f))
    registry={r[0]:r for r in table[1:]}
    previews={p.stem:p for p in (attempt/'thumb/frames').glob('*.png')}
    require(set(previews)==set(keys) and set(keys)<=registry.keys(),'Missing thumbnails')
    for key,path in previews.items():
        row=registry[key]
        raw=path.read_bytes()
        w,h=checked(raw)
        require(abs(w-int(row[4])*.35)<=1 and abs(h-int(row[5])*.35)<=1,key)
        row[6:10]=[str(w),str(h),sha(raw),attempt.name]
    publish(out,[attempt],refresh=False)
    for key,path in previews.items():
        target=out/'frames'/path.name
        tmp=target.with_suffix('.writing')
        shutil.copyfile(path,tmp)
        require(sha(tmp.read_bytes())==registry[key][8],key)
        tmp.replace(target)
    groups=defaultdict(list)
    for row in table[1:]:
        groups[row[8]].append(row[0])
    for row in table[1:]:
        row[10]=len(groups[row[8]])
    tmp=dest.with_suffix('.writing')
    with tmp.open('w',encoding='utf-8-sig',newline='') as f:
        csv.writer(f).writerows(table)
    tmp.replace(dest)
    write_json(out/'pixel-groups.json',[v for v in groups.values() if len(v)>1])


def run(out, data, rows, *, handover=False):
    # Each attempt is immutable and leaves a restart point even on interruption.
    folder=out/'review-batches'/datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%f')
    folder.mkdir(parents=True)
    jobs=defaultdict(list)
    for row in rows:
        jobs[row['batch']].append(row['key'])
    # Coalesce consecutive packet slices. Their original IDs stay in the handoff.
    chunks=[]
    for batch,keys in sorted(jobs.items()):
        if not chunks or len(chunks[-1][1])+len(keys)>160:
            chunks.append(([],[]))
        chunks[-1][0].append(batch)
        chunks[-1][1].extend(keys)
    for names,keys in chunks:
        name=packet_name(names)
        file=folder/(name+'.keys')
        file.write_text(''.join(k+'\n' for k in keys),'utf8')
    failures=[]
    print(folder,flush=True)
    for file in sorted(folder.glob('*.keys')):
        dest=file.with_suffix('')
        block={k for k in file.read_text('utf8').splitlines()}
        if handover:
            # A mobile and desktop plate can each produce dozens of states.
            require(shutil.disk_usage(folder).free>=8*1024**3,'Resume after freeing space')
            write_json(folder/'active.json',dict(packet=file.name,status='running',count=len(block)))
        args=[sys.executable,'-B','-X','utf8','batch.py',str(dest),'--review','-j','2','--keys',str(file)]
        with file.with_suffix('.log').open('w',encoding='utf8') as log:
            status=subprocess.run(args,cwd=STUDIO,stdout=log,stderr=subprocess.STDOUT).returncode
        try:
            require(status==0,'Flutter failed')
            inspect_run(dest,[r for r in rows if r['key'] in block],data['inventory'])
            if handover:
                collect(out,folder,plan(out),replace_render=True,only=file.name)
                write_json(folder/'active.json',dict(packet=file.name,status='awaiting_review',count=len(block)))
        except (ValueError,OSError,KeyError) as error:
            failures.append(dict(packet=file.name,error=str(error)))
        write_json(folder/'failures.json',failures)
        if handover and failures:
            write_json(folder/'active.json',dict(packet=file.name,status='failed',count=len(block)))
            break
    if failures:
        raise SystemExit(1)


@single_writer
def collect(out, folder, data, *, replace_render=False, only=None):
    """One writer joins successful packets, never marks designs as reviewed."""
    from attach_visits import attach
    from native_frames import report
    root = out/'web/native'
    frames = read(root/'frames.json')
    merged, pending, changed = [], [], []
    lookup={row['key']:row for row in data['items']}
    for file in sorted(folder.glob('*.keys')):
        if only and only!=file.name: continue
        attempt=file.with_suffix('')
        receipt=attempt/'handoff.json'
        if not receipt.exists():
            pending.append(file.name)
            continue
        requested=file.read_text('utf8').splitlines()
        saved=read(receipt)
        require(saved['inventory']==data['inventory'],file.name)
        requested=require_handoff(saved['items'],requested)
        require(not set(merged).intersection(requested),'Duplicate task in handoff')
        for row in saved['items']:
            k=row['key']
            require(lookup[k]['id']==row['id'] and lookup[k]['batch']==row['batch'],k)
        # Revalidate before committing; a reviewer may have edited an asset meanwhile.
        fresh = inspect_run(attempt,[lookup[k] for k in requested],data['inventory'],save=False)
        require(fresh==saved['items'],'Review artifacts changed after handoff')
        stale=[x['key'] for x in fresh if frames[x['key']][2]!=x['sha']]
        if replace_render:
            apply_drawings(out,attempt,requested)
        elif stale:
            changed.extend(stale)
            pending.append(file.name)
            continue
        attach(out,attempt,attempt/'walk',refresh=False)
        merged.extend(requested)
    require(merged or pending,'No handoffs in folder')
    receipt_name=Path(only).stem+'.receipt.json' if only else 'receipt.json'
    write_json(folder/receipt_name,dict(attached=merged,waiting=pending,changed=changed))
    if merged:
        report(out)
        shutil.copyfile(out/'原尺寸逐图记录.csv',out/'web/原尺寸逐图记录.csv')
    print(f'Attached {len(merged)} action paths, waiting {len(pending)} packets, {len(changed)} changed originals')
    export(out,plan(out))
    if pending:
        raise SystemExit(1)


@single_writer
def accept_notes(out, files, data):
    """The only entry point for explicit per-image observations. Run as the sole writer."""
    from native_frames import report
    root=out/'web/native'
    originals=read(root/'frames.json')
    legacy=read(root/'captures.json')
    rows={row['id']:row for row in data['items']}
    native=HERE/'native.tsv'
    paired=HERE/'compared64.tsv'
    notes={int(s.partition('\t')[0]):s for s in native.read_text('utf8').splitlines()}
    pairs={s.partition('\t')[0]:s for s in paired.read_text('utf8').splitlines()}
    seen=set()
    for file in files:
        for line in file.read_text('utf-8-sig').splitlines():
            entry=json.loads(line)
            i,k=entry['index'],entry['key']
            require(type(i) is int and i not in seen and rows[i]['key']==k,k)
            seen.add(i)
            comment=entry['note'].strip()
            require(comment and '\t' not in comment and len(comment.splitlines())==1,k)
            digest=entry['sha']
            require(sha((root/(k+'.png')).read_bytes())==originals[k][2]==digest,k)
            require(type(entry['paired']) is bool,k)
            if entry['paired']:
                images=tuple(entry['sha'+code] for code in REFERENCES)
                require(all(images) and signatures(legacy.get(k,[]))==images,k)
                for code,digest_old in zip(REFERENCES,images):
                    require(sha((root/'old'/code/(k+'.png')).read_bytes())==digest_old,k)
                pairs[k]='\t'.join([k,digest,*images])
            elif k in pairs:
                require(not rows[i]['paired'],'Would downgrade a verified comparison: '+k)
                del pairs[k]
            notes[i]='\t'.join((str(i),k,digest,comment))
    require(seen,'Empty review')
    for file,lines in [(native,[notes[i] for i in sorted(notes)]),(paired,list(pairs.values()))]:
        tmp=file.with_suffix('.writing')
        tmp.write_text(''.join(line+'\n' for line in lines),encoding='utf8',newline='\n')
        tmp.replace(file)
    report(out)
    shutil.copyfile(out/'原尺寸逐图记录.csv',out/'web/原尺寸逐图记录.csv')
    export(out,plan(out))

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('output',type=Path)
    parser.add_argument('--batch',nargs='+',default=[])
    parser.add_argument('--routes',nargs='+',default=[])
    parser.add_argument('--force',action='store_true')
    parser.add_argument('--handover',action='store_true',
                        help='Adopt each validated subset and pass it to visual review before the next render')
    parser.add_argument('--span',nargs=2,type=int,metavar=('FIRST','LAST'),
                        help='Inclusive numbered batch range, including nonadjacent breakpoints')
    parser.add_argument('--run',action='store_true')
    parser.add_argument('--check',type=Path)
    parser.add_argument('--collect',type=Path,help='Attach checked paths only if the original still matches')
    parser.add_argument('--replace-render',action='store_true',help='Adopt validated native renders and thumbnails while collecting. Changed images require fresh visual review.')
    parser.add_argument('--notes',nargs='+',type=Path,help='Validated per-image JSONL from visual reviewers')
    args=parser.parse_args()
    if sum(bool(x) for x in [args.notes,args.check,args.run,args.collect])>1:
        parser.error('Choose a single queue operation')
    if args.span:
        first,last=args.span
        if first<1 or first>last or last>999:
            parser.error('Invalid packet interval')
        args.batch.extend(f'B{n:03}' for n in range(first,last+1))
    if args.handover and (not args.run or not (args.batch or args.routes)):
        parser.error('--handover requires --run and an explicit packet selection')
    if args.replace_render and not args.collect:
        parser.error('--replace-render needs --collect')
    out=args.output.resolve()
    data=plan(out)
    if args.notes:
        accept_notes(out,args.notes,data)
        return
    if args.collect:
        collect(out,args.collect.resolve(),data,replace_render=args.replace_render)
        return
    with studio_writer(out):
        data=plan(out)
        export(out,data)
    if args.run or args.check:
        rows=select(data,args.batch,args.routes,args.force)
        if args.check:
            inspect_run(args.check.resolve(),rows,data['inventory'])
        else:
            run(out,data,rows,handover=args.handover)
if __name__=='__main__':
    main()
