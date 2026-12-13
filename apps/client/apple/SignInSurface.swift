import Foundation
import WebKit
#if os(macOS)
import Cocoa
import FlutterMacOS
#else
import UIKit
import Flutter
#endif

/// Each presented sign-in gets its own non-persistent web data store. Only
/// the app's confirmation button can import a session for the selected site.
final class SignInSurfaceFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger
    init(_ messenger: FlutterBinaryMessenger) { self.messenger = messenger; super.init() }

    #if os(macOS)
    func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
        FlutterStandardMessageCodec.sharedInstance()
    }
    func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
        SignInBrowser(.zero, viewId, messenger, args)
    }
    #else
    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }
    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        SignInWrapper(SignInBrowser(frame, viewId, messenger, args))
    }
    #endif
}

#if os(iOS)
private final class SignInWrapper: NSObject, FlutterPlatformView {
    let browser: SignInBrowser
    init(_ browser: SignInBrowser) { self.browser = browser; super.init() }
    func view() -> UIView { browser }
}
#endif

private final class SignInBrowser: WKWebView, WKNavigationDelegate {
    private static let pages = [
        "bilibili": ("passport.bilibili.com/login", "api.bilibili.com"),
        "douyu": ("www.douyu.com/", "www.douyu.com"),
        "douyin": ("live.douyin.com/", "live.douyin.com"),
        "huya": ("www.huya.com/", "www.huya.com"),
        "kuaishou": ("live.kuaishou.com/", "live.kuaishou.com"),
        "soop": ("www.sooplive.com/", "www.sooplive.com"),
        "twitch": ("www.twitch.tv/", "www.twitch.tv"),
        "xiaohongshu": ("www.xiaohongshu.com/", "www.xiaohongshu.com"),
        "yy": ("www.yy.com/", "www.yy.com")
    ]
    let channel: FlutterMethodChannel
    let destination: String
    let site: String
    let start: URL?

    init(_ frame: CGRect, _ viewId: Int64, _ messenger: FlutterBinaryMessenger, _ arguments: Any?) {
        let key = (arguments as? [String: Any])?["site"] as? String ?? ""
        let pair = Self.pages[key]
        destination = pair?.1 ?? ""
        site = (pair?.1 ?? "").split(separator: ".").dropFirst().joined(separator: ".")
        start = pair.flatMap { URL(string: "https://" + $0.0) }
        channel = FlutterMethodChannel(name: "astra/account/\(viewId)", binaryMessenger: messenger)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        super.init(frame: frame, configuration: config)
        navigationDelegate = self
        channel.setMethodCallHandler { [weak self] call, reply in
            guard let self = self, let initial = self.start else { reply(nil); return }
            switch call.method {
            case "reload":
                self.load(URLRequest(url: initial))
                reply(nil)
            case "confirm":
                guard self.accepts(self.url) else { reply(nil); return }
                self.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] rows in
                    guard let self = self, self.accepts(self.url) else { reply(nil); return }
                    var fields = [String: String]()
                    for row in rows {
                        let domain = row.domain.lowercased()
                        let shared = domain.hasPrefix(".") && self.destination.hasSuffix(domain)
                        guard row.path == "/", row.expiresDate.map({ $0 > Date() }) ?? true,
                              domain == self.destination || domain == self.site || shared && domain == "." + self.site
                        else { continue }
                        if domain == self.destination || fields[row.name] == nil {
                            fields[row.name] = row.value
                        }
                    }
                    let data = fields.map { $0.key + "=" + $0.value }.joined(separator: "; ")
                    reply(data.utf8.count <= 32768 ? data : nil)
                }
            default:
                reply(FlutterMethodNotImplemented)
            }
        }
        if let page = start { load(URLRequest(url: page)) }
    }

    required init?(coder: NSCoder) { fatalError("Only created by the Flutter view factory") }

    private func accepts(_ target: URL?) -> Bool {
        guard let url = target, let host = url.host?.lowercased(), url.scheme == "https",
              url.user == nil, url.password == nil, !site.isEmpty, url.port == nil || url.port == 443
        else { return false }
        return host == site || host.hasSuffix("." + site)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allowed = navigationAction.targetFrame?.isMainFrame == false || accepts(navigationAction.request.url)
        decisionHandler(allowed ? .allow : .cancel)
    }

    deinit { channel.setMethodCallHandler(nil) }
}
