package com.mystyle.purelive

import android.os.Handler
import android.os.Looper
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
import java.util.concurrent.ConcurrentHashMap

/**
 * On-device offline neural translation backed by Google ML Kit (`pure_live/offline_translate`).
 *
 * Models (~30 MB per language) are downloaded on demand onto device storage and deleted
 * cleanly when no longer needed. Zero pre-bundled weights inside the APK.
 */
internal class OfflineTranslateChannel {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val modelManager by lazy { RemoteModelManager.getInstance() }
    private val translators = ConcurrentHashMap<String, Translator>()

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(true)
            "listInstalled" -> listInstalled(result)
            "downloadModel" -> {
                val lang = call.argument<String>("lang").orEmpty()
                downloadModel(lang, result)
            }
            "deleteModel" -> {
                val lang = call.argument<String>("lang").orEmpty()
                deleteModel(lang, result)
            }
            "translate" -> {
                val text = call.argument<String>("text").orEmpty()
                val from = call.argument<String>("from") ?: "auto"
                val to = call.argument<String>("to") ?: "zh"
                val autoDownload = call.argument<Boolean>("autoDownload") ?: false
                translate(text, from, to, autoDownload, result)
            }
            else -> result.notImplemented()
        }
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

    private fun detectScriptLang(text: String, targetLang: String): String {
        var kana = 0
        var hangul = 0
        var cyrillic = 0
        var thai = 0
        var cjk = 0
        var latin = 0
        for (ch in text) {
            val code = ch.code
            when {
                code in 0x3040..0x30FF -> kana++
                code in 0xAC00..0xD7AF || code in 0x1100..0x11FF -> hangul++
                code in 0x0400..0x04FF -> cyrillic++
                code in 0x0E00..0x0E7F -> thai++
                code in 0x4E00..0x9FFF -> cjk++
                code in 0x0041..0x007A -> latin++
            }
        }
        return when {
            kana > 0 -> TranslateLanguage.JAPANESE
            hangul > 0 -> TranslateLanguage.KOREAN
            thai > 0 -> TranslateLanguage.THAI
            cyrillic > 0 -> TranslateLanguage.RUSSIAN
            cjk > latin && targetLang != TranslateLanguage.CHINESE -> TranslateLanguage.CHINESE
            else -> TranslateLanguage.ENGLISH
        }
    }

    private fun listInstalled(result: MethodChannel.Result) {
        modelManager.getDownloadedModels(TranslateRemoteModel::class.java)
            .addOnSuccessListener { models ->
                val langs = models.map { it.language }.sorted()
                postSuccess(result, langs)
            }
            .addOnFailureListener { err ->
                postError(result, "list_failed", err.message ?: "Failed to list offline models")
            }
    }

    private fun downloadModel(rawLang: String, result: MethodChannel.Result) {
        val lang = normalizeLang(rawLang)
        if (lang == null) {
            postError(result, "unsupported_lang", "Unsupported offline language: $rawLang")
            return
        }
        val model = TranslateRemoteModel.Builder(lang).build()
        val conditions = DownloadConditions.Builder().build()
        modelManager.download(model, conditions)
            .addOnSuccessListener { postSuccess(result, mapOf("lang" to lang, "installed" to true)) }
            .addOnFailureListener { err ->
                postError(result, "download_failed", err.message ?: "Failed to download offline model ($lang)")
            }
    }

    private fun deleteModel(rawLang: String, result: MethodChannel.Result) {
        val lang = normalizeLang(rawLang)
        if (lang == null) {
            postError(result, "unsupported_lang", "Unsupported offline language: $rawLang")
            return
        }
        translators.entries.removeIf { (k, v) ->
            val match = k.startsWith("$lang->") || k.endsWith("->$lang")
            if (match) v.close()
            match
        }
        val model = TranslateRemoteModel.Builder(lang).build()
        modelManager.deleteDownloadedModel(model)
            .addOnSuccessListener { postSuccess(result, mapOf("lang" to lang, "deleted" to true)) }
            .addOnFailureListener { err ->
                postError(result, "delete_failed", err.message ?: "Failed to delete offline model ($lang)")
            }
    }

    private fun translate(
        text: String,
        rawFrom: String,
        rawTo: String,
        autoDownload: Boolean,
        result: MethodChannel.Result,
    ) {
        val clean = text.trim()
        if (clean.isEmpty()) {
            postSuccess(result, mapOf("text" to "", "sourceLang" to rawFrom, "latencyMs" to 0))
            return
        }
        val toLang = normalizeLang(rawTo) ?: TranslateLanguage.CHINESE
        val fromLang = if (rawFrom.isBlank() || rawFrom.equals("auto", ignoreCase = true)) {
            detectScriptLang(clean, toLang)
        } else {
            normalizeLang(rawFrom) ?: detectScriptLang(clean, toLang)
        }
        if (fromLang == toLang) {
            postSuccess(result, mapOf("text" to clean, "sourceLang" to fromLang, "latencyMs" to 0))
            return
        }

        val startMs = SystemClock.elapsedRealtime()
        val key = "$fromLang->$toLang"
        val translator = translators.computeIfAbsent(key) {
            val options = TranslatorOptions.Builder()
                .setSourceLanguage(fromLang)
                .setTargetLanguage(toLang)
                .build()
            Translation.getClient(options)
        }

        fun runInference() {
            translator.translate(clean)
                .addOnSuccessListener { translated ->
                    val elapsed = (SystemClock.elapsedRealtime() - startMs).coerceAtLeast(1)
                    postSuccess(
                        result,
                        mapOf("text" to translated, "sourceLang" to fromLang, "latencyMs" to elapsed.toInt()),
                    )
                }
                .addOnFailureListener { err ->
                    postError(result, "translate_failed", err.message ?: "Offline translation failed")
                }
        }

        if (autoDownload) {
            translator.downloadModelIfNeeded(DownloadConditions.Builder().build())
                .addOnSuccessListener { runInference() }
                .addOnFailureListener { err ->
                    postError(result, "model_download_failed", err.message ?: "Failed to prepare offline model")
                }
        } else {
            modelManager.getDownloadedModels(TranslateRemoteModel::class.java)
                .addOnSuccessListener { models ->
                    val installed = models.map { it.language }.toSet()
                    val missing = listOf(fromLang, toLang).filter { it != TranslateLanguage.ENGLISH && !installed.contains(it) }
                    if (missing.isNotEmpty()) {
                        postError(
                            result,
                            "model_not_downloaded",
                            "缺少离线语言包：${missing.joinToString(", ")}，请先在离线模型管理中下载",
                        )
                    } else {
                        runInference()
                    }
                }
                .addOnFailureListener { err ->
                    postError(result, "check_failed", err.message ?: "Failed to check installed models")
                }
        }
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postError(result: MethodChannel.Result, code: String, message: String) {
        mainHandler.post { result.error(code, message, null) }
    }

    fun dispose() {
        translators.values.forEach { it.close() }
        translators.clear()
    }
}
