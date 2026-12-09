"""Owned-CI normal-package drag caller. Import performs no operations.

Compile the two reviewed Swift tools in a prior CI preparation step. This
caller does not dispatch/rerun, request permission, change TCC, or move/resize
windows programmatically. Current S3 is explicitly refused.
"""
from pathlib import Path,PurePosixPath
import argparse,hashlib,json,os,plistlib,re,secrets,shutil,stat,subprocess,time,zipfile

OLD_SOURCE='0b10750da428629f5989ab852fcc79fbf13369d3'
OLD_RUN=47270758950
TITLE_SHA='3be73c7e162263839331717c788f9a78aa1fe261d005d845a6ab82dc82041e71'
def need(value,code):
    if not value:raise RuntimeError(code)
def sha(path,deadline=None):
    h=hashlib.sha256()
    with Path(path).open('rb')as f:
        for block in iter(lambda:f.read(1024*1024),b''):
            if deadline is not None:need(time.monotonic()<deadline,'postcheck-budget-exhausted')
            h.update(block)
    return h.hexdigest()
def load(path):return json.loads(Path(path).read_text())
def save(path,value):
    with Path(path).open('x')as f:f.write(json.dumps(value,allow_nan=False,indent=2)+'\n')
def run(args,timeout=15):return subprocess.run(list(map(str,args)),capture_output=True,timeout=timeout)
def api(repo,path):
    r=run(['gh','api',f'repos/{repo}/{path}']);need(r.returncode==0,'producer-metadata-read-failed');return json.loads(r.stdout)
def inventory(bundle,deadline=None):
    rows=[]
    for p in sorted(bundle.rglob('*')):
        if deadline is not None:need(time.monotonic()<deadline,'postcheck-budget-exhausted')
        rel=p.relative_to(bundle).as_posix()
        if p.is_symlink():
            need(p.resolve().is_relative_to(bundle.resolve()),'bundle-link-escape');rows.append([rel,'link',os.readlink(p)])
        elif p.is_file():rows.append([rel,'file',sha(p,deadline)])
    return hashlib.sha256(json.dumps(rows,separators=(',',':')).encode()).hexdigest()
def safe_zip(archive):
    with zipfile.ZipFile(archive)as z:
        entries=z.infolist();need(len(entries)<=50000 and sum(x.file_size for x in entries)<=4*1024**3,'zip-bounds')
        seen=set()
        for item in entries:
            name=item.filename;key=name.rstrip('/').casefold()
            need(not name.startswith('/')and '\\'not in name and ':'not in name and '..'not in PurePosixPath(name).parts and key not in seen,'zip-member-unsafe');seen.add(key)
            if stat.S_ISLNK(item.external_attr>>16):
                target=z.read(item).decode();need(not target.startswith('/')and '\\'not in target and ':'not in target,'zip-link-unsafe')
                parts=[]
                for part in (PurePosixPath(name).parent/PurePosixPath(target)).parts:
                    if part=='..':
                        need(bool(parts),'zip-link-escape');parts.pop()
                    elif part!='.':parts.append(part)
                need(parts and parts[0]=='PureLive.app','zip-link-outside-app')
def classified_block(reason):
    return reason in {'accessibility-not-trusted','event-post-access-not-granted','left-button-already-down','foreign-button-before-down','single-owned-display-required','no-window-server-session','insufficient-visible-window','unexpected-normal-geometry','drag-destination-insufficiently-visible','point-occluded','point-outside-proven-title-band','menu-notifications-unsupported','menu-observer-unavailable','menu-bar-items-unavailable','ambiguous-ax-windows','ambiguous-cg-windows','ax-fullscreen-not-settable'} or reason.startswith(('ax-unavailable-','ax-timeout-','window-ax-timeout-','hit-timeout-','hit-element-timeout-'))
def execute(args):
    env=os.environ;source=env.get('GITHUB_SHA','');repo=env.get('GITHUB_REPOSITORY','')
    need(env.get('GITHUB_ACTIONS')=='true'and repo=='wzgrx/PureLive','not-owned-job')
    need(re.fullmatch('[0-9a-f]{40}',source or '')and source!=OLD_SOURCE,'new-candidate-source-required')
    need(args.run_id>0 and args.run_id!=OLD_RUN,'old-producer-refused')
    workspace=Path(env['GITHUB_WORKSPACE']).resolve();temp=Path(env['RUNNER_TEMP']).resolve()
    need(subprocess.check_output(['git','rev-parse','HEAD'],cwd=workspace,text=True).strip()==source,'checkout-source')
    release=workspace/'tools/release'
    need(Path(__file__).resolve()==release/'verify_macos_normal_drag.py','caller-source-location')
    tool_sources={}
    for name in ['verify_macos_normal_drag.py','macos_normal_drag.swift','macos_owned_launch.swift']:
        path=release/name;disk=path.read_bytes()
        committed=subprocess.check_output(['git','show',source+':tools/release/'+name],cwd=workspace)
        need(disk==committed,'tool-not-frozen-sibling-source')
        tool_sources[name]=hashlib.sha256(disk).hexdigest()
    producer=api(repo,f'actions/runs/{args.run_id}');need(producer['head_sha']==source and producer.get('run_attempt',1)==1 and producer['event']=='workflow_dispatch','producer-identity')
    # This executes inside a downstream startup job: the overall run is still
    # in_progress. Its main Apple job must already have succeeded. The final
    # intake STILL requires all three original required jobs after completion.
    jobs=api(repo,f'actions/runs/{args.run_id}/jobs?per_page=100')['jobs'];mains=[j for j in jobs if j['name']=='Apple']
    need(len(mains)==1 and mains[0]['conclusion']=='success','normal-producer-not-successful')
    archive=args.archive.resolve();sums=args.checksums.resolve();expected=[]
    for line in sums.read_text().splitlines():
        match=re.fullmatch(r'([0-9a-fA-F]{64})\s+\*?(.+)',line)
        if match and Path(match[2]).name==archive.name:expected.append(match[1].lower())
    need(len(expected)==1 and sha(archive)==expected[0],'producer-package-checksum')
    safe_zip(archive)
    nonce=secrets.token_hex(12);stage=temp/('issue328-'+nonce);stage.mkdir(mode=0o700)
    result={'schema_version':2,'status':'failed','reason':'caller-not-complete','normal_startup_result':'separate-existing-required-step','drag_passed':False,'tool_source_sha256':tool_sources,'matrix_scope':'baseline-pair-only','untested_transitions':['defocus-refocus','menu','fullscreen'],'source_commit':source,'producer_run_id':args.run_id,'nonce':nonce,'original_reporter_mac_validated':False}
    binding=None;exitcode=1;cleanup={'status':'not-launched'}
    probe=args.probe.resolve();launcher=args.launcher.resolve()
    need(probe.is_relative_to(temp)and launcher.is_relative_to(temp),'tools-not-private-temp')
    need(sha(probe)==args.probe_sha and sha(launcher)==args.launcher_sha,'compiled-tool-digests')
    private_archive=stage/'normal-package.zip';shutil.copyfile(archive,private_archive);need(sha(private_archive)==expected[0],'private-archive-copy')
    extraction=run(['/usr/bin/ditto','-x','-k',private_archive,stage],timeout=30);need(extraction.returncode==0,'normal-extract-failed')
    app=stage/'PureLive.app';binary=(app/'Contents/MacOS/PureLive').resolve();aot=(app/'Contents/Frameworks/App.framework/Versions/A/App').resolve()
    need(binary.is_relative_to(app)and aot.is_relative_to(app),'normal-bundle-links')
    signature=run(['/usr/bin/codesign','--verify','--deep','--strict',app]);need(signature.returncode==0,'normal-signature-before')
    before={'binary':sha(binary),'aot':sha(aot),'bundle':inventory(app)}
    info=plistlib.loads((app/'Contents/Info.plist').read_bytes())
    version=re.search(r'^version:\s*([^\s]+)\s*$',(workspace/'apps/pure_live/pubspec.yaml').read_text(),re.M).group(1)
    need(version==info['CFBundleShortVersionString']+'+'+info['CFBundleVersion'],'normal-package-version')
    need(sha(workspace/'apps/pure_live/lib/app/desktop/title_bar.dart')==TITLE_SHA,'title-band-source-changed')
    input_manifest=stage/'launch-input.json'
    save(input_manifest,{'source_commit':source,'producer_head_sha':producer['head_sha'],'producer_run_id':str(args.run_id),'normal_entrypoint':'lib/main.dart','artifact_checksum_verified':True,'codesign_before_verified':True,'bundle_inventory_sha256':before['bundle'],'archive_path':str(private_archive),'archive_sha256':expected[0],'app_path':str(app),'binary_sha256':before['binary'],'aot_sha256':before['aot'],'nonce':nonce,'title_bar_source_sha256':TITLE_SHA,'title_bar_height':28})
    # Runtime budget excludes tool compilation/package verification. Launch,
    # drag and exact cleanup together are hard-bounded to120 seconds.
    deadline=time.monotonic()+120
    binding_file=stage/'binding.json';probe_file=stage/'drag-result.json'
    try:
        launch=run([launcher,'launch',input_manifest,binding_file],timeout=20)
        need(launch.returncode==0 and binding_file.exists(),'launch-services-owner-not-transferred')
        binding=load(binding_file);need(binding['launch_transport'].startswith('NSWorkspace.openApplication'),'launch-owner-provenance')
        remaining=max(1,min(105,deadline-time.monotonic()-25))
        try:observed=run([probe,binding_file,probe_file],timeout=remaining)
        except subprocess.TimeoutExpired:
            result.update(status='failed',reason='probe-hard-timeout',input_cleanup_unconfirmed=True,input_cleanup_status='unknown-after-hard-probe-termination',drag_passed=False)
            raise RuntimeError('probe-hard-timeout')
        need(probe_file.exists(),'probe-output-missing')
        observed_result=load(probe_file)
        status=observed_result['status'];reason=observed_result['reason']
        if observed_result.get('probe_initialization_completed')is False:
            # Expected permission/AX preflight blocks happen before init can
            # return an object. Binding is caller-verified, NOT relabeled as
            # probe-verified, and zero input is mandatory in this path.
            requested=observed_result['requested_binding_unverified_until_probe_initializes']
            need(observed.returncode==77 and status=='blocked'and classified_block(reason)and observed_result['input_events_sent']==0,'invalid-preflight-block')
            need(requested.get('source_commit')==source and requested.get('pid')==binding['pid']and requested.get('pid_birth_token')==binding['pid_birth_token'],'blocked-request-binding')
            result['probe_native_owner_verified']=False
        else:
            need(observed_result['source_commit']==source and observed_result['pid']==binding['pid']and observed_result['pid_birth_token']==binding['pid_birth_token'],'probe-output-ownership')
            result['probe_native_owner_verified']=True
        if observed.returncode==0:
            need(status=='passed'and len(observed_result['cases'])==2 and len(observed_result['transitions'])==0 and observed_result.get('matrix_scope')=='baseline-pair-only','probe-pass-contract')
            result.update(status='passed',reason=reason,drag_passed=True);exitcode=0
        elif observed.returncode==77:
            need(status=='blocked'and classified_block(reason),'unclassified-blocked-result')
            result.update(status='blocked',reason=reason);exitcode=77
        else:
            result.update(status='failed',reason=reason);exitcode=1
        result['probe_result']=str(probe_file)
    except Exception as error:
        result.update(status='failed',reason=str(error)if isinstance(error,RuntimeError)else'unclassified-caller-error',error_type=type(error).__name__);exitcode=1
    finally:
        try:
            post_limit=deadline-9
            after={'binary':sha(binary,post_limit),'aot':sha(aot,post_limit),'bundle':inventory(app,post_limit)}
            signature_after=run(['/usr/bin/codesign','--verify','--deep','--strict',app],timeout=max(1,min(8,deadline-time.monotonic()-8)))
            need(after==before and signature_after.returncode==0,'bundle-changed-after-normal-drag')
            result['bundle_before_after_equal']=True
        except Exception as error:
            result.update(status='failed',reason='bundle-postcheck-failed',postcheck_error_type=type(error).__name__,drag_passed=False);exitcode=1
        if binding is None and binding_file.exists():binding=load(binding_file)
        if binding is not None:
            try:
                stopped=run([launcher,'stop',binding_file,stage/'cleanup.json'],timeout=max(1,min(8,deadline-time.monotonic())))
                need(stopped.returncode==0 and (stage/'cleanup.json').exists(),'exact-cleanup-failed')
                cleanup=load(stage/'cleanup.json');need(cleanup['status']=='passed','exact-cleanup-not-passed')
            except Exception as error:
                cleanup={'status':'failed','error_type':type(error).__name__};result.update(status='failed',reason='exact-cleanup-failed',drag_passed=False);exitcode=1
        elif result['reason']!='caller-not-complete':
            cleanup={'status':'unconfirmed-no-transferred-owner','no-process-name-fallback':True}
        result.update(app_cleanup=cleanup,runtime_seconds=120-(deadline-time.monotonic()),archive_sha256=expected[0],compiled_probe_sha256=args.probe_sha,compiled_launcher_sha256=args.launcher_sha)
        if result['runtime_seconds']>120:
            result.update(status='failed',reason='runtime-budget-exceeded',drag_passed=False);exitcode=1
        try:save(stage/'caller-result.json',result)
        except Exception as error:
            print(json.dumps({'status':'failed','reason':'caller-output-write-failed','error_type':type(error).__name__}));return 1
    print(json.dumps({'status':result['status'],'reason':result['reason'],'result':str(stage/'caller-result.json'),'drag_passed':result['drag_passed']}))
    return exitcode
def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--run-id',type=int,required=True);p.add_argument('--archive',type=Path,required=True);p.add_argument('--checksums',type=Path,required=True);p.add_argument('--probe',type=Path,required=True);p.add_argument('--launcher',type=Path,required=True);p.add_argument('--probe-sha',required=True);p.add_argument('--launcher-sha',required=True);a=p.parse_args()
    try:return execute(a)
    except Exception as error:
        result={'status':'failed','reason':'caller-preflight-or-unclassified-error','error_type':type(error).__name__,'drag_passed':False}
        try:
            temp=Path(os.environ['RUNNER_TEMP']).resolve()
            need(os.environ.get('GITHUB_ACTIONS')=='true'and temp.is_dir(),'no-safe-failure-output')
            path=temp/('issue328-caller-failed-'+secrets.token_hex(12)+'.json');save(path,result);result['result']=str(path)
        except Exception as output_error:result['output_write_failed']=True;result['output_error_type']=type(output_error).__name__
        print(json.dumps(result));return 1
if __name__=='__main__':raise SystemExit(main())
