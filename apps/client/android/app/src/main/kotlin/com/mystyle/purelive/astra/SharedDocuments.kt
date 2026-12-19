package com.mystyle.purelive.astra

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.InputStream
import java.io.RandomAccessFile
import java.lang.ref.WeakReference
import java.util.UUID
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/** Phone and TV share one process inbox. Only the main thread owns its
 * order and its Flutter listener. Workers receive an application context. */
internal object SharedDocuments {
    private const val CAPACITY = 12
    private const val TTL = 10 * 60 * 1000L
    private const val CHUNK = 1024 * 1024
    private const val GRANT = Intent.FLAG_GRANT_READ_URI_PERMISSION
    private val main = Handler(Looper.getMainLooper())
    private val copies = ThreadPoolExecutor(2, 2, 30, TimeUnit.SECONDS, ArrayBlockingQueue<Runnable>(CAPACITY))
        .apply { allowCoreThreadTimeOut(true) }
    // Chunk reads never queue behind another provider's slow stream.
    // One startup sweep, at most two reads and fewer than two batches of
    // retired copies. A stalled provider cannot block local cache cleanup.
    private val disk = ThreadPoolExecutor(1, 1, 30, TimeUnit.SECONDS, ArrayBlockingQueue<Runnable>(2 * CAPACITY + 4))
        .apply { allowCoreThreadTimeOut(true) }
    private val abort = ThreadPoolExecutor(2, 2, 30, TimeUnit.SECONDS, ArrayBlockingQueue<Runnable>(CAPACITY),
        ThreadPoolExecutor.DiscardPolicy()).apply { allowCoreThreadTimeOut(true) }
    private val queue = linkedMapOf<String, Entry>()
    private val acknowledged = linkedSetOf<String>()
    private var overflow: Entry? = null
    private var listener: MethodChannel? = null
    private var ready = false
    private var notified: String? = null
    private var previous: WeakReference<Intent>? = null
    private var sweeping = false
    private var deleting = 0
    private var reads = 0

    private class Entry(val uri: Uri?, var error: String? = null) {
        val id = UUID.randomUUID().toString()
        val created = System.currentTimeMillis()
        val deadline = SystemClock.elapsedRealtime() + TTL
        var name = ""
        var size = 0L
        var file: File? = null
        var task: Runnable? = null
        val signal = CancellationSignal()
        @Volatile var partial: File? = null
        @Volatile var stream: InputStream? = null
        @Volatile var discarded = false
        val done get() = file != null || error != null

        fun metadata(): Map<String, String> = mutableMapOf(
            "id" to id, "name" to name, "size" to size.toString(), "created" to created.toString()
        ).apply { error?.let { put("error", it) } }
    }

    private val ownCopy = Regex("in-[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}\\.part")
    private var initialized = false

    @Synchronized
    private fun directory(app: Context): File {
        val root = File(app.cacheDir.canonicalFile, "astra-document-inbox")
        check(root.canonicalFile == root && (root.isDirectory || root.mkdirs()))
        if (!initialized) {
            // The previous process is gone. Never traverse child directories
            // or remove files belonging to the picker, recordings or exports.
            root.listFiles()?.forEach { file ->
                if (ownCopy.matches(file.name) && file.isFile && file.canonicalFile == file) file.delete()
            }
            initialized = true
        }
        return root
    }

    fun attach(app: Context, channel: MethodChannel) {
        listener = channel
        ready = false
        notified = null
        if (!sweeping) {
            sweeping = true
            disk.execute { runCatching { directory(app) } }
        }
    }

    fun listen(channel: MethodChannel) {
        if (listener !== channel) notified = null
        listener = channel
        ready = true
        prune()
        notifyHead()
    }

    fun detach(channel: MethodChannel?) {
        if (listener === channel) {
            ready = false
            listener = null
        }
    }

    private fun notifyHead() {
        val head = queue.values.firstOrNull() ?: return
        if (ready && head.done && notified != head.id) {
            notified = head.id
            listener?.invokeMethod("inboxReady", null)
        }
    }

    private val expiry = Runnable {
        prune()
        notifyHead()
    }

    private fun retire(entry: Entry) {
        entry.discarded = true
        // Unlink an unfinished private copy even when a remote provider
        // has not returned from a blocking read by the ten-minute deadline.
        (entry.file ?: entry.partial)?.let { file ->
            deleting++
            disk.execute {
                runCatching { file.delete() }
                main.post { deleting-- }
            }
        }
        val job = entry.task
        if (job != null && !copies.remove(job)) {
            abort.execute {
                runCatching { entry.signal.cancel() }
                runCatching { entry.stream?.close() }
            }
        }
    }

    private fun prune() {
        main.removeCallbacks(expiry)
        val now = SystemClock.elapsedRealtime()
        val before = queue.keys.firstOrNull()
        val items = queue.values.iterator()
        while (items.hasNext()) {
            val entry = items.next()
            if (entry.deadline > now) continue
            items.remove()
            retire(entry)
        }
        // Report overflow once without evicting any accepted document.
        overflow?.let {
            if (it.deadline <= now) overflow = null
            else if (queue.size < CAPACITY) {
                queue[it.id] = it
                overflow = null
            }
        }
        queue.values.firstOrNull()?.let { main.postDelayed(expiry, it.deadline - now) }
        if (queue.keys.firstOrNull() != before) notifyHead()
    }

    @Suppress("DEPRECATION")
    private fun incoming(source: Intent): List<Uri?> {
        if (source.action == Intent.ACTION_VIEW) {
            return listOfNotNull(source.data?.takeIf { it.scheme == "content" })
        }
        val multi = source.action == Intent.ACTION_SEND_MULTIPLE
        if (!multi && source.action != Intent.ACTION_SEND) return emptyList()
        val items = linkedSetOf<Uri?>()
        val raw = source.extras?.get(Intent.EXTRA_STREAM)
        if (multi && raw is List<*>) {
            for (item in raw) {
                items.add(item as? Uri)
                if (items.size > CAPACITY) break
            }
        } else if (raw != null) items.add(raw as? Uri)
        // Many senders mirror EXTRA_STREAM into ClipData. Only fall back
        // when no stream was supplied, and never turn clip text into a URI.
        if (items.isEmpty()) source.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) {
                val uri = clip.getItemAt(i).uri ?: continue
                if (uri.scheme != "content") continue
                items.add(uri)
                if (!multi || items.size > CAPACITY) break
            }
        }
        if (items.isEmpty() && !multi) source.data?.takeIf { it.scheme == "content" }?.let { items.add(it) }
        return items.toList()
    }

    fun receive(app: Context, source: Intent?) {
        if (source == null || previous?.get() === source ||
            source.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val items = try { incoming(source) } catch (_: RuntimeException) { listOf(null) }
        if (items.isEmpty()) return
        previous = WeakReference(source)
        prune()
        val claimed = mime(source.type)
        for (uri in items) {
            if (uri != null && queue.values.any { it.error == null && it.uri == uri }) continue
            if (queue.size >= CAPACITY || deleting >= CAPACITY) {
                if (overflow == null) overflow = Entry(null, "full")
                break
            }
            val entry = Entry(uri)
            queue[entry.id] = entry
            if (uri == null || source.flags and GRANT == 0 || uri.scheme != "content" ||
                uri.authority.isNullOrBlank() || uri.userInfo != null || uri.fragment != null ||
                uri.toString().length > 8192 || uri.authority == app.packageName + ".frames" ||
                uri.authority == app.packageName + ".updates") {
                entry.error = "invalid"
                continue
            }
            val job = Runnable { stage(app, entry, uri, claimed) }
            entry.task = job
            try {
                copies.execute(job)
            } catch (_: java.util.concurrent.RejectedExecutionException) {
                entry.task = null
                entry.error = "full"
            }
        }
        prune()
        notifyHead()
    }

    private fun mime(value: String?) = value?.substringBefore(';')?.trim()?.lowercase().orEmpty()
    private val playlist = setOf("audio/mpegurl", "audio/x-mpegurl", "application/x-mpegurl",
        "application/vnd.apple.mpegurl")
    private val invalidName = Regex("[\\\\/:\\p{Cc}\\p{Cf}]")

    private fun allowed(type: String, extension: String): Boolean = when (type) {
        "application/octet-stream" -> true
        "text/plain" -> extension != "gz"
        in playlist -> extension == "m3u" || extension == "m3u8" || extension == "txt"
        "application/xml", "text/xml" -> extension == "xml"
        "application/json", "text/json" -> extension == "json"
        "application/gzip", "application/x-gzip" -> extension == "gz"
        else -> false
    }

    private class Rejected(val reason: String) : Exception()

    private fun stage(app: Context, entry: Entry, uri: Uri, claimed: String) {
        var copy: File? = null
        var name = ""
        var size = 0L
        var error: String? = null
        fun checkTime() {
            if (entry.discarded || SystemClock.elapsedRealtime() >= entry.deadline) throw Rejected("unavailable")
        }
        try {
            checkTime()
            if (app.checkUriPermission(uri, Process.myPid(), Process.myUid(), GRANT)
                != PackageManager.PERMISSION_GRANTED) throw Rejected("invalid")
            val resolver = app.contentResolver
            val reported = mime(resolver.getType(uri))
            var display: String? = null
            var declared = -1L
            val columns = arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
            try {
                resolver.query(uri, columns, null, null, null, entry.signal)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val label = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (label >= 0 && !cursor.isNull(label)) display = cursor.getString(label)
                        val bytes = cursor.getColumnIndex(OpenableColumns.SIZE)
                        if (bytes >= 0 && !cursor.isNull(bytes)) declared = cursor.getLong(bytes)
                    }
                }
            } catch (_: UnsupportedOperationException) {
                // A read-only provider may expose a named URI with no cursor.
                // The validated leaf is display metadata only, never a path.
            }
            val leaf = display ?: uri.lastPathSegment.orEmpty()
            if (leaf.length !in 3..255 || leaf != leaf.trim() || leaf.startsWith('.') ||
                invalidName.containsMatchIn(leaf) || leaf.toByteArray().size > 255) throw Rejected("invalid")
            val extension = leaf.substringAfterLast('.', "").lowercase()
            val maximum = when (extension) {
                "m3u", "m3u8", "txt" -> 16L * CHUNK
                "xml", "gz", "json" -> 48L * CHUNK
                else -> throw Rejected("invalid")
            }
            name = leaf
            val compatible = when (claimed) {
                "", "*/*" -> reported.isNotEmpty()
                "text/*", "audio/*", "application/*" -> reported.startsWith(claimed.dropLast(1))
                else -> allowed(claimed, extension)
            }
            if (!compatible || reported.isNotEmpty() && !allowed(reported, extension)) throw Rejected("invalid")
            if (declared > maximum) throw Rejected("tooLarge")
            if (declared < -1 || declared == 0L) throw Rejected("invalid")
            checkTime()
            val file = File(directory(app), "in-" + entry.id + ".part")
            check(file.createNewFile())
            copy = file
            entry.partial = file
            checkTime()
            val handle = resolver.openAssetFileDescriptor(uri, "r", entry.signal) ?: throw Rejected("unavailable")
            handle.use { asset ->
                checkTime()
                val actual = asset.length
                if (actual > maximum) throw Rejected("tooLarge")
                if (actual == 0L || declared > 0 && actual > 0 && declared != actual) throw Rejected("invalid")
                asset.createInputStream().use { input ->
                    entry.stream = input
                    file.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            checkTime()
                            val count = input.read(buffer)
                            if (count < 0) break
                            if (count == 0) throw Rejected("unavailable")
                            size += count
                            if (size > maximum) throw Rejected("tooLarge")
                            output.write(buffer, 0, count)
                        }
                    }
                }
                if (size == 0L || actual > 0 && actual != size ||
                    declared > 0 && declared != size || file.length() != size) throw Rejected("invalid")
            }
            checkTime()
        } catch (e: Rejected) {
            error = e.reason
        } catch (_: Exception) {
            error = "unavailable"
        } finally {
            entry.stream = null
            if (error != null) {
                runCatching { copy?.delete() }
                copy = null
            }
        }
        main.post {
            entry.task = null
            prune()
            if (queue[entry.id] === entry) {
                entry.file = copy
                entry.partial = null
                entry.error = error
                entry.name = name
                entry.size = if (error == null) size else 0L
            }
            notifyHead()
        }
    }

    private fun integer(raw: Any?): Long? = when (raw) {
        is Long -> raw
        is Int -> raw.toLong()
        else -> null
    }

    private fun read(arguments: Any?, result: MethodChannel.Result) {
        val request = arguments as? Map<*, *>
        val entry = queue.values.firstOrNull()
        val file = entry?.file
        val owner = listener
        if (entry == null || file == null || request == null || request["id"] != entry.id || reads >= 2) {
            result.error("unavailable", "Document unavailable", null)
            return
        }
        val offset = integer(request["offset"])
        val count = integer(request["length"])
        if (offset == null || count == null || offset < 0 || offset > entry.size ||
            count < 0 || count > CHUNK || count > entry.size - offset) {
            result.error("invalid", "Invalid document range", null)
            return
        }
        reads++
        disk.execute {
            val data = runCatching {
                RandomAccessFile(file, "r").use { input ->
                    check(input.length() == entry.size)
                    input.seek(offset)
                    ByteArray(count.toInt()).also { input.readFully(it) }
                }
            }.getOrNull()
            main.post {
                reads--
                prune()
                if (data == null || queue[entry.id] !== entry || listener !== owner) {
                    result.error("unavailable", "Document unavailable", null)
                } else result.success(data)
            }
        }
    }

    fun handle(channel: MethodChannel, call: MethodCall, result: MethodChannel.Result): Boolean {
        if (call.method != "peek" && call.method != "readDocument" && call.method != "acknowledge") return false
        if (listener !== channel) {
            result.error("unavailable", "Inbox detached", null)
            return true
        }
        prune()
        when (call.method) {
            "peek" -> {
                ready = true
                result.success(queue.values.firstOrNull()?.takeIf { it.done }?.metadata())
            }
            "readDocument" -> read(call.arguments, result)
            "acknowledge" -> {
                val id = call.arguments as? String
                val entry = queue.values.firstOrNull()
                if (id != null && entry != null && entry.id == id && entry.done) {
                    queue.remove(id)
                    acknowledged.add(id)
                    if (acknowledged.size > 32) acknowledged.remove(acknowledged.first())
                    retire(entry)
                    prune()
                    result.success(true)
                    notifyHead()
                } else result.success(id != null && id in acknowledged)
            }
        }
        return true
    }
}
