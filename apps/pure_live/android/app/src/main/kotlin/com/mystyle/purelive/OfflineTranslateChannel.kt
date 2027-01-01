package com.mystyle.purelive

import android.app.ActivityManager
import android.content.Context
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.ArrayDeque
import java.util.PriorityQueue
import java.util.concurrent.atomic.AtomicLong

/**
 * On-device offline neural translation backed by Google ML Kit (`pure_live/offline_translate`),
 * plus real Android RAM/ABI/thermal/hardware-decoder telemetry for offline guardrails.
 *
 * Concurrency & lifecycle guarantees:
 * - Reference-counted [ManagedTranslator] entries ensure LRU eviction, model deletion, background
 *   release, and plugin disposal NEVER close a [Translator] while an async inference is in flight.
 * - Model download/delete operations are strictly serialized via [modelOpQueue].
 * - Stale installed-model snapshots caused by concurrent mutations automatically trigger a fresh
 *   re-query instead of feeding stale data to callers.
 * - Explicit `sameLanguage` flag and structured error codes (`model_not_downloaded`, `disposed`)
 *   separate benign passthrough and missing packs from real inference errors.
 */
internal class OfflineTranslateChannel(private val appContext: Context) {
    private class ManagedTranslator(
        val key: String,
        val client: Translator,
        var activeUses: Int = 0,
        var pendingClose: Boolean = false,
    )

    private class PendingInference(
        val priority: Int,
        val seq: Long,
        val generation: Long,
        val text: String,
        val from: String,
        val to: String,
        val startMs: Long,
        val result: MethodChannel.Result,
    )

    private val inferLock = Any()
    private var inferenceSeq = 0L
    private var activeInferences = 0
    private val pendingInferences = PriorityQueue(
        compareByDescending<PendingInference> { it.priority }.thenBy { it.seq },
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val modelManager by lazy { RemoteModelManager.getInstance() }
    private val translatorLock = Any()
    private val translators = LinkedHashMap<String, ManagedTranslator>(8, 0.75f, true)
    private val modelOpLock = Any()
    private val modelOpQueue = ArrayDeque<() -> Unit>()
    private var modelOpRunning = false
    private val cacheVersion = AtomicLong(0L)
    private val releaseGen = AtomicLong(0L)
    private val hwVideoDecoderAvailable: Boolean by lazy { detectHardwareVideoDecoder() }

    @Volatile
    private var disposed = false

    @Volatile
    private var installedSnapshot: Set<String> = emptySet()

    @Volatile
    private var cacheInitialized = false

    companion object {
        private const val MAX_PENDING_CHAT = 48
        private const val MAX_CACHED_TRANSLATORS = 4
        private const val MAX_SNAPSHOT_RETRIES = 3
        private val FRENCH_EXCLUSIVE = setOf("bonjour", "bonsoir", "merci", "salut", "voilà", "c'est", "très", "être")
        private val SPANISH_EXCLUSIVE = setOf("hola", "gracias", "buenas", "buenos", "está", "cómo", "qué", "porqué")
        private val GERMAN_EXCLUSIVE = setOf("hallo", "danke", "tschüss", "nicht", "schön", "über", "bitte", "guten")
        private val PORTUGUESE_EXCLUSIVE = setOf("olá", "obrigado", "obrigada", "você", "não", "tudo", "beleza")
        private val FRENCH_MARKERS = setOf("bonjour", "merci", "avec", "pour", "dans", "vous", "nous", "très", "c'est", "être")
        private val SPANISH_MARKERS = setOf("hola", "gracias", "para", "como", "está", "esto", "pero", "muy", "buenas", "qué")
        private val GERMAN_MARKERS = setOf("hallo", "danke", "nicht", "und", "auch", "ich", "sind", "wird", "über", "schön")
        private val PORTUGUESE_MARKERS = setOf("olá", "obrigado", "você", "não", "está", "para", "muito", "isso", "tudo")
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (disposed) {
            postError(result, "disposed", "OfflineTranslateChannel is disposed")
            return
        }
        when (call.method) {
            "isSupported" -> result.success(true)
            "getDeviceTelemetry" -> result.success(readDeviceTelemetry())
            "listInstalled" -> listInstalled(result)
            "downloadModel" -> {
                val lang = call.argument<String>("lang").orEmpty()
                downloadModel(lang, result)
            }
            "deleteModel" -> {
                val lang = call.argument<String>("lang").orEmpty()
                deleteModel(lang, result)
            }
            "warmUp" -> {
                val from = call.argument<String>("from") ?: "en"
                val to = call.argument<String>("to") ?: "zh"
                warmUp(from, to, result)
            }
            "releaseTranslators" -> {
                releaseTranslators()
                result.success(true)
            }
            "translate" -> {
                val text = call.argument<String>("text").orEmpty()
                val from = call.argument<String>("from") ?: "auto"
                val to = call.argument<String>("to") ?: "zh"
                val autoDownload = call.argument<Boolean>("autoDownload") ?: false
                val priority = call.argument<Int>("priority") ?: 0
                translate(text, from, to, autoDownload, priority, result)
            }
            else -> result.notImplemented()
        }
    }

    private fun detectHardwareVideoDecoder(): Boolean {
        return try {
            val list = MediaCodecList(MediaCodecList.REGULAR_CODECS)
            val mimes = setOf(MediaFormat.MIMETYPE_VIDEO_AVC, MediaFormat.MIMETYPE_VIDEO_HEVC)
            list.codecInfos.any { info ->
                if (info.isEncoder) return@any false
                val supportsVideo = info.supportedTypes.any { it.lowercase() in mimes }
                if (!supportsVideo) return@any false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    info.isHardwareAccelerated
                } else {
                    val lower = info.name.lowercase()
                    !lower.startsWith("omx.google.") && !lower.startsWith("c2.android.") && !lower.contains(".sw.")
                }
            }
        } catch (_: Throwable) {
            false
        }
    }

    private fun readDeviceTelemetry(): Map<String, Any> {
        val am = appContext.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        am?.getMemoryInfo(memInfo)
        val isArm64 = Build.SUPPORTED_ABIS.any { it.contains("arm64", ignoreCase = true) }
        val thermal = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
            when (pm?.currentThermalStatus ?: PowerManager.THERMAL_STATUS_NONE) {
                PowerManager.THERMAL_STATUS_NONE,
                PowerManager.THERMAL_STATUS_LIGHT -> "nominal"
                PowerManager.THERMAL_STATUS_MODERATE -> "fair"
                PowerManager.THERMAL_STATUS_SEVERE -> "serious"
                else -> "critical"
            }
        } else {
            "nominal"
        }
        val nativeAllocated = Debug.getNativeHeapAllocatedSize().coerceAtLeast(0L)
        val pssBytes = try {
            Debug.getPss().coerceAtLeast(0L) * 1024L
        } catch (_: Throwable) {
            nativeAllocated
        }
        val loadedTranslatorPairs = synchronized(translatorLock) { translators.size }
        return mapOf(
            "totalRamBytes" to memInfo.totalMem,
            "availRamBytes" to memInfo.availMem,
            "lowMemory" to memInfo.lowMemory,
            "isArm64" to isArm64,
            "thermalStatus" to thermal,
            "nativeHeapBytes" to nativeAllocated,
            "processPssBytes" to pssBytes,
            "hwDecoderAvailable" to hwVideoDecoderAvailable,
            "loadedTranslatorPairs" to loadedTranslatorPairs,
        )
    }

    private fun normalizeLang(raw: String): String? {
        val code = raw.trim().lowercase().substringBefore('-').substringBefore('_')
        return when (code) {
            "zh", "cn", "chs", "cht" -> TranslateLanguage.CHINESE
            "en" -> TranslateLanguage.ENGLISH
            "ja", "jp" -> TranslateLanguage.JAPANESE
            "ko", "kr" -> TranslateLanguage.KOREAN
            "es" -> TranslateLanguage.SPANISH
            "fr" -> TranslateLanguage.FRENCH
            "de" -> TranslateLanguage.GERMAN
            "ru" -> TranslateLanguage.RUSSIAN
            "th" -> TranslateLanguage.THAI
            "vi" -> TranslateLanguage.VIETNAMESE
            "id" -> TranslateLanguage.INDONESIAN
            "pt" -> TranslateLanguage.PORTUGUESE
            "it" -> TranslateLanguage.ITALIAN
            "tr" -> TranslateLanguage.TURKISH
            else -> TranslateLanguage.fromLanguageTag(code)
        }
    }

    private fun detectScriptLang(text: String): String {
        var kana = 0
        var hangul = 0
        var cyrillic = 0
        var thai = 0
        var cjk = 0
        var latin = 0
        var spanishAccent = 0
        var germanAccent = 0
        var frenchAccent = 0
        var portugueseAccent = 0
        for (ch in text) {
            val code = ch.code
            when {
                code in 0x3040..0x30FF -> kana++
                code in 0xAC00..0xD7AF || code in 0x1100..0x11FF -> hangul++
                code in 0x0400..0x04FF -> cyrillic++
                code in 0x0E00..0x0E7F -> thai++
                code in 0x4E00..0x9FFF -> cjk++
                ch in 'a'..'z' || ch in 'A'..'Z' -> latin++
                ch in "ñÑ¡¿" -> spanishAccent++
                ch in "äöüßÄÖÜ" -> germanAccent++
                ch in "çêëîïôùûœŒàè" -> frenchAccent++
                ch in "ãõÃÕ" -> portugueseAccent++
            }
        }
        if (kana > 0) return TranslateLanguage.JAPANESE
        if (hangul > 0) return TranslateLanguage.KOREAN
        if (thai > 0) return TranslateLanguage.THAI
        if (cyrillic > 0) return TranslateLanguage.RUSSIAN
        if (cjk > latin) return TranslateLanguage.CHINESE
        if (spanishAccent > 0) return TranslateLanguage.SPANISH
        if (germanAccent > 0) return TranslateLanguage.GERMAN
        if (portugueseAccent > 0) return TranslateLanguage.PORTUGUESE
        if (frenchAccent > 0) return TranslateLanguage.FRENCH

        // Lightweight token check for Latin scripts when no non-ASCII diacritics are present.
        val tokens = text.lowercase().split(Regex("[^\\p{L}']+")).filter { it.length >= 2 }
        if (tokens.isNotEmpty()) {
            if (tokens.any { it in FRENCH_EXCLUSIVE }) return TranslateLanguage.FRENCH
            if (tokens.any { it in SPANISH_EXCLUSIVE }) return TranslateLanguage.SPANISH
            if (tokens.any { it in GERMAN_EXCLUSIVE }) return TranslateLanguage.GERMAN
            if (tokens.any { it in PORTUGUESE_EXCLUSIVE }) return TranslateLanguage.PORTUGUESE
            val frScore = tokens.count { it in FRENCH_MARKERS }
            val esScore = tokens.count { it in SPANISH_MARKERS }
            val deScore = tokens.count { it in GERMAN_MARKERS }
            val ptScore = tokens.count { it in PORTUGUESE_MARKERS }
            val maxScore = maxOf(frScore, esScore, deScore, ptScore)
            if (maxScore >= 2) {
                return when (maxScore) {
                    frScore -> TranslateLanguage.FRENCH
                    esScore -> TranslateLanguage.SPANISH
                    deScore -> TranslateLanguage.GERMAN
                    else -> TranslateLanguage.PORTUGUESE
                }
            }
        }
        return TranslateLanguage.ENGLISH
    }

    private fun acquireTranslator(fromLang: String, toLang: String, generation: Long? = null): ManagedTranslator? {
        val key = "$fromLang->$toLang"
        val toCloseNow = mutableListOf<Translator>()
        val acquired = synchronized(translatorLock) {
            if (disposed || (generation != null && generation != releaseGen.get())) return null
            val existing = translators[key]
            if (existing != null && !existing.pendingClose) {
                existing.activeUses++
                return@synchronized existing
            }
            while (translators.size >= MAX_CACHED_TRANSLATORS) {
                val eldest = translators.entries.iterator().next()
                val victim = eldest.value
                translators.remove(eldest.key)
                victim.pendingClose = true
                if (victim.activeUses <= 0) {
                    toCloseNow.add(victim.client)
                }
            }
            val options = TranslatorOptions.Builder()
                .setSourceLanguage(fromLang)
                .setTargetLanguage(toLang)
                .build()
            val created = ManagedTranslator(key = key, client = Translation.getClient(options), activeUses = 1)
            translators[key] = created
            created
        }
        toCloseNow.forEach { closeSafely(it) }
        return acquired
    }

    private fun releaseTranslatorUse(managed: ManagedTranslator) {
        var shouldClose = false
        synchronized(translatorLock) {
            managed.activeUses = (managed.activeUses - 1).coerceAtLeast(0)
            if (managed.activeUses == 0 && managed.pendingClose) {
                shouldClose = true
            }
        }
        if (shouldClose) {
            closeSafely(managed.client)
        }
    }

    private fun evictTranslatorsLocked(predicate: (String) -> Boolean): List<Translator> {
        val toCloseNow = mutableListOf<Translator>()
        val iter = translators.entries.iterator()
        while (iter.hasNext()) {
            val entry = iter.next()
            if (predicate(entry.key)) {
                val managed = entry.value
                iter.remove()
                managed.pendingClose = true
                if (managed.activeUses <= 0) {
                    toCloseNow.add(managed.client)
                }
            }
        }
        return toCloseNow
    }

    private fun closeSafely(client: Translator) {
        try {
            client.close()
        } catch (_: Throwable) {
        }
    }

    private fun enqueueModelOp(task: (() -> Unit) -> Unit) {
        val startNext: (() -> Unit)? = synchronized(modelOpLock) {
            if (disposed) return
            modelOpQueue.addLast {
                task {
                    val next = synchronized(modelOpLock) {
                        if (disposed) {
                            modelOpQueue.clear()
                            modelOpRunning = false
                            null
                        } else if (modelOpQueue.isNotEmpty()) {
                            modelOpQueue.removeFirst()
                        } else {
                            modelOpRunning = false
                            null
                        }
                    }
                    next?.invoke()
                }
            }
            if (!modelOpRunning) {
                modelOpRunning = true
                modelOpQueue.removeFirst()
            } else {
                null
            }
        }
        startNext?.invoke()
    }

    private fun refreshInstalledSnapshot(retry: Int = 0, onDone: (Set<String>?, Throwable?) -> Unit) {
        if (disposed) {
            onDone(null, IllegalStateException("disposed"))
            return
        }
        val versionAtStart = cacheVersion.get()
        modelManager.getDownloadedModels(TranslateRemoteModel::class.java)
            .addOnSuccessListener { models ->
                if (disposed) {
                    onDone(null, IllegalStateException("disposed"))
                    return@addOnSuccessListener
                }
                if (cacheVersion.get() != versionAtStart) {
                    if (retry < MAX_SNAPSHOT_RETRIES) {
                        refreshInstalledSnapshot(retry + 1, onDone)
                    } else {
                        onDone(null, IllegalStateException("Model snapshot changed concurrently"))
                    }
                    return@addOnSuccessListener
                }
                val langs = models.map { it.language }.toMutableSet()
                // English is built into ML Kit Translate runtime on Android.
                langs.add(TranslateLanguage.ENGLISH)
                val immutable = langs.toSet()
                installedSnapshot = immutable
                cacheInitialized = true
                onDone(immutable, null)
            }
            .addOnFailureListener { err ->
                onDone(null, err)
            }
    }

    private fun listInstalled(result: MethodChannel.Result) {
        refreshInstalledSnapshot { langs, err ->
            if (disposed) {
                postError(result, "disposed", "OfflineTranslateChannel is disposed")
            } else if (err != null || langs == null) {
                postError(result, "list_failed", err?.message ?: "Failed to list offline models")
            } else {
                postSuccess(result, langs.sorted())
            }
        }
    }

    private fun downloadModel(rawLang: String, result: MethodChannel.Result) {
        val lang = normalizeLang(rawLang)
        if (lang == null) {
            postError(result, "unsupported_lang", "Unsupported offline language: $rawLang")
            return
        }
        if (lang == TranslateLanguage.ENGLISH) {
            postSuccess(result, mapOf("lang" to lang, "installed" to true, "builtin" to true))
            return
        }
        enqueueModelOp { done ->
            if (disposed) {
                postError(result, "disposed", "OfflineTranslateChannel is disposed")
                done()
                return@enqueueModelOp
            }
            val model = TranslateRemoteModel.Builder(lang).build()
            val conditions = DownloadConditions.Builder().build()
            modelManager.download(model, conditions)
                .addOnSuccessListener {
                    cacheVersion.incrementAndGet()
                    cacheInitialized = false
                    refreshInstalledSnapshot { _, _ ->
                        postSuccess(result, mapOf("lang" to lang, "installed" to true))
                        done()
                    }
                }
                .addOnFailureListener { err ->
                    postError(result, "download_failed", err.message ?: "Failed to download offline model ($lang)")
                    done()
                }
        }
    }

    private fun deleteModel(rawLang: String, result: MethodChannel.Result) {
        val lang = normalizeLang(rawLang)
        if (lang == null) {
            postError(result, "unsupported_lang", "Unsupported offline language: $rawLang")
            return
        }
        if (lang == TranslateLanguage.ENGLISH) {
            postError(result, "builtin_lang", "英语为 ML Kit 内置基准模型，无需删除")
            return
        }
        enqueueModelOp { done ->
            if (disposed) {
                postError(result, "disposed", "OfflineTranslateChannel is disposed")
                done()
                return@enqueueModelOp
            }
            val model = TranslateRemoteModel.Builder(lang).build()
            modelManager.deleteDownloadedModel(model)
                .addOnSuccessListener {
                    val toClose = synchronized(translatorLock) {
                        evictTranslatorsLocked { key -> key.startsWith("$lang->") || key.endsWith("->$lang") }
                    }
                    toClose.forEach { closeSafely(it) }
                    cacheVersion.incrementAndGet()
                    cacheInitialized = false
                    refreshInstalledSnapshot { _, _ ->
                        postSuccess(result, mapOf("lang" to lang, "deleted" to true))
                        done()
                    }
                }
                .addOnFailureListener { err ->
                    postError(result, "delete_failed", err.message ?: "Failed to delete offline model ($lang)")
                    done()
                }
        }
    }

    private fun warmUp(rawFrom: String, rawTo: String, result: MethodChannel.Result) {
        val genAtStart = releaseGen.get()
        val toLang = normalizeLang(rawTo) ?: TranslateLanguage.CHINESE
        val fromLang = normalizeLang(rawFrom) ?: TranslateLanguage.ENGLISH
        if (fromLang == toLang) {
            postSuccess(result, true)
            return
        }
        fun doWarm(installed: Set<String>) {
            if (disposed || releaseGen.get() != genAtStart) {
                postSuccess(result, false)
                return
            }
            val missing = listOf(fromLang, toLang).filter {
                it != TranslateLanguage.ENGLISH && !installed.contains(it)
            }
            if (missing.isNotEmpty()) {
                postSuccess(result, false)
                return
            }
            val managed = acquireTranslator(fromLang, toLang)
            if (managed == null) {
                postSuccess(result, false)
                return
            }
            managed.client.translate("ok")
                .addOnSuccessListener { postSuccess(result, true) }
                .addOnFailureListener {
                    cacheInitialized = false
                    postSuccess(result, false)
                }
                .addOnCompleteListener {
                    releaseTranslatorUse(managed)
                }
        }
        if (cacheInitialized) {
            doWarm(installedSnapshot)
        } else {
            refreshInstalledSnapshot { installed, _ ->
                if (installed == null || releaseGen.get() != genAtStart) {
                    postSuccess(result, false)
                } else {
                    doWarm(installed)
                }
            }
        }
    }

    private fun detectUnmistakableScriptLang(text: String): String? {
        var hangul = 0
        var kana = 0
        for (ch in text) {
            val code = ch.code
            when {
                code in 0xAC00..0xD7AF || code in 0x3130..0x318F -> hangul++
                code in 0x3040..0x30FF -> kana++
            }
        }
        return when {
            hangul > 0 && hangul >= kana -> TranslateLanguage.KOREAN
            kana > 0 -> TranslateLanguage.JAPANESE
            else -> null
        }
    }

    private fun translate(
        text: String,
        rawFrom: String,
        rawTo: String,
        autoDownload: Boolean,
        priority: Int,
        result: MethodChannel.Result,
    ) {
        val genAtStart = releaseGen.get()
        val clean = text.trim()
        if (clean.isEmpty()) {
            postSuccess(result, mapOf("text" to "", "sourceLang" to rawFrom, "latencyMs" to 0, "sameLanguage" to true))
            return
        }
        val toLang = normalizeLang(rawTo) ?: TranslateLanguage.CHINESE
        val autoDetect = rawFrom.isBlank() || rawFrom.equals("auto", ignoreCase = true)
        var fromLang = if (autoDetect) {
            detectScriptLang(clean)
        } else {
            normalizeLang(rawFrom) ?: detectScriptLang(clean)
        }
        if (fromLang == toLang) {
            postSuccess(
                result,
                mapOf(
                    "text" to clean,
                    "sourceLang" to fromLang,
                    "latencyMs" to 0,
                    "sameLanguage" to true,
                ),
            )
            return
        }

        val startMs = SystemClock.elapsedRealtime()

        fun runInference(resolvedFrom: String) {
            synchronized(inferLock) {
                if (disposed || releaseGen.get() != genAtStart) {
                    postError(result, "disposed", "Translator session was released")
                    return
                }
                if (resolvedFrom == toLang) {
                    postSuccess(
                        result,
                        mapOf(
                            "text" to clean,
                            "sourceLang" to resolvedFrom,
                            "latencyMs" to 0,
                            "sameLanguage" to true,
                        ),
                    )
                    return
                }
                if (priority == 0 && pendingInferences.count { it.priority == 0 } >= MAX_PENDING_CHAT) {
                    val oldest = pendingInferences.filter { it.priority == 0 }.minBy { it.seq }
                    pendingInferences.remove(oldest)
                    postError(oldest.result, "dropped_overload", "Superseded by newer chat/speech")
                }
                pendingInferences.add(
                    PendingInference(priority, ++inferenceSeq, genAtStart, clean, resolvedFrom, toLang, startMs, result),
                )
            }
            pumpNextInference()
        }

        if (autoDownload) {
            enqueueModelOp { done ->
                if (disposed || releaseGen.get() != genAtStart) {
                    postError(result, "disposed", "Translator session was released")
                    done()
                    return@enqueueModelOp
                }
                val managed = acquireTranslator(fromLang, toLang)
                if (managed == null) {
                    postError(result, "disposed", "OfflineTranslateChannel is disposed")
                    done()
                    return@enqueueModelOp
                }
                managed.client.downloadModelIfNeeded(DownloadConditions.Builder().build())
                    .addOnSuccessListener {
                        cacheVersion.incrementAndGet()
                        cacheInitialized = false
                        runInference(fromLang)
                    }
                    .addOnFailureListener { err ->
                        postError(result, "model_download_failed", err.message ?: "Failed to prepare offline model")
                    }
                    .addOnCompleteListener {
                        releaseTranslatorUse(managed)
                        done()
                    }
            }
            return
        }

        fun checkAndRun(installed: Set<String>) {
            if (disposed || releaseGen.get() != genAtStart) {
                postError(result, "disposed", "Translator session was released")
                return
            }
            var effectiveFrom = fromLang
            if (!autoDetect) {
                val scriptLang = detectUnmistakableScriptLang(clean)
                if (scriptLang != null &&
                    scriptLang != effectiveFrom &&
                    scriptLang != toLang &&
                    installed.contains(scriptLang)
                ) {
                    effectiveFrom = scriptLang
                }
            } else if (
                effectiveFrom != TranslateLanguage.ENGLISH &&
                !installed.contains(effectiveFrom) &&
                effectiveFrom in setOf(
                    TranslateLanguage.FRENCH,
                    TranslateLanguage.SPANISH,
                    TranslateLanguage.GERMAN,
                    TranslateLanguage.PORTUGUESE,
                )
            ) {
                // Auto-detected Latin sibling pack not installed (e.g. a French/Spanish word
                // in English Twitch chat): fall back to built-in English instead of aborting.
                effectiveFrom = TranslateLanguage.ENGLISH
            }
            val missing = listOf(effectiveFrom, toLang).filter {
                it != TranslateLanguage.ENGLISH && !installed.contains(it)
            }
            if (missing.isNotEmpty()) {
                postError(
                    result,
                    "model_not_downloaded",
                    "缺少离线语言包：${missing.joinToString(", ")}，请先在离线模型管理中下载",
                )
            } else {
                runInference(effectiveFrom)
            }
        }

        if (cacheInitialized) {
            checkAndRun(installedSnapshot)
            return
        }

        refreshInstalledSnapshot { installed, err ->
            if (disposed || releaseGen.get() != genAtStart) {
                postError(result, "disposed", "Translator session was released")
            } else if (err != null || installed == null) {
                postError(result, "check_failed", err?.message ?: "Failed to check installed models")
            } else {
                checkAndRun(installed)
            }
        }
    }

    // Keep only one task in ML Kit's FIFO so later captions can overtake queued chat.
    private fun pumpNextInference() {
        val job = synchronized(inferLock) {
            if (disposed || activeInferences != 0) return
            val next = pendingInferences.poll() ?: return
            activeInferences++
            next
        }
        var managed: ManagedTranslator? = null
        fun finish() {
            managed?.let { releaseTranslatorUse(it) }
            synchronized(inferLock) { activeInferences-- }
            pumpNextInference()
        }
        fun fail(err: Exception?) {
            cacheInitialized = false
            postError(job.result, "translate_failed", err?.message ?: "Offline translation failed")
        }
        try {
            managed = acquireTranslator(job.from, job.to, job.generation)
            val client = managed?.client
            if (client == null) {
                postError(job.result, "disposed", "Translator session was released")
                finish()
                return
            }
            client.translate(job.text).addOnCompleteListener { task ->
                try {
                    if (task.isSuccessful) {
                        val elapsed = (SystemClock.elapsedRealtime() - job.startMs).coerceAtLeast(1)
                        postSuccess(
                            job.result,
                            mapOf(
                                "text" to task.result,
                                "sourceLang" to job.from,
                                "latencyMs" to elapsed.toInt(),
                                "sameLanguage" to false,
                            ),
                        )
                    } else {
                        fail(task.exception)
                    }
                } finally {
                    finish()
                }
            }
        } catch (err: Exception) {
            fail(err)
            finish()
        }
    }

    private fun releaseTranslators() {
        synchronized(inferLock) {
            releaseGen.incrementAndGet()
            pendingInferences.forEach { postError(it.result, "disposed", "Translator session was released") }
            pendingInferences.clear()
        }
        val toClose = synchronized(translatorLock) {
            evictTranslatorsLocked { true }
        }
        toClose.forEach { closeSafely(it) }
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postError(result: MethodChannel.Result, code: String, message: String) {
        mainHandler.post { result.error(code, message, null) }
    }

    fun dispose() {
        disposed = true
        cacheVersion.incrementAndGet()
        synchronized(modelOpLock) {
            modelOpQueue.clear()
            modelOpRunning = false
        }
        releaseTranslators()
        installedSnapshot = emptySet()
        cacheInitialized = false
    }
}
