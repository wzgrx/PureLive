package com.mystyle.purelive.astra

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.view.View
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.TextView
import androidx.webkit.ProfileStore
import androidx.webkit.WebStorageCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

internal class AccountBrowserFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val site = (args as? Map<*, *>)?.get("site") as? String
        return AccountBrowser(context, messenger, viewId, site.orEmpty())
    }
}

private class AccountBrowser(
    context: Context, messenger: BinaryMessenger, viewId: Int, site: String
) : PlatformView {
    private val root = FrameLayout(context)
    private val bridge = MethodChannel(messenger, "astra/account/$viewId")
    private var browser: WebView? = null
    private var slot: String? = null
    private var disposed = false
    private var clearing = false
    private val hosts = when (site) {
        "bilibili" -> "passport.bilibili.com/login" to "api.bilibili.com"
        "douyu" -> "www.douyu.com/" to "www.douyu.com"
        "huya" -> "www.huya.com/" to "www.huya.com"
        "douyin" -> "live.douyin.com/" to "live.douyin.com"
        "kuaishou" -> "live.kuaishou.com/" to "live.kuaishou.com"
        "twitch" -> "www.twitch.tv/" to "www.twitch.tv"
        "yy" -> "www.yy.com/" to "www.yy.com"
        "soop" -> "www.sooplive.com/" to "www.sooplive.com"
        "xiaohongshu" -> "www.xiaohongshu.com/" to "www.xiaohongshu.com"
        else -> null
    }
    private val domain = hosts?.second?.substringAfter('.').orEmpty()
    private fun allowed(url: Uri) = domain.isNotEmpty() && url.scheme == "https" &&
        url.userInfo == null && url.port in listOf(-1,443) &&
        (url.host == domain || url.host?.endsWith(".$domain") == true)

    // These profiles are never used by the anonymous chat windows. Clear
    // before use as well as after disposal to cover an interrupted sign-in.
    private companion object { val occupied = mutableSetOf<String>() }

    init {
        bridge.setMethodCallHandler { call, reply ->
            val profile = slot
            val view = browser
            if (profile == null || view == null || disposed || hosts == null) {
                reply.error("not_ready", "Sign-in surface unavailable", null)
            } else try {
                when (call.method) {
                    "reload" -> { view.loadUrl("https://" + hosts.first); reply.success(null) }
                    "confirm" -> {
                        val location = Uri.parse(view.url.orEmpty())
                        if (!allowed(location)) {
                            reply.error("origin", "Complete sign-in first", null)
                        } else {
                            val manager = ProfileStore.getInstance().getOrCreateProfile(profile).cookieManager
                            val result = manager.getCookie("https://" + hosts.second + "/").orEmpty()
                            if (result.length in 1..32768) reply.success(result)
                            else reply.error("empty", "No current session", null)
                        }
                    }
                    else -> reply.notImplemented()
                }
            } catch (_: Exception) { reply.error("unavailable", "No current session", null) }
        }
        try {
            val key = (1..3).map { "astra-user-login-$it" }.firstOrNull { it !in occupied }
            if (hosts == null || key == null ||
                !WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE) ||
                !WebViewFeature.isFeatureSupported(WebViewFeature.DELETE_BROWSING_DATA)) {
                unavailable()
            } else {
                occupied.add(key)
                slot = key
                val profile = ProfileStore.getInstance().getOrCreateProfile(key)
                clearing = true
                WebStorageCompat.deleteBrowsingData(profile.webStorage) {
                    clearing = false
                    if (disposed) occupied.remove(key)
                    else try { open(context) } catch (_: Exception) { unavailable() }
                }
            }
        } catch (_: Exception) { clearing = false; unavailable() }
    }

    private fun unavailable() {
        root.removeAllViews()
        root.addView(TextView(root.context).apply {
            text = SystemLabels["系统 WebView 暂不支持独立登录。请返回使用其他登录方式。"]
            setPadding(40,40,40,40)
        })
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun open(context: Context) {
        val page = hosts ?: return
        val profile = slot ?: return
        val view = WebView(context)
        browser = view
        WebViewCompat.setProfile(view, profile)
        view.settings.apply {
            javaScriptEnabled = true
            allowContentAccess = false
            allowFileAccess = false
            domStorageEnabled = true
            javaScriptCanOpenWindowsAutomatically = false
            mediaPlaybackRequiresUserGesture = true
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            setSupportZoom(true)
            builtInZoomControls = true
            displayZoomControls = false
            useWideViewPort = true
            loadWithOverviewMode = true
        }
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                request.isForMainFrame && !allowed(request.url)
        }
        root.addView(view, FrameLayout.LayoutParams(-1,-1))
        view.loadUrl("https://" + page.first)
    }

    override fun getView(): View = root

    override fun dispose() {
        if (disposed) return
        disposed = true
        bridge.setMethodCallHandler(null)
        root.removeAllViews()
        val view = browser
        browser = null
        view?.stopLoading()
        view?.destroy()
        val key = slot ?: return
        slot = null
        if (view == null) {
            if (!clearing) occupied.remove(key)
            return
        }
        try {
            val profile = ProfileStore.getInstance().getOrCreateProfile(key)
            WebStorageCompat.deleteBrowsingData(profile.webStorage) { occupied.remove(key) }
        } catch (_: Exception) { occupied.remove(key) }
    }
}
