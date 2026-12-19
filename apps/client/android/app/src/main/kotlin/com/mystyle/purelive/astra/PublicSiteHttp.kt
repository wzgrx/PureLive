package com.mystyle.purelive.astra

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import okhttp3.Call
import okhttp3.Callback
import okhttp3.CookieJar
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Proxy
import java.util.concurrent.TimeUnit

/** Engine-scoped public directory reads. No persisted cookies or HTTP redirects. */
internal class PublicSiteHttp(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "astra/site_http")
    private val main = Handler(Looper.getMainLooper())
    private val client = OkHttpClient.Builder()
        .cookieJar(CookieJar.NO_COOKIES)
        .followRedirects(false)
        .followSslRedirects(false)
        .retryOnConnectionFailure(false)
        .connectTimeout(5, TimeUnit.SECONDS)
        .readTimeout(7, TimeUnit.SECONDS)
        .callTimeout(9, TimeUnit.SECONDS)
        .build()
    private data class Exchange(val call: Call, val result: MethodChannel.Result)
    private val active = mutableMapOf<Long, Exchange>()

    init {
        channel.setMethodCallHandler { method, reply ->
            when (method.method) {
                "cancel" -> {
                    (method.arguments as? Number)?.toLong()?.let(::cancel)
                    reply.success(null)
                }
                "read" -> {
                    if (active.size >= 16) {
                        reply.error("busy", "Too many pending reads", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val id = requireNotNull(method.argument<Number>("id")).toLong()
                        val limit = requireNotNull(method.argument<Number>("max")).toInt()
                        require(id > 0 && id !in active && limit in 1..8388608)
                        val raw = requireNotNull(method.argument<String>("url"))
                        require(raw.length <= 8192)
                        val uri = requireNotNull(raw.toHttpUrlOrNull())
                        require(uri.isHttps && uri.port == 443 && uri.fragment == null &&
                            uri.username.isEmpty() && uri.password.isEmpty())
                        val payload = method.argument<ByteArray>("payload")
                        val kick = uri.host == "kick.com"
                        when (uri.host) {
                            "kick.com" -> require(payload == null && (uri.encodedPath in kickPages ||
                                kickProfile.matches(uri.encodedPath)))
                            "live-room.xiaohongshu.com" -> require(payload == null && uri.encodedPath in redPages)
                            "gql.twitch.tv" -> require(payload != null && payload.size in 1..262144 &&
                                uri.encodedPath == "/gql" && uri.query == null)
                            else -> throw IllegalArgumentException()
                        }
                        val request = Request.Builder().url(uri)
                        val headers = method.argument<Map<String,String>>("headers").orEmpty()
                        for ((name, value) in headers) {
                            require(name in fields && value.length <= 1024)
                            request.header(name, value)
                        }
                        if (payload != null) {
                            request.post(payload.toRequestBody("application/json; charset=utf-8".toMediaType()))
                        }
                        val host = method.argument<String>("proxy")
                        val port = method.argument<Number>("port")?.toInt()
                        val proxy = if (host == null && port == null) {
                            Proxy.NO_PROXY
                        } else {
                            require(host != null && host.length in 1..253 && port != null && port in 1..65535)
                            Proxy(Proxy.Type.HTTP, InetSocketAddress.createUnresolved(host, port))
                        }
                        val call = client.newBuilder().proxy(proxy).build().newCall(request.build())
                        active[id] = Exchange(call, reply)
                        try {
                            call.enqueue(listener(id, limit, kick))
                        } catch (error: RuntimeException) {
                            active.remove(id)
                            throw error
                        }
                    } catch (_: RuntimeException) {
                        reply.error("invalid", "Invalid public request", null)
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    private fun listener(id: Long, limit: Int, kick: Boolean) = object : Callback {
        override fun onFailure(call: Call, e: IOException) {
            finish(id, call, error = if (call.isCanceled()) "cancelled" else "network")
        }

        override fun onResponse(call: Call, response: Response) {
            try {
                response.use { res ->
                    if (res.code != 200) {
                        finish(id, call, status = res.code)
                        return
                    }
                    if (kick && res.protocol != Protocol.HTTP_2) {
                        finish(id, call, error = "protocol")
                        return
                    }
                    val body = requireNotNull(res.body)
                    if (body.contentLength() > limit) {
                        finish(id, call, error = "large")
                        return
                    }
                    val output = ByteArrayOutputStream(minOf(16384, limit))
                    val input = body.byteStream()
                    val buffer = ByteArray(16384)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (count > limit - output.size()) {
                            finish(id, call, error = "large")
                            return
                        }
                        output.write(buffer, 0, count)
                    }
                    finish(id, call, status = res.code, bytes = output.toByteArray())
                }
            } catch (_: IOException) {
                finish(id, call, error = "network")
            } catch (_: RuntimeException) {
                finish(id, call, error = "invalid")
            }
        }
    }

    private fun finish(id: Long, call: Call, status: Int = 0, bytes: ByteArray? = null, error: String? = null) {
        main.post {
            val owner = active[id] ?: return@post
            if (owner.call !== call) return@post
            active.remove(id)
            if (error == null) owner.result.success(mapOf("status" to status, "body" to bytes))
            else owner.result.error(error, "Public read failed", null)
        }
    }

    private fun cancel(id: Long) {
        val item = active.remove(id) ?: return
        item.call.cancel()
        item.result.error("cancelled", "Request ended", null)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        active.keys.toList().forEach(::cancel)
        client.connectionPool.evictAll()
    }

    private companion object {
        val kickPages = setOf("/api/v1/categories", "/api/v1/subcategories", "/stream/livestreams/en", "/api/search")
        val kickProfile = Regex("/api/v2/channels/[A-Za-z0-9_-]{1,100}")
        val redPages = setOf("/api/sns/red/live/web/feed/category", "/api/sns/red/live/web/feed/v1/squarefeed")
        val fields = setOf("user-agent", "accept", "origin", "referer", "device-id", "client-id",
            "content-type", "accept-language")
    }
}
