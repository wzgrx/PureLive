package com.mystyle.purelive

import android.net.Uri

/** Fixed public entry points for finite, isolated, read-only guest operations. */
internal object PublicGuestPagePolicy {
    fun entryOrigin(value: String?): String? = try { checkedEntryOrigin(value) } catch (_: Exception) { null }

    private fun checkedEntryOrigin(value: String?): String? {
        if (value == null || value.length > 4096) return null
        val uri = try { Uri.parse(value) } catch (_: Exception) { return null }
        if (uri.scheme != "https" || uri.userInfo != null || uri.port !in listOf(-1, 443) || uri.fragment != null) return null
        val path = uri.path.orEmpty()
        val allowed = when (uri.host) {
            "www.xiaohongshu.com" -> {
                val live = uri.query == null && (path == "/livelist" || Regex("/livestream/[0-9]{9,20}").matches(path))
                val video = (path == "/explore" || Regex("/explore/[0-9a-f]{24}").matches(path)) &&
                    uri.queryParameterNames.all { it in setOf("xsec_token", "xsec_source") } &&
                    uri.queryParameterNames.all { key ->
                        val values = uri.getQueryParameters(key)
                        values.size == 1 && values.single().length <= 1024
                    }
                live || video
            }
            "www.tiktok.com" -> uri.query == null && (path == "/explore" || path == "/live" ||
                Regex("/live/category/[a-z0-9_-]{1,64}").matches(path) ||
                Regex("/@[A-Za-z0-9_.]{1,24}/live").matches(path))
            "www.douyin.com" -> uri.query == null && (path in setOf("/discover", "/jingxuan") ||
                Regex("/video/[0-9]{1,20}").matches(path))
            "www.kuaishou.com" -> uri.query == null && (path == "/brilliant" ||
                Regex("/short-video/[A-Za-z0-9_-]{1,64}").matches(path))
            "www.instagram.com" -> uri.query == null && instagramPathAllowed(path)
            else -> false
        }
        return if (allowed) "https://${uri.host}" else null
    }

    private fun instagramPathAllowed(path: String): Boolean {
        val normalized = path.removeSuffix("/")
        if (normalized == "/explore" || normalized == "/popular") return true
        if (normalized.startsWith("/reel/")) return Regex("[A-Za-z0-9_-]{1,64}").matches(normalized.removePrefix("/reel/"))
        if (!normalized.startsWith("/popular/")) return false
        val keyword = normalized.removePrefix("/popular/")
        return keyword.isNotEmpty() && keyword.trim() == keyword && keyword.codePointCount(0, keyword.length) <= 128 &&
            keyword != "." && keyword != ".." && keyword.first().code != 0xfeff && keyword.last().code != 0xfeff &&
            keyword.none { it.code < 32 || it.code == 127 || it.code == 0xfeff || it.code in setOf(35, 37, 47, 63, 92) }
    }

    fun sameOrigin(value: String?, origin: String): Boolean {
        val uri = try { value?.let(Uri::parse) } catch (_: Exception) { null } ?: return false
        return try { uri.scheme == "https" && uri.userInfo == null && uri.port in listOf(-1, 443) &&
            "https://${uri.host}" == origin } catch (_: Exception) { false }
    }
}
