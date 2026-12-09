// Owned-CI normal-package baseline drag observation; source/PID/born guarded.
// It never launches/kills the app, requests TCC, sets window position/size,
// reads window titles, or uses application names to choose a target.
import AppKit
import ApplicationServices
import CoreGraphics
import CryptoKit
import Foundation
import Darwin

struct ProbeStop: Error { let code: String; let blocked: Bool }
func require(_ value: Bool, _ code: String, blocked: Bool = false) throws {
    if !value { throw ProbeStop(code: code, blocked: blocked) }
}
func digest(_ path: URL) throws -> String {
    let data = try Data(contentsOf: path, options: .mappedIfSafe)
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
func pump(_ seconds: TimeInterval = 1) { RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds)) }
func rectJSON(_ r: CGRect) -> [String: Double] {
    ["x": r.minX, "y": r.minY, "width": r.width, "height": r.height]
}
func near(_ a: CGRect, _ b: CGRect, _ tolerance: CGFloat = 2) -> Bool {
    abs(a.minX-b.minX) <= tolerance && abs(a.minY-b.minY) <= tolerance &&
    abs(a.width-b.width) <= tolerance && abs(a.height-b.height) <= tolerance
}
func axValue(_ e: AXUIElement, _ name: String) throws -> CFTypeRef {
    var value: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(e, name as CFString, &value)
    if status == .apiDisabled || status == .attributeUnsupported || status == .notImplemented {
        throw ProbeStop(code: "ax-unavailable-" + name, blocked: true)
    }
    try require(status == .success && value != nil, "ax-attribute-" + name)
    return value!
}
func axBool(_ e: AXUIElement, _ name: String) throws -> Bool {
    guard let n = try axValue(e, name) as? NSNumber else { throw ProbeStop(code: "ax-bool-" + name, blocked: false) }
    return n.boolValue
}
func axFrame(_ e: AXUIElement) throws -> CGRect {
    let p = try axValue(e, kAXPositionAttribute as String)
    let s = try axValue(e, kAXSizeAttribute as String)
    try require(CFGetTypeID(p) == AXValueGetTypeID() && CFGetTypeID(s) == AXValueGetTypeID(), "ax-frame-types")
    var point = CGPoint.zero; var size = CGSize.zero
    try require(AXValueGetValue(p as! AXValue, .cgPoint, &point) && AXValueGetValue(s as! AXValue, .cgSize, &size), "ax-frame-values")
    return CGRect(origin: point, size: size)
}
func windowRows(_ options: CGWindowListOption, _ relative: CGWindowID = kCGNullWindowID) throws -> [[String: Any]] {
    guard let rows = CGWindowListCopyWindowInfo(options, relative) as? [[String: Any]] else {
        throw ProbeStop(code: "no-window-server-session", blocked: true)
    }
    return rows
}
func rowFrame(_ row: [String: Any]) throws -> CGRect {
    guard let d = row[kCGWindowBounds as String] as? [String: Any],
          let x=d["X"] as? NSNumber, let y=d["Y"] as? NSNumber,
          let w=d["Width"] as? NSNumber, let h=d["Height"] as? NSNumber else {
            throw ProbeStop(code: "cg-frame-unavailable", blocked: false)
    }
    try require([x,y,w,h].allSatisfy { $0.doubleValue.isFinite } && w.doubleValue>0 && h.doubleValue>0,"cg-frame-invalid")
    return CGRect(x:x.doubleValue,y:y.doubleValue,width:w.doubleValue,height:h.doubleValue)
}

final class NormalDragProbe {
    let manifest: [String: Any]
    // Private ownership fields are set once by init before any input method.
    // Defaults let preflight validation run without reading partially initialized self.
    private var pid: pid_t = 0
    private var bundle = URL(fileURLWithPath: "/")
    private var binary = URL(fileURLWithPath: "/")
    private var aot = URL(fileURLWithPath: "/")
    private var archive = URL(fileURLWithPath: "/")
    private var source = ""
    private var app: NSRunningApplication!
    private var born = Date(timeIntervalSince1970: 0)
    private var axApp = AXUIElementCreateSystemWide()
    private var axWindow = AXUIElementCreateSystemWide()
    private var windowID: CGWindowID = 0
    private var screen = CGRect.zero
    var cases = [[String: Any]]()
    var transitions = [[String: Any]]()
    let startedUptime = ProcessInfo.processInfo.systemUptime
    private var deadlineUptime = ProcessInfo.processInfo.systemUptime + 105
    var inputCleanupFailures = [String]()
    var eventsPosted = 0
    var inProgressCase = [String:Any]()

    init(_ m: [String: Any]) throws {
        manifest=m
        let env=ProcessInfo.processInfo.environment
        source=m["source_commit"] as? String ?? ""
        try require(env["GITHUB_ACTIONS"] == "true", "not-owned-github-job", blocked: true)
        try require(source.range(of:"^[0-9a-f]{40}$",options:.regularExpression) != nil && env["GITHUB_SHA"] == source, "source-checkout-mismatch")
        try require(source != "0b10750da428629f5989ab852fcc79fbf13369d3", "old-s3-source-refused")
        try require(m["title_bar_source_sha256"] as? String == "3be73c7e162263839331717c788f9a78aa1fe261d005d845a6ab82dc82041e71" && (m["title_bar_height"] as? NSNumber)?.intValue == 28, "title-bar-source-contract")
        try require(m["producer_head_sha"] as? String == source && m["normal_entrypoint"] as? String == "lib/main.dart" && m["artifact_checksum_verified"] as? Bool == true, "producer-normal-binding")
        try require(m["codesign_before_verified"] as? Bool == true,"normal-signature-not-verified")
        try require((m["producer_run_id"] as? String ?? "").range(of:"^[0-9]+$",options:.regularExpression) != nil, "producer-run-id")
        try require(m["producer_run_id"] as? String != "47270758950", "old-s3-producer-refused")
        try require((m["nonce"] as? String ?? "").range(of:"^[a-z0-9-]{8,64}$",options:.regularExpression) != nil, "nonce")
        guard let n=m["pid"] as? NSNumber, let tmp=env["RUNNER_TEMP"], let root=m["app_path"] as? String,
              let archivePath=m["archive_path"] as? String, let after=m["launched_after_unix"] as? NSNumber,
              let expectedBorn=m["pid_birth_token"] as? String,
              let limit=m["deadline_uptime"] as? NSNumber else {
            throw ProbeStop(code:"manifest-fields",blocked:false)
        }
        deadlineUptime=min(startedUptime+105,limit.doubleValue)
        try require(deadlineUptime>startedUptime && deadlineUptime-startedUptime<=110, "deadline-binding")
        let targetPID=pid_t(n.int32Value)
        try require(n.int64Value>0 && n.int64Value<=Int64(Int32.max) && targetPID != getpid(),"pid-number")
        pid=targetPID
        bundle=URL(fileURLWithPath:root).resolvingSymlinksInPath()
        archive=URL(fileURLWithPath:archivePath).resolvingSymlinksInPath()
        let temp=URL(fileURLWithPath:tmp).resolvingSymlinksInPath().path + "/"
        try require(bundle.path.hasPrefix(temp) && archive.path.hasPrefix(temp) && bundle.lastPathComponent == "PureLive.app", "bundle-not-private-stage")
        try require(bundle.deletingLastPathComponent().lastPathComponent=="issue328-"+(m["nonce"] as? String ?? ""),"bundle-nonce-stage")
        binary=bundle.appendingPathComponent("Contents/MacOS/PureLive").resolvingSymlinksInPath()
        aot=bundle.appendingPathComponent("Contents/Frameworks/App.framework/Versions/A/App").resolvingSymlinksInPath()
        try require(binary.path.hasPrefix(bundle.path+"/") && aot.path.hasPrefix(bundle.path+"/"), "bundle-symlink-escape")
        try require(try digest(binary) == m["binary_sha256"] as? String, "binary-digest")
        try require(try digest(aot) == m["aot_sha256"] as? String, "aot-digest")
        try require(try digest(archive) == m["archive_sha256"] as? String, "archive-digest")
        guard let target=NSRunningApplication(processIdentifier:pid), let launch=target.launchDate else {
            throw ProbeStop(code:"owned-process-missing",blocked:false)
        }
        app=target;born=launch
        try require(String(launch.timeIntervalSinceReferenceDate.bitPattern,radix:16)==expectedBorn, "pid-birth-token-mismatch")
        try require(target.executableURL?.resolvingSymlinksInPath() == binary &&
                    target.bundleURL?.resolvingSymlinksInPath() == bundle &&
                    launch.timeIntervalSince1970 >= after.doubleValue-1, "pid-exe-launch-identity")
        try require(!target.isTerminated && NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleIdentifier ?? "").count == 1, "ambiguous-target-process")
        // Preflight only. No request API, AppleScript permission request, tccutil, or TCC database edits.
        try require(AXIsProcessTrusted(), "accessibility-not-trusted", blocked: true)
        try require(CGPreflightPostEventAccess(), "event-post-access-not-granted", blocked: true)
        try require(!CGEventSource.buttonState(.combinedSessionState,button:.left), "left-button-already-down", blocked: true)
        axApp=AXUIElementCreateApplication(pid)
        try require(AXUIElementSetMessagingTimeout(axApp, 1) == .success, "ax-timeout-unavailable", blocked:true)
        guard let windows=try axValue(axApp,kAXWindowsAttribute as String) as? [AXUIElement], windows.count == 1 else {
            throw ProbeStop(code:"ambiguous-ax-windows",blocked:true)
        }
        axWindow=windows[0]
        try require(AXUIElementSetMessagingTimeout(axWindow, 1) == .success, "window-ax-timeout-unavailable", blocked:true)
        try require(try axValue(axWindow,kAXRoleAttribute as String) as? String == kAXWindowRole as String, "not-ax-window")
        try require(try axValue(axWindow,kAXSubroleAttribute as String) as? String == kAXStandardWindowSubrole as String, "not-standard-window")
        let rows=try windowRows([.optionOnScreenOnly,.excludeDesktopElements]).filter {
            ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == targetPID &&
            ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 &&
            (($0[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0) > 0
        }
        try require(rows.count == 1, "ambiguous-cg-windows",blocked:true)
        guard let id=rows[0][kCGWindowNumber as String] as? NSNumber else { throw ProbeStop(code:"no-cg-window-id",blocked:false) }
        windowID=CGWindowID(id.uint32Value)
        let cg=try rowFrame(rows[0]);let ax=try axFrame(axWindow)
        try require(near(cg,ax), "ax-cg-window-frame-mismatch")
        // The first draft deliberately supports one CI display only, never guesses coordinate conversion.
        var count:UInt32=0
        try require(CGGetActiveDisplayList(0,nil,&count) == .success && count == 1, "single-owned-display-required",blocked:true)
        screen=CGDisplayBounds(CGMainDisplayID())
        try require(cg.intersection(screen).width>=360 && cg.intersection(screen).height>=160, "insufficient-visible-window", blocked:true)
    }
    func ownerGuard() throws {
        try require(ProcessInfo.processInfo.systemUptime < deadlineUptime, "probe-deadline",blocked:false)
        guard let live=NSRunningApplication(processIdentifier:pid) else { throw ProbeStop(code:"app-exited",blocked:false) }
        try require(!live.isTerminated && live.launchDate == born && live.executableURL?.resolvingSymlinksInPath() == binary, "pid-reused-or-retired",blocked:false)
    }
    func frame(allowFullscreen:Bool=false) throws -> CGRect {
        try ownerGuard()
        let rows=try windowRows(.optionIncludingWindow,windowID)
        try require(rows.count == 1 && (rows[0][kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid &&
                    (rows[0][kCGWindowNumber as String] as? NSNumber)?.uint32Value == windowID &&
                    (rows[0][kCGWindowLayer as String] as? NSNumber)?.intValue == 0 &&
                    (rows[0][kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue == true &&
                    ((rows[0][kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0) > 0,
                    "window-id-retired",blocked:false)
        let cg=try rowFrame(rows[0]);try require(near(cg,try axFrame(axWindow)), "ax-cg-owner-drift",blocked:false)
        try require(!(try axBool(axWindow,kAXMinimizedAttribute as String)), "window-minimized")
        if !allowFullscreen { try require(!(try axBool(axWindow,"AXFullScreen")), "window-fullscreen") }
        return cg
    }
    func focusTarget() throws {
        try ownerGuard()
        try require(app.activate(options:[.activateIgnoringOtherApps]), "target-activation-denied")
        try require(AXUIElementPerformAction(axWindow,kAXRaiseAction as CFString) == .success, "target-raise-denied")
        pump()
        try require(NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, "target-not-frontmost")
        let f=try axValue(axApp,kAXFocusedWindowAttribute as String)
        try require(CFGetTypeID(f) == AXUIElementGetTypeID() && CFEqual(f,axWindow), "target-window-not-focused")
    }
    func pointGuard(_ point:CGPoint, expectedFrame:CGRect) throws {
        let r=try frame()
        try require(near(r,expectedFrame), "unexpected-frame-between-segments")
        try require(r.contains(point) && screen.insetBy(dx:8,dy:8).contains(point), "point-outside-owned-window")
        try require(point.x>=r.minX+80 && point.x<=r.maxX-80 && point.y>=r.minY && point.y<r.minY+28,
                    "point-outside-proven-title-band",blocked:true)
        try require(NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, "foreground-changed")
        let focused=try axValue(axApp,kAXFocusedWindowAttribute as String)
        try require(CFGetTypeID(focused)==AXUIElementGetTypeID() && CFEqual(focused,axWindow), "focused-window-changed")
        let above=try windowRows([.optionOnScreenAboveWindow,.excludeDesktopElements],windowID)
        for row in above where ((row[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0) > 0 {
            if try rowFrame(row).contains(point) { throw ProbeStop(code:"point-occluded",blocked:true) }
        }
        var hit:AXUIElement?
        let systemWide=AXUIElementCreateSystemWide()
        try require(AXUIElementSetMessagingTimeout(systemWide,1) == .success,"hit-timeout-unavailable",blocked:true)
        try require(AXUIElementCopyElementAtPosition(systemWide,Float(point.x),Float(point.y),&hit) == .success && hit != nil, "hit-test-unavailable")
        try require(AXUIElementSetMessagingTimeout(hit!,1) == .success,"hit-element-timeout-unavailable",blocked:true)
        var hp:pid_t=0;try require(AXUIElementGetPid(hit!,&hp) == .success && hp == pid, "hit-owner-differs")
        let role=try axValue(hit!,kAXRoleAttribute as String) as? String
        try require(role != kAXButtonRole as String && role != kAXMenuItemRole as String, "hit-control-not-drag-band")
        let w:CFTypeRef
        if role == kAXWindowRole as String { w=hit! }
        else { w=try axValue(hit!,kAXWindowAttribute as String) }
        try require(CFGetTypeID(w) == AXUIElementGetTypeID() && CFEqual(w,axWindow), "hit-window-differs")
    }
    func post(_ type:CGEventType,_ p:CGPoint, expectedFrame:CGRect) throws {
        // No pump/await between this complete same-window guard and injection.
        try pointGuard(p,expectedFrame:expectedFrame)
        guard let event=CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:p,mouseButton:.left) else {
            throw ProbeStop(code:"event-create",blocked:false)
        }
        event.setIntegerValueField(.mouseEventClickState,value:1)
        event.flags=[]
        event.post(tap:.cghidEventTap)
        eventsPosted += 1
    }
    func drag(_ label:String,_ direction:CGFloat) throws {
        try focusTarget()
        let before=try frame();let delta=CGPoint(x:direction*80,y:direction*12)
        inProgressCase=["case":label,"pid":pid,"window_id":windowID,"before":rectJSON(before),"segments":[[String:Any]](),"status":"in-progress"]
        try require(before.width >= 360 && before.height >= 400, "unexpected-normal-geometry",blocked:true)
        let destination=before.offsetBy(dx:delta.x,dy:delta.y)
        // A legitimate normal CI window can occupy the display width. Only
        // observed pointer points and enough visible title/content must stay
        // on this display; never resize/reposition it to manufacture room.
        try require(destination.intersection(screen).width>=360 && destination.intersection(screen).height>=160,
                    "drag-destination-insufficiently-visible",blocked:true)
        let start=CGPoint(x:before.midX,y:before.minY+14) // source MacTitleBar.height=28; clear of both 80-point button bands.
        try pointGuard(start,expectedFrame:before)
        try post(.mouseMoved,start,expectedFrame:before);pump()
        try pointGuard(start,expectedFrame:before)
        var held=false;var end=start;var lastFrame=before
        var segments=[[String:Any]]()
        defer {
            if held {
                inProgressCase["cleanup_release_attempted"]=true
                var releaseGuardPassed=false
                // Not an accepted drag segment: emergency balancing of only
                // this probe's proven down. No new move/down/focus or target
                // selection after a guard fails. Any unguarded release forces
                // failed, even if the original stop was environment-blocked.
                do { try post(.leftMouseUp,end,expectedFrame:lastFrame);releaseGuardPassed=true }
                catch {
                    inputCleanupFailures.append("guarded-own-release-unavailable")
                    if let up=CGEvent(mouseEventSource:nil,mouseType:.leftMouseUp,mouseCursorPosition:end,mouseButton:.left) {
                        up.flags=[];up.setIntegerValueField(.mouseEventClickState,value:1)
                        up.post(tap:.cghidEventTap)
                        eventsPosted += 1
                    } else { inputCleanupFailures.append("own-release-create-failed") }
                }
                pump()
                let released = !CGEventSource.buttonState(.combinedSessionState,button:.left)
                inProgressCase["own_down_posted"] = !released
                inProgressCase["cleanup_release_verified"] = released && releaseGuardPassed
                if !released {
                    inputCleanupFailures.append("own-release-not-confirmed")
                }
            }
        }
        try require(!CGEventSource.buttonState(.combinedSessionState,button:.left),"foreign-button-before-down",blocked:true)
        try post(.leftMouseDown,start,expectedFrame:lastFrame);held=true
        inProgressCase["own_down_posted"]=true;pump()
        lastFrame=try frame()
        try pointGuard(start,expectedFrame:lastFrame)
        for step in 1...4 {
            let point=CGPoint(x:start.x+delta.x*CGFloat(step)/4,y:start.y+delta.y*CGFloat(step)/4)
            let segmentBefore=try frame()
            inProgressCase["next_segment"]=step
            inProgressCase["latest_before"]=rectJSON(segmentBefore)
            try require(near(segmentBefore,lastFrame),"frame-changed-between-drag-segments")
            try require(abs(segmentBefore.width-before.width)<=2 && abs(segmentBefore.height-before.height)<=2,"drag-resized-window")
            try post(.leftMouseDragged,point,expectedFrame:segmentBefore)
            end=point;pump()
            let segmentAfter=try frame()
            // Preserve observed data before any subsequent dimension/hit guard
            // can throw. This is evidence, not an assertion that the guard passed.
            segments.append(["segment":step,"pid":pid,"window_id":windowID,"point_x":Double(end.x),"point_y":Double(end.y),
                             "before":rectJSON(segmentBefore),"after":rectJSON(segmentAfter),"post_guard_passed":false])
            inProgressCase["segments"]=segments
            inProgressCase["latest_after"]=rectJSON(segmentAfter)
            try require(abs(segmentAfter.width-before.width)<=2 && abs(segmentAfter.height-before.height)<=2,"drag-resized-window")
            try require(abs(segmentAfter.minX-before.minX)<=120 && abs(segmentAfter.minY-before.minY)<=40,"drag-frame-escaped-bounds")
            try pointGuard(end,expectedFrame:segmentAfter)
            segments[segments.count-1]["post_guard_passed"]=true
            inProgressCase["segments"]=segments
            lastFrame=segmentAfter
        }
        try post(.leftMouseUp,end,expectedFrame:lastFrame);held=false
        inProgressCase["own_down_posted"]=false;pump()
        let after=try frame()
        try pointGuard(end,expectedFrame:after)
        try require(!CGEventSource.buttonState(.combinedSessionState,button:.left), "mouse-up-not-released",blocked:false)
        let dx=after.minX-before.minX;let dy=after.minY-before.minY
        try require(abs(after.width-before.width)<=2 && abs(after.height-before.height)<=2, "drag-resized-window",blocked:false)
        try require(dx*direction>=16 && abs(dy)<=40 && abs(dx)<=120, "native-frame-did-not-follow-drag",blocked:false)
        cases.append(["case":label,"pid":pid,"window_id":windowID,"before":rectJSON(before),"after":rectJSON(after),
                      "delta_x":dx,"delta_y":dy,"events":"guarded move/down/4 dragged/up","segments":segments,"native_frame_moved":true])
        inProgressCase=[:]
    }
    func pair(_ label:String) throws { try drag(label+"-first",1);try drag(label+"-second",-1) }
    func run() throws {
        try pair("baseline")
        try require(try digest(binary) == manifest["binary_sha256"] as? String && digest(aot) == manifest["aot_sha256"] as? String &&
                    digest(archive) == manifest["archive_sha256"] as? String,"bundle-or-archive-changed",blocked:false)
    }
    func result(_ status:String,_ reason:String) -> [String:Any] {
        ["schema_version":2,"issue":328,"status":status,"reason":reason,"source_commit":source,
         "producer_run_id":manifest["producer_run_id"] ?? "","nonce":manifest["nonce"] ?? "",
         "normal_entrypoint":"lib/main.dart","pid":pid,"launch_date_unix":born.timeIntervalSince1970,"window_id":windowID,
         "pid_birth_token":String(born.timeIntervalSinceReferenceDate.bitPattern,radix:16),
         "archive_sha256":manifest["archive_sha256"] ?? "","binary_sha256":manifest["binary_sha256"] ?? "","aot_sha256":manifest["aot_sha256"] ?? "",
         "permissions_requested_or_tcc_changed":false,"window_position_or_size_set":false,"screen_images_or_window_titles_collected":false,
         "cg_event_synthetic_input_not_human_mouse":true,"original_reporter_mac_validated":false,
         "cases":cases,"transitions":transitions,"matrix_scope":"baseline-pair-only",
         "in_progress_case":inProgressCase,
         "untested_transitions":["defocus-refocus","menu","fullscreen"],"input_cleanup_failures":inputCleanupFailures,
         "input_events_sent":eventsPosted,
         "elapsed_seconds":ProcessInfo.processInfo.systemUptime-startedUptime]
    }
}

// An output error is a real tool failure. Never turn it into exit0 or pretend
// that an atomic write succeeded. A partial file is retained for diagnosis.
func writeFreshResult(_ value:[String:Any],to url:URL) throws {
    let data=try JSONSerialization.data(withJSONObject:value,options:[.prettyPrinted,.sortedKeys])
    let fd=url.path.withCString { Darwin.open($0,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,mode_t(0o600)) }
    try require(fd>=0,"result-open-failed")
    var needsClose=true
    defer { if needsClose { _=Darwin.close(fd) } }
    try data.withUnsafeBytes { (buffer:UnsafeRawBufferPointer) throws -> Void in
        guard let base=buffer.baseAddress else { throw ProbeStop(code:"result-empty-buffer",blocked:false) }
        var offset=0
        while offset<buffer.count {
            let count=Darwin.write(fd,base.advanced(by:offset),buffer.count-offset)
            if count<0 && errno==EINTR { continue }
            try require(count>0,"result-write-failed")
            offset+=count
        }
    }
    try require(Darwin.fsync(fd)==0,"result-sync-failed")
    let closed=Darwin.close(fd);needsClose=false
    try require(closed==0,"result-close-failed")
}

// Future caller must provide a fresh output path under RUNNER_TEMP and a binding
// manifest produced after exact artifact/checksum/head verification and its own launch.
let args=CommandLine.arguments
var result:[String:Any]=["issue":328,"status":"failed","reason":"arguments-or-preflight","original_reporter_mac_validated":false]
var exitCode:Int32=1
var probe:NormalDragProbe?
var requestedBinding=[String:Any]()
var outputURL:URL?
do {
    try require(args.count == 3,"arguments")
    let env=ProcessInfo.processInfo.environment
    let requestedOut=URL(fileURLWithPath:args[2]).standardizedFileURL
    let out=requestedOut.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(requestedOut.lastPathComponent)
    let temp=URL(fileURLWithPath:env["RUNNER_TEMP"] ?? "/nonexistent").resolvingSymlinksInPath()
    try require(out.path.hasPrefix(temp.path+"/") && !FileManager.default.fileExists(atPath:out.path),"fresh-output-under-runner-temp")
    outputURL=out
    let bindingURL=URL(fileURLWithPath:args[1]).resolvingSymlinksInPath()
    try require(bindingURL.path.hasPrefix(temp.path+"/"),"binding-outside-private-temp")
    guard let m=try JSONSerialization.jsonObject(with:Data(contentsOf:bindingURL)) as? [String:Any] else { throw ProbeStop(code:"manifest-json",blocked:false) }
    for key in ["source_commit","producer_head_sha","producer_run_id","normal_entrypoint","pid","pid_birth_token","nonce","archive_sha256","binary_sha256","aot_sha256"] {
        if let value=m[key], value is String || value is NSNumber { requestedBinding[key]=value }
    }
    probe=try NormalDragProbe(m)
    try probe!.run()
    result=probe!.result("passed","finite-two-normal-baseline-drags-observed");exitCode=0
} catch let stop as ProbeStop {
    result=probe?.result(stop.blocked ? "blocked":"failed",stop.code) ?? ["issue":328,"status":stop.blocked ? "blocked":"failed","reason":stop.code,"original_reporter_mac_validated":false]
    exitCode=stop.blocked ? 77:1
} catch {
    result=probe?.result("failed","unclassified-execution-error") ?? ["issue":328,"status":"failed","reason":"unclassified-execution-error","original_reporter_mac_validated":false]
    result["error_type"]=String(reflecting:type(of:error))
    exitCode=1
}
if let probe=probe, !probe.inputCleanupFailures.isEmpty {
    result=probe.result("failed","input-cleanup-failed");exitCode=1
}
result["requested_binding_unverified_until_probe_initializes"]=requestedBinding
result["probe_initialization_completed"]=probe != nil
if probe == nil { result["input_events_sent"]=0 } // init performs no input.
if let out=outputURL {
    do { try writeFreshResult(result,to:out) }
    catch {
        result["status"]="failed";result["reason"]="result-output-failed";result["output_error_type"]=String(reflecting:type(of:error));exitCode=1
    }
} else {
    result["status"]="failed";result["reason"]="no-safe-output-path";exitCode=1
}
do {
    let encoded=try JSONSerialization.data(withJSONObject:result,options:.sortedKeys)
    guard let line=String(data:encoded,encoding:.utf8) else { throw ProbeStop(code:"result-utf8",blocked:false) }
    print("MAC_DRAG_PROBE "+line)
} catch {
    fputs("MAC_DRAG_PROBE failed result-serialization\n",stderr);exitCode=1
}
exit(exitCode)
