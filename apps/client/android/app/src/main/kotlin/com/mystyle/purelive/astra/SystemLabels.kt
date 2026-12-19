package com.mystyle.purelive.astra

import android.app.NotificationManager
import android.content.Context
import android.os.Build

/** Static vocabulary only. Never persist a room, an alert body or an input. */
internal object SystemLabels {
    private const val CACHE = "astra-notice-language"
    private val alertKeys = listOf("开播提醒", "关注的主播", "{name} 开播了")
    @Volatile private var labels: Map<String,String>? = null

    operator fun get(key: String): String = labels?.get(key) ?: key

    // A scheduled live check may run before the UI engine exists.
    fun alert(context: Context, key: String): String {
        val current = labels
        if (current != null) return current[key] ?: key
        if (key !in alertKeys) return key
        return context.getSharedPreferences(CACHE, Context.MODE_PRIVATE).getString(key, key) ?: key
    }

    fun install(context: Context, input: Map<*,*>): Boolean {
        if (input.isEmpty() || input.size > 128) return false
        val next = mutableMapOf<String,String>()
        for ((key, value) in input) {
            if (key !is String || value !is String || value.isBlank() || value.length > 1024) continue
            if ("{count}" in key && "{count}" !in value || "{name}" in key && "{name}" !in value) continue
            next[key] = value
        }
        if (next.isEmpty() || next == labels) return false
        labels = next
        val prefs = context.getSharedPreferences(CACHE, Context.MODE_PRIVATE)
        val edit = prefs.edit()
        for (key in alertKeys) edit.putString(key, get(key))
        edit.apply()
        return true
    }

    // Rename only channels the user already has. Leave importance, sound,
    // permissions and the notification history unchanged.
    fun rename(context: Context, id: String, key: String) {
        if (Build.VERSION.SDK_INT < 26) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val existing = manager.getNotificationChannel(id) ?: return
        val name = get(key)
        if (existing.name.toString() != name) {
            existing.name = name
            manager.createNotificationChannel(existing)
        }
    }
}
