// Owned-CI LaunchServices launch/stop adapter for one exact normal bundle.
// No process-name lookup, TCC request, window-position/size change, or old S3.
import AppKit
import CryptoKit
import Darwin
import Foundation

struct LaunchFailure: Error { let code:String }
func check(_ value:Bool,_ code:String) throws { if !value { throw LaunchFailure(code:code) } }
func hashFile(_ url:URL) throws -> String {
    SHA256.hash(data:try Data(contentsOf:url,options:.mappedIfSafe)).map{String(format:"%02x",$0)}.joined()
}
func privateURL(_ text:String) throws -> URL {
    let url=URL(fileURLWithPath:text).resolvingSymlinksInPath()
    let root=URL(fileURLWithPath:ProcessInfo.processInfo.environment["RUNNER_TEMP"] ?? "/invalid").resolvingSymlinksInPath().path+"/"
    try check(url.path.hasPrefix(root),"path-outside-owned-temp");return url
}
func saveNew(_ value:[String:Any],_ url:URL) throws {
    let data=try JSONSerialization.data(withJSONObject:value,options:[.prettyPrinted,.sortedKeys])
    // Explicit exclusive creation. Any encoding/open/write/sync/close failure
    // reaches the caller as exit1; a partial file is never called success.
    let fd=url.path.withCString{Darwin.open($0,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,mode_t(0o600))}
    try check(fd>=0,"output-open");var needsClose=true
    defer{if needsClose{_=Darwin.close(fd)}}
    try data.withUnsafeBytes{(buffer:UnsafeRawBufferPointer)throws -> Void in
        guard let base=buffer.baseAddress else{throw LaunchFailure(code:"output-buffer")}
        var offset=0
        while offset<buffer.count{
            let n=Darwin.write(fd,base.advanced(by:offset),buffer.count-offset)
            if n<0 && errno==EINTR{continue}
            try check(n>0,"output-write");offset+=n
        }
    }
    try check(Darwin.fsync(fd)==0,"output-sync")
    let status=Darwin.close(fd);needsClose=false;try check(status==0,"output-close")
}
func identity(_ binding:[String:Any]) throws -> (NSRunningApplication,URL,Date) {
    guard let pid=(binding["pid"]as? NSNumber)?.int32Value,
          let token=binding["pid_birth_token"]as? String,
          let path=binding["app_path"]as? String else{throw LaunchFailure(code:"identity-fields")}
    let bundle=try privateURL(path);let binary=bundle.appendingPathComponent("Contents/MacOS/PureLive").resolvingSymlinksInPath()
    guard let app=NSRunningApplication(processIdentifier:pid),let born=app.launchDate else{throw LaunchFailure(code:"owned-process-not-live")}
    try check(!app.isTerminated && app.executableURL?.resolvingSymlinksInPath()==binary && app.bundleURL?.resolvingSymlinksInPath()==bundle,"pid-exe-owner")
    try check(String(born.timeIntervalSinceReferenceDate.bitPattern,radix:16)==token,"pid-born-owner")
    return(app,binary,born)
}
final class Reply: @unchecked Sendable {
    private let lock=NSLock()
    private var done=false
    private var app:NSRunningApplication?
    private var error:Error?
    func complete(_ value:NSRunningApplication?,_ failure:Error?){lock.lock();app=value;error=failure;done=true;lock.unlock()}
    func value()->(Bool,NSRunningApplication?,Error?){lock.lock();defer{lock.unlock()};return(done,app,error)}
}
let args=CommandLine.arguments
var owned:NSRunningApplication?
var ownedBinary:URL?
var ownedBorn:Date?
var transferred=false
do{
    try check(args.count==4 && ["launch","stop"].contains(args[1]),"arguments")
    let input=try privateURL(args[2]);let out=try privateURL(args[3])
    guard var b=try JSONSerialization.jsonObject(with:Data(contentsOf:input))as? [String:Any]else{throw LaunchFailure(code:"binding-json")}
    let env=ProcessInfo.processInfo.environment
    let source=b["source_commit"]as? String ?? ""
    try check(env["GITHUB_ACTIONS"]=="true" && env["GITHUB_SHA"]==source && source != "0b10750da428629f5989ab852fcc79fbf13369d3","candidate-source")
    try check(b["producer_head_sha"]as? String==source && b["producer_run_id"]as? String != "47270758950" && b["normal_entrypoint"]as? String=="lib/main.dart","producer-source")
    if args[1]=="launch"{
        guard let path=b["app_path"]as? String,let binaryHash=b["binary_sha256"]as? String,let aotHash=b["aot_sha256"]as? String,
              let nonce=b["nonce"]as? String else{throw LaunchFailure(code:"launch-fields")}
        let bundle=try privateURL(path);let binary=bundle.appendingPathComponent("Contents/MacOS/PureLive").resolvingSymlinksInPath()
        let aot=bundle.appendingPathComponent("Contents/Frameworks/App.framework/Versions/A/App").resolvingSymlinksInPath()
        try check(bundle.deletingLastPathComponent().lastPathComponent=="issue328-"+nonce && binary.path.hasPrefix(bundle.path+"/") && aot.path.hasPrefix(bundle.path+"/"),"private-bundle")
        try check(try hashFile(binary)==binaryHash && hashFile(aot)==aotHash,"launch-hashes")
        let info=try PropertyListSerialization.propertyList(from:Data(contentsOf:bundle.appendingPathComponent("Contents/Info.plist")),options:[],format:nil) as? [String:Any]
        guard let identifier=info?["CFBundleIdentifier"]as? String else{throw LaunchFailure(code:"bundle-id")}
        try check(NSRunningApplication.runningApplications(withBundleIdentifier:identifier).isEmpty,"existing-instance-refused")
        let launchTime=Date();let limit=ProcessInfo.processInfo.systemUptime+15;let reply=Reply()
        let config=NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance=true;config.addsToRecentItems=false;config.activates=true
        config.arguments=["--instance=codex-issue328-"+nonce]
        var childEnv=[String:String]()
        // Do not hand repository tokens or probe/QA entrypoint variables to App.
        for key in ["HOME","PATH","TMPDIR","LANG","LC_ALL","RUNNER_TRACKING_ID"]{if let v=env[key]{childEnv[key]=v}}
        config.environment=childEnv
        // Two baseline drags need no long transition budget. This soft limit
        // precedes the caller's hard probe end (~runtime95s) by at least15s
        // even when the successful launch operation consumes its full20s cap.
        b["deadline_uptime"]=ProcessInfo.processInfo.systemUptime+60
        NSWorkspace.shared.openApplication(at:bundle,configuration:config){app,error in reply.complete(app,error)}
        while !reply.value().0 && ProcessInfo.processInfo.systemUptime<limit{RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))}
        let(done,launched,error)=reply.value()
        try check(done,"launch-services-timeout-owner-unknown")
        if let error=error{throw error}
        guard let app=launched,let born=app.launchDate else{throw LaunchFailure(code:"launch-services-no-running-app-or-born")}
        owned=app;ownedBinary=binary;ownedBorn=born
        try check(app.executableURL?.resolvingSymlinksInPath()==binary && app.bundleURL?.resolvingSymlinksInPath()==bundle && born.timeIntervalSince1970>=launchTime.timeIntervalSince1970-1,"returned-exact-app")
        b["pid"]=app.processIdentifier;b["pid_launch_date_unix"]=born.timeIntervalSince1970
        b["pid_birth_token"]=String(born.timeIntervalSinceReferenceDate.bitPattern,radix:16)
        b["launched_after_unix"]=launchTime.timeIntervalSince1970
        b["launch_transport"]="NSWorkspace.openApplication returned NSRunningApplication; no name fallback"
        try saveNew(b,out);transferred=true
        print("OWNED_LAUNCH binding-written");exit(0)
    }else{
        let(app,binary,born)=try identity(b);owned=app;ownedBinary=binary;ownedBorn=born
        _=app.terminate()
        let grace=ProcessInfo.processInfo.systemUptime+3
        while !app.isTerminated && ProcessInfo.processInfo.systemUptime<grace{RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))}
        if !app.isTerminated{
            _=try identity(b) // Recheck exact PID/born/exe immediately before force.
            try check(app.forceTerminate(),"owned-force-termination-denied")
            let hard=ProcessInfo.processInfo.systemUptime+3
            while !app.isTerminated && ProcessInfo.processInfo.systemUptime<hard{RunLoop.current.run(until:Date(timeIntervalSinceNow:0.1))}
        }
        try check(app.isTerminated,"owned-app-still-live")
        try saveNew(["status":"passed","scope":"exact-app-cleanup-only","pid":app.processIdentifier,"source_commit":source],out)
        transferred=true;print("OWNED_STOP exact-app-ended");exit(0)
    }
}catch{
    // Failed ownership-output transfer must not be reported as a live binding.
    // Cleanup uses only the concrete returned application, never a name scan.
    if !transferred,let app=owned,let binary=ownedBinary,let born=ownedBorn,
       let live=NSRunningApplication(processIdentifier:app.processIdentifier),live.launchDate==born,
       live.executableURL?.resolvingSymlinksInPath()==binary{_=live.terminate()}
    let code=(error as? LaunchFailure)?.code ?? "unclassified-launch-or-stop-error"
    fputs("OWNED_LAUNCH_FAILED "+code+"\n",stderr);exit(1)
}
