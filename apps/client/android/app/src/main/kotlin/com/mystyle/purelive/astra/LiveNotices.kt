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
import android.content.SharedPreferences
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
    const val group = "live-start-v1"
    private const val job = 630032
    private const val gap = 15 * 60 * 1000L
    private const val selected = "selection"
    private val sessionCode = Regex("[A-Za-z0-9_-]{1,64}")
    private val uidCode = Regex("[1-9][0-9]{0,17}")
    private val twitchNumber = Regex("[1-9][0-9]{0,31}")
    private val youtubeChannel = Regex("UC[A-Za-z0-9_-]{20,30}")
    private val youtubeVideo = Regex("[A-Za-z0-9_-]{11}")
    var invalidateWorker: (() -> Unit)? = null
    var foregroundEpoch = 0L
        private set
    var visible = false
        set(value) {
            if (field == value) return
            foregroundEpoch++
            field = value
            if (value) invalidateWorker?.invoke()
        }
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

    fun refreshLabels(context: Context) = SystemLabels.rename(context,group,"开播提醒")

    private fun channel(context: Context) {
        if (Build.VERSION.SDK_INT >= 26) {
            manager(context).createNotificationChannel(NotificationChannel(
                group, SystemLabels.alert(context,"开播提醒"), NotificationManager.IMPORTANCE_DEFAULT))
        }
    }

    fun revision(context: Context): Long = state(context).getLong("revision", 0L)
    fun active(context: Context) = !visible && state(context).getBoolean("enabled", false) &&
        state(context).getBoolean("background", false) && allowed(context)

    private fun identity(room: JSONObject): String {
        val raw = room.getString("platform") + ":" + room.getString("roomId")
        val key = room.optString("key")
        return if (key == raw || key == raw.lowercase()) key else raw
    }

    private fun presenter(key: String, raw: String?): String? {
        if (raw == null) return null
        return when {
            key.startsWith("twitch:") -> raw.takeIf(twitchNumber::matches)
            key.startsWith("youtube:") -> raw.takeIf(youtubeChannel::matches)
            key.startsWith("bilibili:") -> raw.takeIf(uidCode::matches)
            else -> null
        }
    }

    private fun ownerField(key: String) = if (key.startsWith("twitch:")) "_observedOwner" else "userId"

    private fun keys(rooms: JSONArray): Set<String> {
        val keys = linkedSetOf<String>()
        for (i in 0 until rooms.length()) {
            val r = JSONObject(rooms.getString(i))
            // Use the same per-provider identity as RoomId.key. Keep the
            // original spelling in the request, including on the worker.
            keys.add(identity(r))
        }
        return keys
    }

    fun configure(context: Context, values: Map<*, *>): Boolean {
        val prefs = state(context)
        val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
        val enabled = values["enabled"] == true
        val background = enabled && values["background"] == true
        val selectedRows = linkedMapOf<String, String>()
        val owners = mutableMapOf<String, String>()
        if (enabled) (values["rooms"] as? List<*>)?.filterIsInstance<String>()?.forEach { text ->
            if (text.length > 4096) return@forEach
            val room = runCatching { JSONObject(text) }.getOrNull() ?: return@forEach
            val key = runCatching { identity(room) }.getOrNull() ?: return@forEach
            if (key in selectedRows) return@forEach
            selectedRows[key] = text
            presenter(key,room.optString(ownerField(key)))?.let { owners[key]=it }
        }
        val members = selectedRows.keys.toSet()
        val previous = prefs.getStringSet("members", emptySet()).orEmpty()
        // A live-first resort or a page switch must not starve the tail of a
        // >20-room list or cancel a worker checking exactly the same owners.
        val savedOrder = if (members.isEmpty()) emptyList() else runCatching {
            keys(JSONArray(prefs.getString(selected,"[]"))).toList()
        }.getOrDefault(emptyList())
        val order = savedOrder.filter { it in members } + (members - savedOrder.toSet())
        val rooms = JSONArray(order.mapNotNull { selectedRows[it] })
        val snapshot=rooms.toString()
        val changes = prefs.edit()
        if (members.isEmpty()) {
            changes.remove("offset")
        } else if (members!=previous && savedOrder.isNotEmpty()) {
            val oldIndex=prefs.getInt("offset",0).coerceAtLeast(0)%savedOrder.size
            val next=savedOrder.indices.asSequence().map { savedOrder[(oldIndex+it)%savedOrder.size] }
                .firstOrNull { it in members }
            changes.putInt("offset",if (next==null) 0 else order.indexOf(next).coerceAtLeast(0))
        }
        val now = System.currentTimeMillis() * 1000L
        val selectedAt = (values["selectedUs"] as? Number)?.toLong()
            ?.takeIf { it in 1L..(now+999L) } ?: now
        val replaced = owners.keys.filterTo(mutableSetOf()) { key ->
            val prior = presenter(key,prefs.getString("uid:$key",null))
            prior!=null && prior!=owners[key]
        }
        for (key in (previous - members) + replaced) {
            changes.remove("state:$key").remove("open:$key").remove("uid:$key").remove("joined:$key")
            if (prefs.contains("open:$key")) runCatching { manager(context).cancel(key,job) }
        }
        for (key in (members - previous) + replaced) changes.putLong("joined:$key",selectedAt)
        for ((key,owner) in owners) changes.putString("uid:$key",owner)
        if (replaced.isNotEmpty() || members != previous || snapshot!=prefs.getString(selected,"[]") ||
            enabled != prefs.getBoolean("enabled",false) ||
            background != prefs.getBoolean("background",false)) {
            changes.putLong("revision", revision(context)+1)
            invalidateWorker?.invoke()
        }
        changes.putBoolean("enabled",enabled).putBoolean("background",background)
            .putStringSet("members",members).putString(selected,snapshot).apply()
        // A first sync can seed thousands of rooms. Applying an editor per
        // room repeatedly copies the preferences map while disk I/O is pending.
        if (members.isNotEmpty()) {
            val seeds=prefs.edit()
            val seen=mutableSetOf<String>()
            for (sample in (values["baseline"] as? List<*>).orEmpty()) {
                if (sample !is Map<*,*>) continue
                val key=sample["key"] as? String ?: continue
                if (key in members && seen.add(key) && !prefs.contains("state:$key")) {
                    record(context,sample,0L,seeds)
                }
            }
            seeds.apply()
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

    data class Batch(val rooms: List<String>, val keys: Set<String>, val first: Int, val total: Int)

    // Do not advance until this particular worker returns. A cancelled or
    // timed out engine must not make its entire selection wait another cycle.
    fun slice(context: Context): Batch {
        val prefs = state(context)
        val list = JSONArray(prefs.getString(selected, "[]"))
        val count = list.length()
        if (count == 0) return Batch(emptyList(), emptySet(), 0, 0)
        val first = prefs.getInt("offset",0).coerceAtLeast(0) % count
        val keys = linkedSetOf<String>()
        val rooms = List(minOf(20,count)) { i ->
            val room = JSONObject(list.getString((first+i)%count))
            val key = identity(room)
            keys.add(key)
            val field = ownerField(key)
            if (presenter(key,room.optString(field))==null) {
                presenter(key,prefs.getString("uid:$key",null))?.let { room.put(field,it) }
            }
            room.toString()
        }
        return Batch(rooms,keys,first,count)
    }

    fun accept(context: Context, batch: Batch, rows: List<*>, started: Long, resumeKey: String?) {
        val seen = mutableSetOf<String>()
        for (row in rows.take(batch.rooms.size)) {
            if (row !is Map<*, *>) continue
            val key = row["key"] as? String ?: continue
            if (key !in batch.keys || !seen.add(key)) continue
            observe(context,row,started)
        }
        // Use the original ordered slice, including a wrap across its end.
        // An unknown or failed check settled its slot; unfinished reads did not.
        val index = if (resumeKey!=null) batch.keys.indexOf(resumeKey) else -1
        val consumed = if (index>=0) index else batch.rooms.size
        val next = if (batch.total>0) (batch.first+consumed)%batch.total else 0
        state(context).edit().putInt("offset",next).apply()
    }

    fun observe(context: Context, row: Map<*, *>, oldest: Long = Long.MAX_VALUE): Boolean =
        record(context,row,oldest,null)

    private fun record(context: Context, row: Map<*, *>, oldest: Long,
                       seeds: SharedPreferences.Editor?): Boolean {
        val key = row["key"] as? String ?: return false
        val status = row["state"] as? String ?: return false
        if (status !in setOf("live","replay","offline")) return false
        val prefs = state(context)
        if (!prefs.getBoolean("enabled",false) || key !in prefs.getStringSet("members",emptySet()).orEmpty()) return false
        val old = prefs.getString("state:$key",null)?.let { runCatching { JSONObject(it) }.getOrNull() }
        val now = System.currentTimeMillis()
        // Compare request starts, not completion times. A slow follow batch
        // must not retract a later live sample from the recording monitor.
        // A headless job may issue a second, independent missing-row lookup
        // long after it started. Validate the start of each individual read.
        val requested = (row["requestedUs"] as? Number)?.toLong()
        val latest = now * 1000L + 999L
        val lower = if (oldest==Long.MAX_VALUE) 1L else oldest*1000L
        val issued = when {
            oldest==0L -> 0L
            requested!=null -> requested
            oldest!=Long.MAX_VALUE -> lower
            else -> now*1000L
        }
        if (oldest!=0L) {
            if (issued !in lower..latest) return false
            val joined=prefs.getLong("joined:$key",0L)
            if (joined<=latest && issued<joined) return false
        }
        if (old != null) {
            val seen = old.optLong("requestedUs", old.optLong("at") * 1000L)
            if (seen >= issued && seen <= now * 1000L + 999L) return false
        }
        val field=if (key.startsWith("bilibili:")) "uid" else "owner"
        val owner=presenter(key,row[field] as? String)
        val expected=presenter(key,prefs.getString("uid:$key",null))
        if (expected!=null && owner!=expected && (owner!=null || field=="owner")) return false
        val observed = if (issued==0L) now else issued/1000L
        val live = status == "live"
        val prior = old?.optBoolean("live") == true
        val start = (row["start"] as? Number)?.toLong()?.takeIf { it in 1L..now } ?: 0L
        val before = old?.optLong("start") ?: 0L
        val ended = old?.optLong("ended") ?: 0L
        val previousId = old?.optString("session").orEmpty()
        val id = (row["session"] as? String)?.takeIf { it != "0" && sessionCode.matches(it) }.orEmpty()
        if (live && (key.startsWith("twitch:") && !twitchNumber.matches(id) ||
                key.startsWith("youtube:") && !youtubeVideo.matches(id))) return false
        val history = old?.optJSONArray("recent") ?: JSONArray()
        val known = linkedSetOf<String>()
        for (n in maxOf(0, history.length()-16) until history.length()) {
            history.optString(n).takeIf { sessionCode.matches(it) }?.let { known.add(it) }
        }
        if (previousId.isNotEmpty()) known.add(previousId)
        // An older response from a parallel lookup cannot supersede a
        // newer confirmed session or create an A -> B -> A notification.
        if (live && id.isNotEmpty() && id != previousId && id in known) return false
        val newSession = id.isNotEmpty() && previousId.isNotEmpty() && previousId != id
        val sameSession = id.isNotEmpty() && id == previousId
        val sameStart = start>0 && before>0 && abs(start-before)<=120000L
        if (live && before>0L && start>0L && before-start>120000L) return false
        val report = live && old != null && when {
            sameSession -> false
            newSession -> true
            prior -> before>0 && start-before>gap
            sameStart -> false
            else -> ended == 0L || observed-ended>=gap
        }
        if (live && id.isNotEmpty()) known.add(id)
        val baseline = JSONObject().put("live",live).put("at",now).put("requestedUs",issued)
            .put("start",if (!live || !report && before>0) before else start)
            .put("ended",if(live) 0L else if(prior) observed else ended)
            .put("session",if (live && (id.isNotEmpty() || report)) id else previousId)
            .put("recent",JSONArray(known.toList().takeLast(16)))
        val update=(seeds ?: prefs.edit()).putString("state:$key",baseline.toString())
        if (owner!=null && expected==null) update.putString("uid:$key",owner)
        if (seeds!=null) return false // Initial data never posts or retires a live alert.
        update.apply()
        // A quiet pass may discover a new broadcast. Invalidate the old
        // notification in that case too, even though no new one is posted.
        if ((!live || report) && prefs.contains("open:$key")) {
            prefs.edit().remove("open:$key").apply()
            runCatching { manager(context).cancel(key,job) }
        }
        if (!report || row["quiet"]==true || !allowed(context)) return false
        channel(context)
        val receipt=UUID.randomUUID().toString()
        val open=Intent(context,MainActivity::class.java)
            .setAction(context.packageName+".notice."+receipt)
            .putExtra("astra-room",key)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pending=PendingIntent.getActivity(context,job,open,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
        val name=(row["nick"] as? String)?.take(80).orEmpty().ifBlank { SystemLabels.alert(context,"关注的主播") }
        val message=NotificationCompat.Builder(context,group)
            .setSmallIcon(R.drawable.ic_live_notice).setContentTitle(SystemLabels.alert(context,"{name} 开播了").replace("{name}",name))
            .setContentText((row["title"] as? String)?.take(180).orEmpty())
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setContentIntent(pending).setAutoCancel(true).build()
        try {
            prefs.edit().putString("open:$key",open.action).apply()
            manager(context).notify(key,job,message)
            return true
        } catch (_: SecurityException) {
            prefs.edit().remove("open:$key").apply()
            return false
        }
    }

    fun consume(context: Context, intent: Intent?): String? {
        val key = intent?.getStringExtra("astra-room") ?: return null
        val prefs = state(context)
        if (!prefs.getBoolean("enabled",false) || key !in prefs.getStringSet("members",emptySet()).orEmpty()) return null
        val action = prefs.getString("open:$key",null) ?: return null
        if (intent.action != action) return null
        prefs.edit().remove("open:$key").apply()
        intent.removeExtra("astra-room")
        return key
    }
}
