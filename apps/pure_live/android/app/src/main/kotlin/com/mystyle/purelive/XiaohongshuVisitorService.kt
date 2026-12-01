package com.mystyle.purelive

import android.annotation.SuppressLint
import android.app.Service
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.Process
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.Executor

/** A read-only visitor worker. Its WebView directory is independent of accounts. */
class XiaohongshuVisitorService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private var current: Job? = null
    private var browser: WebView? = null
    private var attached = false
    private val windows by lazy { getSystemService(WINDOW_SERVICE) as WindowManager }
    private val messenger = Messenger(Handler(Looper.getMainLooper()) { message ->
        if (message.sendingUid == Process.myUid()) when (message.what) {
            START -> start(message)
            CANCEL -> current?.let { if (message.data.getString("owner") == it.owner) finish(it, "cancelled", null) }
        }
        true
    })
    private class Job(val owner: String, val reply: Messenger) {
        val nonce = UUID.randomUUID().toString()
        var closing = false
        var timeout: Runnable? = null
        var cleanupTimeout: Runnable? = null
        var code: String? = null
        var body: String? = null
        var proxy = false
        var stage = "created"
        var networkCode = 0
        var documentScript: androidx.webkit.ScriptHandler? = null
    }
    override fun onBind(intent: Intent): IBinder? {
        if (Build.VERSION.SDK_INT < 28 || poisoned) return null
        try {
            if (!configured) {
                // This must be the first android.webkit call in the worker
                // process. No CookieManager or account plugin runs before it.
                WebView.setDataDirectorySuffix(PROFILE)
                configured = true
            }
        } catch (_: Exception) { return null }
        return messenger.binder
    }
    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun start(message: Message) {
        val data = message.data
        val owner = data.getString("owner") ?: return
        val reply = message.replyTo ?: return
        val run = Job(owner, reply)
        if (current != null || poisoned) { send(run, "busy", null); return }
        current = run
        val url = data.getString("url")
        val capture = data.getString("capture")
        val script = data.getString("script")
        val token = data.getBinder("window")
        val uri = url?.let(Uri::parse)
        if (owner.length > 100 || uri == null || !allowed(url) || uri.query != null || uri.fragment != null ||
            !(uri.path == "/livelist" || Regex("/livestream/[0-9]{9,20}").matches(uri.path.orEmpty())) ||
            capture == null || capture.length > 32768 || script == null || script.length > 65536 || token == null) {
            finish(run, "invalid", null); return
        }
        try {
            // The served capture script uses optional chaining (Chromium 80).
            // A changed desktop UA cannot add missing JavaScript syntax.
            val actualAgent = android.webkit.WebSettings.getDefaultUserAgent(this)
            val major = Regex("Chrome/([0-9]+)").find(actualAgent)?.groupValues?.get(1)?.toIntOrNull()
            if (major != null && major < 80) { finish(run, "unsupported", null); return }
            val view = WebView(this)
            browser = view
            view.visibility = View.VISIBLE; view.alpha = 0f
            view.isFocusable = false; view.isClickable = false
            view.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
            view.settings.apply {
                javaScriptEnabled = true; domStorageEnabled = true
                mediaPlaybackRequiresUserGesture = true
                userAgentString = USER_AGENT
                allowFileAccess = false; allowContentAccess = false
                javaScriptCanOpenWindowsAutomatically = false
            }
            val params = WindowManager.LayoutParams(1280, 900,
                WindowManager.LayoutParams.TYPE_APPLICATION_PANEL,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                    WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
                PixelFormat.TRANSLUCENT).apply {
                this.token = token; gravity = Gravity.TOP or Gravity.START
                title = "PureLive visitor"
            }
            windows.addView(view, params)
            attached = true
            view.addJavascriptInterface(object {
                @JavascriptInterface fun started(nonce: String) {
                    if (nonce == run.nonce) main.post { if (current === run && !run.closing) run.stage = "script" }
                }
                @JavascriptInterface fun deliver(value: String, nonce: String) {
                    if (nonce != run.nonce) return
                    if (value.length > MAX_REPLY) { main.post { finish(run, "invalid", null) }; return }
                    main.post {
                        if (current !== run || run.closing || !allowed(view.url)) return@post
                        try {
                            val decoded = JSONObject(value)
                            if (decoded.optBoolean("ok")) finish(run, null, value)
                            else finish(run, "failed", null)
                        } catch (_: Exception) { finish(run, "invalid", null) }
                    }
                }
                @JavascriptInterface fun cleaned(ok: Boolean, nonce: String) {
                    if (nonce != run.nonce) return
                    main.post { if (current === run && run.closing) clearBrowserStorage(run, ok) }
                }
            }, BRIDGE)
            val job = """(function(){if(window.__pureLiveProcessJob)return;window.__pureLiveProcessJob=true;
                window.$BRIDGE.started(${JSONObject.quote(run.nonce)});
                $capture
                (async function(){try{const value=await(async function(){$script})();
                const body=JSON.stringify({ok:true,value});
                window.$BRIDGE.deliver(body.length<=$MAX_REPLY?body:JSON.stringify({ok:false}),${JSONObject.quote(run.nonce)});
                }catch(_){window.$BRIDGE.deliver(JSON.stringify({ok:false}),${JSONObject.quote(run.nonce)});}})();})();""".trimIndent()
            val early = WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT) && !data.getBoolean("lateInjection")
            if (early) run.documentScript = WebViewCompat.addDocumentStartJavaScript(view, job, setOf(ORIGIN))
            view.webViewClient = object : WebViewClient() {
                override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
                    if (current === run && !run.closing) run.stage = "load_started"
                    if (!early && current === run && !run.closing && allowed(url)) view.evaluateJavascript(job, null)
                }
                override fun onPageFinished(view: WebView, url: String) {
                    if (!early && current === run && !run.closing && allowed(url)) view.evaluateJavascript(job, null)
                }
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                    request.isForMainFrame && !allowed(request.url.toString())
                override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                    if (request.isForMainFrame) {
                        run.networkCode = error.errorCode
                        finish(run, "network", null)
                    }
                }
                override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                    finish(run, "failed", null); return true
                }
            }
            run.timeout = Runnable { finish(run, "timeout", null) }.also { main.postDelayed(it, 29000) }
            val proxy = data.getString("proxy")
            if (proxy != null) {
                if (proxy.length > 300 || !Regex("[a-zA-Z0-9.\\[\\]:_-]+:[0-9]{1,5}").matches(proxy) ||
                    !WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
                    finish(run, "proxy", null); return
                }
                run.proxy = true
                ProxyController.getInstance().setProxyOverride(
                    ProxyConfig.Builder().addProxyRule(proxy).build(), Executor { main.post(it) }
                ) { if (current === run && !run.closing) loadVisitorPage(run, view, url) }
            } else loadVisitorPage(run, view, url)
        } catch (_: Exception) { finish(run, "failed", null) }
    }
    private fun loadVisitorPage(run: Job, view: WebView, url: String) {
        try {
            // A cancelled or interrupted previous process must not confer a
            // retained guest session on the next job. These APIs operate only
            // after this process selected its independent data directory.
            WebStorage.getInstance().deleteAllData()
            CookieManager.getInstance().removeAllCookies {
                if (current !== run || run.closing) return@removeAllCookies
                try {
                    CookieManager.getInstance().flush()
                    run.stage = "load_requested"
                    view.loadUrl(url)
                } catch (_: Exception) { finish(run, "failed", null) }
            }
        } catch (_: Exception) { finish(run, "failed", null) }
    }
    private fun allowed(value: String?): Boolean {
        val uri = value?.let(Uri::parse) ?: return false
        return uri.scheme == "https" && uri.host == "www.xiaohongshu.com" &&
            uri.userInfo == null && uri.port in listOf(-1, 443)
    }
    private fun finish(run: Job, code: String?, body: String?) {
        if (current !== run || run.closing) return
        run.closing = true; run.code = code; run.body = body
        run.timeout?.let(main::removeCallbacks)
        run.cleanupTimeout = Runnable { complete(run, false) }.also { main.postDelayed(it, 3000) }
        val view = browser
        if (view == null || !allowed(view.url)) { clearBrowserStorage(run, true); return }
        // Only this anonymous page's origin is cleared. The account process
        // has a different data suffix and never receives this operation.
        val script = """(async function(){try{
            localStorage.clear();sessionStorage.clear();
            if(window.caches)for(const key of await caches.keys())await caches.delete(key);
            if(window.indexedDB&&typeof indexedDB.databases==='function'){
                for(const db of await indexedDB.databases())if(db.name)await new Promise(function(resolve,reject){
                    const r=indexedDB.deleteDatabase(db.name);r.onsuccess=resolve;r.onerror=reject;r.onblocked=reject;
                });
            }
            window.$BRIDGE.cleaned(true,${JSONObject.quote(run.nonce)});
            }catch(_){window.$BRIDGE.cleaned(false,${JSONObject.quote(run.nonce)});}})();""".trimIndent()
        try {
            // Retire the platform's page before deleting its databases. An
            // active SDK can otherwise keep IndexedDB connections open and
            // block deletion indefinitely. The blank cleanup document has
            // only our fixed script and the same isolated visitor origin.
            run.documentScript?.remove()
            view.stopLoading()
            view.webViewClient = WebViewClient()
            view.loadDataWithBaseURL(ORIGIN, "<html><body><script>$script</script></body></html>", "text/html", "UTF-8", null)
        } catch (_: Exception) { clearBrowserStorage(run, false) }
    }
    private fun clearBrowserStorage(run: Job, pageCleared: Boolean) {
        if (current !== run || !run.closing) return
        try {
            // Stop all page scripts before clearing storage, so a late SDK
            // callback cannot recreate a visitor cookie after the wipe.
            disposeView()
            // CookieManager and WebStorage belong exclusively to this process's
            // PROFILE directory. Never use these in the application's process.
            WebStorage.getInstance().deleteAllData()
            CookieManager.getInstance().removeAllCookies {
                if (current !== run) return@removeAllCookies
                try {
                    CookieManager.getInstance().flush()
                    disposeView()
                    if (run.proxy) ProxyController.getInstance().clearProxyOverride(Executor { main.post(it) }) {
                        complete(run, pageCleared)
                    } else complete(run, pageCleared)
                } catch (_: Exception) { complete(run, false) }
            }
        } catch (_: Exception) { complete(run, false) }
    }
    private fun complete(run: Job, clean: Boolean) {
        if (current !== run) return
        current = null
        run.cleanupTimeout?.let(main::removeCallbacks)
        disposeView()
        if (!clean) poisoned = true
        android.util.Log.i("PureLiveXhsGuest", "backend=process cleanup=$clean code=${run.code ?: "ok"}")
        send(run, if (clean) run.code else "cleanup", if (clean) run.body else null)
    }
    private fun send(run: Job, code: String?, body: String?) {
        try { run.reply.send(Message.obtain(null, RESULT).apply { data = Bundle().apply {
            putString("owner", run.owner); putString("code", code); putString("body", body)
            putString("stage", run.stage); putInt("network_code", run.networkCode)
        } }) } catch (_: Exception) { stopSelf() }
    }
    private fun disposeView() {
        browser?.let { view ->
            try { view.stopLoading() } catch (_: Exception) { }
            if (attached) try { windows.removeViewImmediate(view) } catch (_: Exception) { }
            attached = false
            try { view.removeJavascriptInterface(BRIDGE); view.destroy() } catch (_: Exception) { }
        }
        browser = null
    }
    override fun onUnbind(intent: Intent): Boolean { stopSelf(); return false }
    override fun onDestroy() {
        current?.timeout?.let(main::removeCallbacks)
        current?.cleanupTimeout?.let(main::removeCallbacks)
        disposeView()
        super.onDestroy()
    }
    companion object {
        const val START = 1
        const val CANCEL = 2
        const val RESULT = 3
        private var configured = false
        private var poisoned = false
        private const val PROFILE = "purelive_xiaohongshu_process_visitor"
        private const val MAX_REPLY = 240 * 1024
        private const val ORIGIN = "https://www.xiaohongshu.com"
        private const val BRIDGE = "PureLiveXhsProcess"
        private const val USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    }
}
