package com.mystyle.purelive.astra

import android.annotation.SuppressLint
import android.app.Activity
import android.net.Uri
import android.view.View
import android.view.ViewGroup
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.ProfileStore
import androidx.webkit.WebStorageCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.FlutterInjector
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import org.json.JSONTokener
import java.io.ByteArrayInputStream

/** Bounded, separate visitor profiles. No general URL, script or cookie bridge. */
internal class VisitorPages(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "astra/public-visitor")
    private val views = mutableMapOf<String, Pair<String, WebView>>()
    private val slots = (1..6).map { "astra-public-xhs-" + it }
    private val busy = mutableSetOf<String>()
    private val mainErrors = mutableMapOf<String,Int>()
    private val opening = mutableMapOf<String, String>()
    private var disposed = false
    private val origin = "https://www.xiaohongshu.com"
    private val videoScript by lazy {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/guest/public_videos.js")
        activity.assets.open(key).bufferedReader(Charsets.UTF_8).use { it.readText() }
    }
    private val baiduDirectory by lazy {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/guest/baidu_live.js")
        activity.assets.open(key).bufferedReader(Charsets.UTF_8).use { it.readText() }
    }
    private val liveDirectory by lazy {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/guest/tiktok_live.js")
        activity.assets.open(key).bufferedReader(Charsets.UTF_8).use { it.readText() }
    }
    private val publicText by lazy {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/guest/room_text.js")
        activity.assets.open(key).bufferedReader(Charsets.UTF_8).use { it.readText() }
    }
    private val script by lazy {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/guest/xhs.js")
        activity.assets.open(key).bufferedReader(Charsets.UTF_8).use { it.readText() }
    }

    init {
        channel.setMethodCallHandler { call, reply ->
            val id = call.argument<String>("id").orEmpty()
            if (disposed || !id.matches(Regex("[0-9]{1,20}"))) {
                reply.error("invalid","Invalid visitor session",null)
            } else when (call.method) {
                "start" -> start(id,call,reply)
                "read" -> read(id,reply)
                "end" -> { release(id); reply.success(null) }
                else -> reply.notImplemented()
            }
        }
    }

    private fun videoPage(site: String, key: String): String? {
        val directory = key.isEmpty()
        val slug = key.matches(Regex("[a-zA-Z0-9_-]{1,96}"))
        return when (site) {
            "douyu" -> if (directory) "https://v.douyu.com/"
                else if (key.matches(Regex("[a-zA-Z0-9]{1,64}"))) "https://v.douyu.com/show/$key" else null
            "douyin" -> if (directory) "https://www.douyin.com/jingxuan"
                else if (key.matches(Regex("[1-9][0-9]{0,22}"))) "https://www.douyin.com/video/$key" else null
            "kuaishou" -> if (directory) "https://www.kuaishou.com/brilliant"
                else if (slug) "https://www.kuaishou.com/short-video/$key" else null
            "xiaohongshu" -> if (directory) "https://www.xiaohongshu.com/explore"
                else if (key.matches(Regex("[a-fA-F0-9]{24}"))) "https://www.xiaohongshu.com/explore/$key" else null
            "instagram" -> if (directory) "https://www.instagram.com/explore/"
                else if (slug) "https://www.instagram.com/reel/$key/" else null
            "tiktok" -> if (directory) "https://www.tiktok.com/explore" else {
                val match = Regex("([a-zA-Z0-9_][a-zA-Z0-9._]{0,23})~([1-9][0-9]{0,21})").matchEntire(key)
                    ?: return null
                val user = match.groupValues[1]
                if (user.endsWith(".")) null else "https://www.tiktok.com/@$user/video/" + match.groupValues[2]
            }
            else -> null
        }
    }

    // Keep scoped category names intact, including Unicode and literal dots.
    private fun liveCategory(code: String): Boolean {
        if (code.isEmpty()) return true
        val scope = code.substringBefore('.')
        if (scope !in setOf("gaming", "lifestyle", "action")) return false
        if (scope == code) return true
        val name = code.substringAfter('.')
        return name.trim() == name && name != "." && name != ".." &&
            name.codePointCount(0, name.length) in 1..128 &&
            name.none { it in "/\\%?#" || it.code < 32 || it.code == 127 }
    }

    private fun start(id: String, call: MethodCall, reply: MethodChannel.Result) {
        val room = call.argument<String>("room")
        val broadcast = call.argument<String>("broadcast")
        val category = call.argument<String>("category")
        val cursor = call.argument<String>("cursor").orEmpty()
        val site = call.argument<String>("site") ?: "xiaohongshu"
        val videoSite = call.argument<String>("videoSite").orEmpty()
        val identity = call.argument<String>("identity").orEmpty()
        val video = if (site == "videos") videoPage(videoSite,identity) else null
        val catalog = (site == "tiktok" || site == "baidulive") && room == null
        val valid = when (site) {
            "videos" -> room == null && category == null && video != null
            "xiaohongshu" -> room == null || room.matches(Regex("[1-9][0-9]{0,19}"))
            "baidulive" -> room == null && category != null && category.matches(Regex("[a-z][a-z0-9_]{0,31}"))
            "tiktok" -> if (room == null) category != null && liveCategory(category)
                else category == null && room.matches(Regex("[a-zA-Z0-9_][a-zA-Z0-9._]{0,23}")) && !room.endsWith(".")
            "jdlive" -> room != null && room.matches(Regex("[1-9][0-9]{4,17}"))
            else -> false
        }
        if (!valid ||
            (broadcast != null && (site != "tiktok" || room == null || !broadcast.matches(Regex("[1-9][0-9]{14,24}")))) ||
            (!catalog && category != null && !category.matches(Regex("[0-9]{1,8}"))) ||
            cursor.length > 128 || views.containsKey(id) || opening.containsKey(id)) {
            reply.error("invalid","Invalid public page",null)
            return
        }
        val slot = slots.firstOrNull { it !in busy }
        if (slot == null) { reply.error("busy","All visitor windows in use",null); return }
        try {
            if (!listOf(WebViewFeature.MULTI_PROFILE, WebViewFeature.DOCUMENT_START_SCRIPT,
                    WebViewFeature.DELETE_BROWSING_DATA).all { WebViewFeature.isFeatureSupported(it) }) {
                reply.error("unsupported","Isolated WebView profiles unavailable",null)
                return
            }
            val data = JSONObject().put("room",room).put("category",category).put("cursor",cursor)
            if (broadcast != null) data.put("broadcast",broadcast)
            if (video != null) data.put("videoSite",videoSite).put("identity",identity)
            val page = when (site) {
                "videos" -> requireNotNull(video)
                "baidulive" -> "https://live.baidu.com/"
                "tiktok" -> when {
                    room != null -> "https://www.tiktok.com/@$room/live"
                    category.isNullOrEmpty() -> "https://www.tiktok.com/live"
                    else -> Uri.parse("https://www.tiktok.com/live/category/").buildUpon()
                        .appendPath(category.substringBefore('.')).apply {
                            if ('.' in category) appendPath(category.substringAfter('.'))
                        }.build().toString()
                }
                "jdlive" -> "https://lives.jd.com/#/$room"
                else -> if (room == null) "$origin/livelist" else "$origin/livestream/$room"
            }
            val source = when {
                video != null -> videoScript
                site == "baidulive" -> baiduDirectory
                catalog -> liveDirectory
                site == "xiaohongshu" -> script
                else -> publicText
            }
            val observer = source.replace("__VISITOR_TASK__", data.put("site",site).toString())
            busy.add(slot)
            opening[id] = slot
            clear(slot) {
                if (opening.remove(id) != slot || disposed || activity.isFinishing || activity.isDestroyed) {
                    busy.remove(slot)
                    reply.error("cancelled","Page closed",null)
                    return@clear
                }
                try {
                    open(slot,id,page,observer)
                    reply.success(null)
                } catch (_: Throwable) {
                    if (views.containsKey(id)) release(id) else busy.remove(slot)
                    reply.error("unavailable","Public page unavailable",null)
                }
            }
        } catch (_: Throwable) {
            opening.remove(id)
            busy.remove(slot)
            reply.error("unsupported","WebView runtime unavailable",null)
        }
    }

    private fun clear(slot: String, done: () -> Unit) {
        val storage = ProfileStore.getInstance().getOrCreateProfile(slot).webStorage
        WebStorageCompat.deleteBrowsingData(storage) { done() }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun open(slot: String, id: String, page: String, observer: String) {
        val view = WebView(activity)
        views[id] = Pair(slot,view)
        WebViewCompat.setProfile(view,slot)
        view.isFocusable = false
        view.isFocusableInTouchMode = false
        view.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        view.alpha = 0f
        // The directory uses the same 1280 x 900 layout as the other
        // clients. The native view is measured in physical pixels. Avoid
        // collapsing that surface to a phone-sized desktop feed at high DPI.
        val liveDirectoryPage = page == "https://www.tiktok.com/live" ||
            page.startsWith("https://www.tiktok.com/live/category/")
        if (liveDirectoryPage) view.setInitialScale(100)
        view.settings.apply {
            if (liveDirectoryPage) useWideViewPort = true
            allowContentAccess = false
            allowFileAccess = false
            domStorageEnabled = true
            javaScriptEnabled = true
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            mediaPlaybackRequiresUserGesture = true
            // Hidden live chat needs text and events only. Keep directory
            // images enabled for cover discovery and lazy-loading.
            if (page.startsWith("$origin/livestream/")) loadsImagesAutomatically = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            userAgentString = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/139.0.0.0 Safari/537.36"
        }
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(browser: WebView, request: WebResourceRequest): Boolean =
                request.isForMainFrame && !permitted(request.url, page)

            override fun shouldInterceptRequest(browser: WebView, request: WebResourceRequest): WebResourceResponse? {
                val uri = request.url
                if (request.isForMainFrame && !permitted(uri,page,resource=true) ||
                    uri.scheme == "https" && uri.path.orEmpty().lowercase()
                        .matches(Regex(".*\\.(m3u8|flv|mp4|m4s|ts|aac)"))) {
                    return WebResourceResponse("text/plain","utf-8", ByteArrayInputStream(ByteArray(0)))
                }
                return null
            }

            override fun onReceivedHttpError(browser: WebView, request: WebResourceRequest,
                                             errorResponse: WebResourceResponse) {
                if (request.isForMainFrame && views[id]?.second === browser && permitted(request.url,page,resource=true)) {
                    mainErrors[id] = errorResponse.statusCode
                }
            }

            override fun onRenderProcessGone(browser: WebView, detail: RenderProcessGoneDetail): Boolean {
                release(id)
                return true
            }
        }
        WebViewCompat.addDocumentStartJavaScript(view,observer,setOf("https://" + Uri.parse(page).host))
        val root = activity.findViewById<ViewGroup>(android.R.id.content)
        root.addView(view,0,ViewGroup.LayoutParams(1280,900))
        view.measure(View.MeasureSpec.makeMeasureSpec(1280,View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(900,View.MeasureSpec.EXACTLY))
        view.layout(0,0,1280,900)
        view.loadUrl(page)
    }

    private val pathSeparator = Regex("%(?:2f|5c)", RegexOption.IGNORE_CASE)
    private val gameSpace = Regex("[\\s\\p{Z}]+")

    private fun visitPath(uri: Uri): String {
        val path = uri.path.orEmpty().removeSuffix("/")
        return when {
            path.startsWith("/live/category/gaming/") -> path.replace(gameSpace, "_")
            path.startsWith("/@") && path.endsWith("/live") -> path.lowercase()
            else -> path
        }
    }

    private fun permitted(uri: Uri, page: String, resource: Boolean = false): Boolean {
        val expected = Uri.parse(page)
        if (uri.scheme != "https" || uri.host != expected.host || uri.port != -1 ||
            uri.userInfo != null) return false
        val route = expected.path.orEmpty()
        if (expected.host == "www.tiktok.com" &&
            (route == "/live" || route.startsWith("/live/category/") ||
                route.startsWith("/@") && route.endsWith("/live"))) {
            if (pathSeparator.containsMatchIn(uri.encodedPath.orEmpty())) return false
            return visitPath(uri) == visitPath(expected)
        }
        if (uri.path != expected.path) return false
        // A network request omits the fragment. Navigation must keep
        // the exact JD broadcast, including after a canonical redirect.
        val room = expected.fragment ?: return true
        val hash = uri.fragment ?: return resource
        val path = hash.substringBefore('?').substringBefore('&')
        return path == room || path == "$room/" || path == "$room/live"
    }

    private fun read(id: String, reply: MethodChannel.Result) {
        mainErrors[id]?.let {
            reply.error("pageStatus", "Guest page unavailable", it)
            return
        }
        val view = views[id]?.second
        if (view == null) { reply.error("closed","Page ended",null); return }
        try {
            view.evaluateJavascript("window.__astraPublicItems ? window.__astraPublicItems() : ''") { result ->
                if (views[id]?.second !== view) {
                    reply.error("closed","Page ended",null)
                    return@evaluateJavascript
                }
                val item = try { JSONTokener(result).nextValue() as? String } catch (_: Exception) { null }
                if (item != null && item.length > 2097152) {
                    reply.error("oversize","Response too large",null)
                } else {
                    reply.success(item.orEmpty())
                }
            }
        } catch (_: Exception) { reply.error("closed","Page ended",null) }
    }

    private fun release(id: String) {
        opening.remove(id)
        mainErrors.remove(id)
        val (slot, view) = views.remove(id) ?: return
        runCatching { (view.parent as? ViewGroup)?.removeView(view) }
        runCatching { view.stopLoading() }
        runCatching { view.destroy() }
        // A failed clear retires this slot, never falls back to the main profile.
        runCatching { clear(slot) { busy.remove(slot) } }
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        opening.clear()
        views.keys.toList().forEach { release(it) }
    }
}
