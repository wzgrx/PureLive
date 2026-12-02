package com.mystyle.purelive

import android.net.Uri
import android.webkit.CookieManager
import org.json.JSONObject

/** A finite capability returned by our own anonymous page, never an account jar. */
internal object PublicGuestTransport {
    fun attach(body: String, origin: String, cookies: CookieManager): String {
        if (origin != "https://www.tiktok.com") return body
        val envelope = JSONObject(body)
        val value = envelope.optJSONObject("value") ?: return body
        val kind = value.optString("kind")
        if (kind != "bootstrap" && kind != "native_request") return body
        val location = value.optString("location")
        require(location.length <= 16384)
        val uri = Uri.parse(location)
        require(uri.userInfo == null && uri.fragment == null && uri.port in setOf(-1, 443))
        val socket = kind == "bootstrap" && uri.scheme == "wss" &&
            uri.host in setOf("webcast-ws.us.tiktok.com", "webcast-ws.eu.tiktok.com", "webcast-ws.tiktok.com") &&
            uri.path == "/webcast/im/ws_proxy/ws_reuse_supplement/"
        val read = kind == "native_request" && uri.scheme == "https" &&
            uri.host in setOf("www.tiktok.com", "webcast.us.tiktok.com", "webcast.eu.tiktok.com", "webcast.tiktok.com") &&
            uri.path in setOf("/webcast/feed/", "/webcast/feed/drawer_tabs/")
        require(socket || read)
        // CookieManager applies the actual target's host/path/Secure rules and
        // includes HttpOnly visitor cookies hidden from document.cookie.
        val target = uri.buildUpon().scheme("https").clearQuery().build().toString()
        val applicable = cookies.getCookie(target).orEmpty()
        val owner = cookies.getCookie("https://www.tiktok.com/").orEmpty()
        val account = Regex("(?:^|;)\\s*(?:sessionid|sessionid_ss|sid_tt|sid_guard)\\s*=", RegexOption.IGNORE_CASE)
        require(applicable.length <= 16384 && !applicable.contains('\r') && !applicable.contains('\n'))
        require(!account.containsMatchIn(applicable) && !account.containsMatchIn(owner))
        val headers = value.optJSONObject("headers") ?: JSONObject().also { value.put("headers", it) }
        headers.put("cookie", applicable)
        return envelope.toString()
    }
}
