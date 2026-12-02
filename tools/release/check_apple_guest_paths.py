"""Native Foundation regression for the exact scoped visitor path expressions.

Only synthetic fixed URLs are used. --static checks extraction without Swift;
Apple CI executes the actual current expression and the old URL.path control.
"""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


def expressions(path):
    text = path.read_text()
    lookup = re.search(r'let path = (URLComponents\(url: target, resolvingAgainstBaseURL: false\)\?\.percentEncodedPath)', text)
    allowed = re.search(r'(\["/webcast/feed/"[^\n]+?\])\.contains\(path\)', text)
    boundary = next((line.strip() for line in text.splitlines() if line.strip().startswith('(path == scope')), None)
    if not lookup or not allowed or not boundary:
        raise RuntimeError('Missing exact production visitor path contract')
    return lookup.group(1), allowed.group(1), boundary


def program(parts, legacy=False):
    lookup, allowed, boundary = parts
    if legacy:
        lookup = 'target.path'
    source = r'''import Foundation
func pathFor(_ raw: String) -> String? {
    guard let target = URL(string: raw) else { return nil }
    let value: String? = __LOOKUP__
    return value
}
func allowed(_ raw: String) -> Bool {
    guard let path = pathFor(raw) else { return false }
    return __ALLOWED__.contains(path)
}
func cookieMatches(_ raw: String, _ cookiePath: String) -> Bool {
    guard let path = pathFor(raw) else { return false }
    let scope = cookiePath.isEmpty ? "/" : cookiePath
    return __BOUNDARY__
}
let valid = [
 "https://www.tiktok.com/webcast/feed/",
 "https://www.tiktok.com/webcast/feed/drawer_tabs/",
 "https://webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/"
]
let invalid = [
 "https://www.tiktok.com/webcast/feed",
 "https://www.tiktok.com/webcast/feed/drawer_tabs",
 "https://webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement",
 "https://www.tiktok.com/webcast/feed/child",
 "https://www.tiktok.com/webcast%2Ffeed/",
 "https://www.tiktok.com/webcast//feed/"
]
var failures = 0
for raw in valid { if !allowed(raw) { failures += 1 } }
for raw in invalid { if allowed(raw) { failures += 1 } }
let request = "https://www.tiktok.com/webcast/feed/"
let cases: [(String,String,Bool)] = [
 (request,"/webcast/feed/",true),
 (request,"/webcast/",true),
 (request,"/webcast/fee",false),
 (request,"/",true),
 (request,"",true),
 ("https://www.tiktok.com/webcast/feed/child","/webcast/feed/",true),
 ("https://www.tiktok.com/webcast/feed","/webcast/feed/",false)
]
for (raw,scope,expected) in cases { if cookieMatches(raw,scope) != expected { failures += 1 } }
let data = try! JSONSerialization.data(withJSONObject:["checks":valid.count+invalid.count+cases.count,"failures":failures],options:[.sortedKeys])
print(String(data:data,encoding:.utf8)!)
if failures != 0 { exit(1) }
'''
    return source.replace('__LOOKUP__', lookup).replace('__ALLOWED__', allowed).replace('__BOUNDARY__', boundary)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--static', action='store_true')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    values = []
    for platform in ['ios','macos']:
        name = 'flutter_inappwebview_' + platform
        path = root / 'third_party' / name / platform / name / 'Sources' / name / 'InAppWebView/WebViewChannelDelegate.swift'
        values.append(expressions(path))
    if values[0] != values[1]:
        raise RuntimeError('Apple visitor path contracts diverged')
    if args.static:
        print('Apple production contract extraction passed; native Foundation execution remains required')
        return
    swift = shutil.which('swift')
    if not swift:
        raise RuntimeError('Native Swift/Foundation runtime required; no simulated success')
    reports = {}
    with tempfile.TemporaryDirectory(prefix='purelive-apple-path-') as directory:
        for label, legacy in [('current',False),('legacy-control',True)]:
            file = Path(directory) / (label + '.swift')
            file.write_text(program(values[0], legacy))
            run = subprocess.run([swift,str(file)],capture_output=True,text=True,timeout=60)
            # Output consists only of our synthetic test counts.
            try:
                result = json.loads(run.stdout.strip())
            except (ValueError, TypeError) as error:
                raise RuntimeError('Native Foundation checker did not produce its bounded report: ' + run.stderr[-4000:]) from error
            if set(result) != {'checks','failures'} or result['checks'] != 16:
                raise RuntimeError('Unexpected native contract check count')
            if not legacy and (run.returncode != 0 or result['failures'] != 0):
                raise RuntimeError('Current Apple visitor path contract failed: ' + json.dumps(result))
            if legacy and run.returncode not in (0,1):
                raise RuntimeError('Legacy native control did not finish normally')
            reports[label] = {**result,'exit_code':run.returncode}
    print(json.dumps({'native_foundation':True,'production_expressions_equal':True,'reports':reports},sort_keys=True))


if __name__ == '__main__':
    main()
