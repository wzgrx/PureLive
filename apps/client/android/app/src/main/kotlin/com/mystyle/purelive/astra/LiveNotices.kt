package com.mystyle.purelive.astra

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.abs

// The activity and the scheduled service run in the same process. Neither
// the selection snapshot nor its transition history contains account data.
internal object LiveNotices {
    private const val group = "live-start-v1"
    private const val job = 630032
    private const val gap = 15 * 60 * 1000L
    private const val selected = "selection"
    var visible = false
    private fun state(context: Context) =
        context.getSharedPreferences("astra-live-notices", Context.MODE_PRIVATE)
    private fun manager(context: Context) =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    fun allowed(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED) return false
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false
        return Build.VERSION.SDK_INT < 26 ||
            manager(context).getNotificationChannel(group)?.importance != NotificationManager.IMPORTANCE_NONE
    }

    private fun channel(context: Context) {
        if (Build.VERSION.SDK_INT >= 26) {
            manager(context).createNotificationChannel(NotificationChannel(
                group, "开播提醒", NotificationManager.IMPORTANCE_DEFAULT))
        }
    }

    fun revision(context: Context): Long = state(context).getLong("revision", 0L)
    fun active(context: Context) = !visible && state(context).getBoolean("enabled", false) &&
        state(context).getBoolean("background", false) && allowed(context)

    private fun keys(rooms: JSONArray): Set<String> {
        val keys = linkedSetOf<String>()
        for (i in 0 until rooms.length()) {
            val r = JSONObject(rooms.getString(i))
            keys.add(r.getString("platform") + ":" + r.getString("roomId"))
        }
        return keys
    }

    fun configure(context: Context, values: Map<*, *>): Boolean {
        val prefs = state(context)
        val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
        val enabled = values["enabled"] == true
        val background = enabled && values["background"] == true
        val rooms = JSONArray()
        if (enabled) (values["rooms"] as? List<*>)?.filterIsInstance<String>()?.forEach {
            if (it.length <= 4096) rooms.put(it)
        }
        val members = keys(rooms)
        val previous = prefs.getStringSet("members", emptySet()).orEmpty()
        val snapshot=rooms.toString()
        val changes = prefs.edit()
        for (key in previous - members) {
            changes.remove("state:$key").remove("open:$key")
            manager(context).cancel(key, job)
        }
        if (members != previous || snapshot!=prefs.getString(selected,"[]") ||
            enabled != prefs.getBoolean("enabled",false) ||
            background != prefs.getBoolean("background",false)) {
            changes.putLong("revision", revision(context)+1)
        }
        changes.putBoolean("enabled",enabled).putBoolean("background",background)
            .putStringSet("members",members).putString(selected,snapshot).apply()
        (values["baseline"] as? List<*>)?.filterIsInstance<Map<*,*>>()?.forEach { sample ->
            val key = sample["key"] as? String
            if (key != null && key in members && !prefs.contains("state:$key")) observe(context,sample)
        }
        if (!background || members.isEmpty() || !allowed(context)) {
            scheduler.cancel(job)
            return !enabled || allowed(context)
        }
        channel(context)
        if (Build.VERSION.SDK_INT >= 24 && scheduler.getPendingJob(job) != null) return true
        val info = JobInfo.Builder(job, ComponentName(context, LiveNoticeJob::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPeriodic(gap).setPersisted(true).build()
        return scheduler.schedule(info) == JobScheduler.RESULT_SUCCESS
    }

    fun slice(context: Context): List<String> {
        val prefs = state(context)
        val list = JSONArray(prefs.getString(selected, "[]"))
        if (list.length() == 0) return emptyList()
        val first = prefs.getInt("offset",0).coerceAtLeast(0) % list.length()
        val size = minOf(20,list.length())
        prefs.edit().putInt("offset",(first+size)%list.length()).apply()
        return List(size) { i -> list.getString((first+i)%list.length()) }
    }

    fun observe(context: Context, row: Map<*, *>, oldest: Long = Long.MAX_VALUE) {
        val key = row["key"] as? String ?: return
        val status = row["state"] as? String ?: return
        if (status !in setOf("live","replay","offline")) return
        val prefs = state(context)
        if (key !in prefs.getStringSet("members",emptySet()).orEmpty()) return
        val old = prefs.getString("state:$key",null)?.let { JSONObject(it) }
        if (old != null && old.optLong("at") > oldest) return
        val now = System.currentTimeMillis()
        val live = status == "live"
        val prior = old?.optBoolean("live") == true
        val start = (row["start"] as? Number)?.toLong()?.takeIf { it in 1L..now } ?: 0L
        val before = old?.optLong("start") ?: 0L
        val ended = old?.optLong("ended") ?: 0L
        val previousId = old?.optString("session").orEmpty()
        val id = row["session"] as? String ?: ""
        val newSession = id.isNotEmpty() && previousId.isNotEmpty() && previousId != id
        val sameStart = start>0 && before>0 && abs(start-before)<=120000L
        val report = live && old != null && when {
            newSession -> true
            prior -> before>0 && start-before>gap
            sameStart -> false
            else -> ended == 0L || now-ended>=gap
        }
        val baseline = JSONObject().put("live",live).put("at",now)
            .put("start",if (!live || !report && before>0) before else start)
            .put("ended",if(live) 0L else if(prior) now else ended)
            .put("session",if (live) id else previousId)
        prefs.edit().putString("state:$key",baseline.toString()).apply()
        if(!live) {
            if(prior) {
                manager(context).cancel(key,job)
                prefs.edit().remove("open:$key").apply()
            }
            return
        }
        if (!report || row["quiet"]==true || !allowed(context)) return
        channel(context)
        val receipt=UUID.randomUUID().toString()
        val open=Intent(context,MainActivity::class.java)
            .setAction(context.packageName+".notice."+receipt)
            .putExtra("astra-room",key)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pending=PendingIntent.getActivity(context,job,open,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
        val name=(row["nick"] as? String)?.take(80).orEmpty().ifBlank { "关注的主播" }
        val message=NotificationCompat.Builder(context,group)
            .setSmallIcon(R.drawable.ic_live_notice).setContentTitle(name+" 开播了")
            .setContentText((row["title"] as? String)?.take(180).orEmpty())
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setContentIntent(pending).setAutoCancel(true).build()
        try {
            prefs.edit().putString("open:$key",open.action).apply()
            manager(context).notify(key,job,message)
        } catch (_: SecurityException) {
            prefs.edit().remove("open:$key").apply()
        }
    }

    fun consume(context: Context, intent: Intent?): String? {
        val key = intent?.getStringExtra("astra-room") ?: return null
        val prefs = state(context)
        val action = prefs.getString("open:$key",null) ?: return null
        if (intent.action != action) return null
        prefs.edit().remove("open:$key").apply()
        intent.removeExtra("astra-room")
        return key
    }
}
