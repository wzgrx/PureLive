package com.mystyle.purelive.astra

import android.app.UiModeManager
import android.net.wifi.WifiManager
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterView
import android.app.Activity
import android.os.Build
import android.provider.MediaStore
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import java.io.File
import android.content.pm.PackageManager
import android.content.res.Configuration
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Back navigation always uses the Flutter embedding, never a second method channel.
@androidx.media3.common.util.UnstableApi
class MainActivity : FlutterActivity() {
    private var resumedForBack = false
    private val tvEditor = TvEditor(this, ::observeDialogBack) { resumedForBack }
    private val televisionDevice by lazy { detectTelevision() }

    @Suppress("DEPRECATION")
    private fun detectTelevision(): Boolean {
        // Older TVs may report only FEATURE_TELEVISION. Keep positive
        // system evidence across wake-ups, never a manual layout choice.
        val device = getSharedPreferences("astra-device", Context.MODE_PRIVATE)
        if (device.getBoolean("confirmedTelevision", false)) return true
        val television = packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_TELEVISION) ||
            (resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK) == Configuration.UI_MODE_TYPE_TELEVISION ||
            (getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager)?.currentModeType ==
                Configuration.UI_MODE_TYPE_TELEVISION
        if (television) device.edit().putBoolean("confirmedTelevision", true).apply()
        return television
    }

    private val legacyTvBack = LegacyTvBack()
    private val updates = UpdateInstaller(this)
    private var dispatchingNativeBack = false

    private fun cancelBackPresses() = legacyTvBack.cancel()

    private fun legacyNavigationKey(code: Int) = Build.VERSION.SDK_INT < 33 &&
        (code == KeyEvent.KEYCODE_BACK || code == KeyEvent.KEYCODE_ESCAPE ||
            code == KeyEvent.KEYCODE_BUTTON_B) && televisionDevice

    private fun observeDialogBack(event: KeyEvent, owner: Any, preIme: Boolean): Boolean =
        legacyNavigationKey(event.keyCode) && legacyTvBack.observeDialog(event, owner, preIme)

    // Window focus and Activity lifecycle arrive independently. A paused
    // Activity can still report focus while the next window is starting.
    private fun activeBackWindow() =
        resumedForBack && hasWindowFocus() && !tvEditor.showing && !isFinishing && !isDestroyed

    private fun legacyBackWindow() = activeBackWindow() && !recordingFolders.showing

    override fun onPause() {
        updates.cancel()
        resumedForBack = false
        cancelBackPresses()
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        if (!hasFocus) cancelBackPresses()
        super.onWindowFocusChanged(hasFocus)
    }

    // Diagnostics carry a fixed phase only. They never request navigation,
    // record a key code or identify a remote, a room or a viewer.
    private fun backPhase(phase: String) {
        if (ready) runCatching { intake?.invokeMethod("tvBackPhase", phase) }
    }

    @Deprecated("Legacy system Back goes through the Flutter embedding.")
    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (Build.VERSION.SDK_INT < 33 && televisionDevice) {
            if (!legacyBackWindow()) return
            // Activity.onKeyUp can invoke this synchronously inside the
            // native dispatch. It cannot belong to another remote's Down.
            val action = if (dispatchingNativeBack) LegacyTvBack.Result.ANDROID
                else legacyTvBack.finishForSystem()
            when (action) {
                LegacyTvBack.Result.POP -> backPhase("paired")
                LegacyTvBack.Result.ANDROID -> backPhase("system")
                LegacyTvBack.Result.CONSUMED -> {
                    backPhase("ignored")
                    return
                }
            }
        }
        super.onBackPressed()
    }

    @Suppress("DEPRECATION")
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (!legacyNavigationKey(event.keyCode)) {
            return super.dispatchKeyEvent(event)
        }
        val focus = currentFocus
        if (event.keyCode != KeyEvent.KEYCODE_BACK) {
            val flutter = focus == null || focus is FlutterView
            if (legacyTvBack.consumeShortcut(event, flutter, legacyBackWindow())) return true
            return super.dispatchKeyEvent(event)
        }
        val action = legacyTvBack.handle(event, focus == null || focus is FlutterView, legacyBackWindow())
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
            backPhase(if (action == LegacyTvBack.Result.ANDROID) "delegated" else "down")
        }
        return when (action) {
            LegacyTvBack.Result.ANDROID -> {
                val previous = dispatchingNativeBack
                dispatchingNativeBack = true
                try {
                    super.dispatchKeyEvent(event)
                } finally {
                    dispatchingNativeBack = previous
                }
            }
            LegacyTvBack.Result.CONSUMED -> {
                if (event.action == KeyEvent.ACTION_UP) backPhase("ignored")
                true
            }
            LegacyTvBack.Result.POP -> {
                // The tracker has already finished this device's press.
                // Do not pair a second device's Down with this Up.
                backPhase("up")
                super.onBackPressed()
                true
            }
        }
    }

    private val export by lazy { ClipExporter(applicationContext) }
    private var writing: Pair<File, MethodChannel.Result>? = null

    private fun stageDocument(value: String?, limit: Int?, result: MethodChannel.Result) {
        val uri = value?.let { android.net.Uri.parse(it) }
        if (uri == null || uri.scheme != "content" || uri.authority.isNullOrBlank() ||
            limit == null || limit !in 1..536870912) {
            result.error("document","Invalid document selection",null)
            return
        }
        val owner = applicationContext
        Thread {
            var temp: File? = null
            try {
                val target = File.createTempFile("astra-pick-", ".tmp", owner.cacheDir)
                temp = target
                // A size reported by a document provider may be null or stale.
                requireNotNull(owner.contentResolver.openInputStream(uri)).use { input ->
                    target.outputStream().use { output ->
                        val buffer = ByteArray(65536)
                        var total = 0L
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            total += n
                            require(n > 0 && total <= limit)
                            output.write(buffer,0,n)
                        }
                        require(total > 0)
                    }
                }
                runOnUiThread {
                    if (isDestroyed || host == null) target.delete()
                    else result.success(target.absolutePath)
                }
            } catch (e: Exception) {
                temp?.delete()
                runOnUiThread { result.error("document","Document unavailable or too large",null) }
            }
        }.start()
    }

    private fun shareFrame(bytes: ByteArray?, result: MethodChannel.Result) {
        if (bytes == null || bytes.isEmpty() || televisionDevice) { result.success(false); return }
        Thread {
            val uri = runCatching {
                val folder = File(cacheDir, "shared-frames").apply { mkdirs() }
                val expire = System.currentTimeMillis() - 86400000L
                folder.listFiles()?.filter { it.isFile && it.lastModified() < expire }?.forEach { it.delete() }
                val file = File.createTempFile("PureLive-", ".png", folder)
                file.writeBytes(bytes)
                androidx.core.content.FileProvider.getUriForFile(this, packageName + ".frames", file)
            }.getOrNull()
            runOnUiThread {
                if (uri == null || isFinishing || isDestroyed) { result.success(false); return@runOnUiThread }
                val ok = runCatching {
                    val share = Intent(Intent.ACTION_SEND).apply {
                        type = "image/png"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        clipData = android.content.ClipData.newUri(contentResolver, "PureLive", uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(Intent.createChooser(share, SystemLabels["分享截图"]))
                }.isSuccess
                result.success(ok)
            }
        }.start()
    }

    private fun saveFrame(bytes: ByteArray?,result: MethodChannel.Result) {
        if (bytes == null || bytes.size !in 8..40000000 || Build.VERSION.SDK_INT < 29) {
            result.error("storage","System picture directory unavailable",null)
            return
        }
        Thread {
            var pending: android.net.Uri? = null
            val ok = try {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME,"PureLive-"+System.currentTimeMillis()+".png")
                    put(MediaStore.MediaColumns.MIME_TYPE,"image/png")
                    put(MediaStore.MediaColumns.RELATIVE_PATH,"Pictures/PureLive")
                    put(MediaStore.MediaColumns.IS_PENDING,1)
                }
                val uri=requireNotNull(contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
                pending=uri
                requireNotNull(contentResolver.openOutputStream(uri)).use { it.write(bytes) }
                val ready=ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING,0) }
                check(contentResolver.update(uri,ready,null,null)==1)
                true
            } catch (_: Exception) {
                pending?.let { runCatching { contentResolver.delete(it,null,null) } }
                false
            }
            runOnUiThread { result.success(ok) }
        }.start()
    }

    private fun saveDocument(input: String, result: MethodChannel.Result, update: Boolean = false,
                             library: String? = null) {
        if (writing != null) { result.error("busy", "Export pending", null); return }
        try {
            val file = File(input).canonicalFile
            require(file.isFile)
            if (update) {
                val root = File(filesDir, "astra-v1/updates").canonicalFile
                require(file.parentFile?.parentFile == root && file.extension == "apk")
            } else {
                require(file == recordingInput(applicationContext, input, library, allowText = true))
            }
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = when (file.extension) {
                    "apk" -> "application/vnd.android.package-archive"
                    "mp4" -> "video/mp4"
                    "ts" -> "video/mp2t"
                    "flv" -> "video/x-flv"
                    "xml" -> "application/xml"
                    "jsonl" -> "application/x-ndjson"
                    "aac" -> "audio/aac"
                    "m4a" -> "audio/mp4"
                    "mp3" -> "audio/mpeg"
                    "webm" -> "video/webm"
                    "mkv" -> "video/x-matroska"
                    else -> "application/octet-stream"
                }
                putExtra(Intent.EXTRA_TITLE, file.name)
            }
            val target = intent.resolveActivity(packageManager)
            if (target == null || target.packageName == "com.android.tv.frameworkpackagestubs") {
                if (Build.VERSION.SDK_INT < 29) {
                    result.error("no-picker", "No document provider", null)
                    return
                }
                val type = intent.type ?: "application/octet-stream"
                Thread {
                    val resolver = contentResolver
                    var created: android.net.Uri? = null
                    try {
                        val metadata = ContentValues().apply {
                            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                            put(MediaStore.MediaColumns.MIME_TYPE, type)
                            put(MediaStore.MediaColumns.RELATIVE_PATH, "Download/PureLive")
                            put(MediaStore.MediaColumns.IS_PENDING, 1)
                        }
                        val uri = requireNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, metadata))
                        created = uri
                        requireNotNull(resolver.openOutputStream(uri)).use { out ->
                            file.inputStream().use { it.copyTo(out, 256 * 1024) }
                        }
                        val ready = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                        check(resolver.update(uri, ready, null, null) == 1)
                        runOnUiThread { result.success("downloads") }
                    } catch (e: Exception) {
                        created?.let {
                            try { resolver.delete(it, null, null) } catch (_: Exception) { /* best effort */ }
                        }
                        runOnUiThread { result.error("write", e.javaClass.simpleName, null) }
                    }
                }.start()
                return
            }
            writing = file to result
            startActivityForResult(intent, 6344)
        } catch (e: Exception) {
            writing = null
            result.error("export", e.javaClass.simpleName, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (recordingFolders.receive(requestCode,resultCode,data)) return
        if (movies?.receive(requestCode,resultCode,data)==true) return
        val pending = writing
        if (requestCode != 6344 || pending == null) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        writing = null
        val uri = data?.data
        val (file, response) = pending
        if (resultCode != Activity.RESULT_OK || uri == null) {response.success(false); return}
        Thread {
            try {
                requireNotNull(contentResolver.openOutputStream(uri)).use { out ->
                    file.inputStream().use { it.copyTo(out, 256 * 1024) }
                }
                runOnUiThread { response.success(true) }
            } catch (e: Exception) {
                runOnUiThread { response.error("write", e.javaClass.simpleName, null) }
            }
        }.start()
    }

    private var floating: MethodChannel? = null
    private val picture by lazy { PlaybackPicture(this) }
    private var autoPip = false
    private var mediaMuted: Boolean? = null
    private var mediaWaiting = false
    private var closingOwner = 0
    // A single task can outlive several decoder IDs while renewing a URL.
    // A late report may retire that decoder, but must not restart the task.
    private var playbackTaskRemoved = false
    private var pictureOwner = 0
    private var reportSerial = 0L
    private var pipRatio = 1778
    private var useSystemPip = true
    private var pipScale = 1.0
    private var pipPreset = 1.0
    private var pipPlacement = ""
    private var currentOutput: Long? = null
    private var panel: VideoOverlay? = null
    private var overlayId = 0L
    private var activePlayback = 0
    private var keepPlayback = false
    private var mediaPlaying = false
    private var mediaTitle = "PureLive"
    private var mediaSubtitle = ""
    private var mediaClock: PlaybackService.Track? = null
    private var artworkRevision = 0L
    private var openingOverlaySettings = false

    internal fun inSystemPicture(id: Int): Boolean =
        id > 0 && activePlayback == id && Build.VERSION.SDK_INT >= 26 && isInPictureInPictureMode

    internal fun showsPicture(id: Int): Boolean =
        id>0 && activePlayback==id && (panel!=null || inSystemPicture(id))

    private fun sendWindow(id: Int, mode: String) {
        if (id>0) floating?.invokeMethod("androidPicture",mapOf("id" to id,"mode" to mode,
            "tucked" to (panel?.tucked==true),
            "window" to if (mode=="floating" && panel!=null && activePlayback==id) overlayId else null))
    }

    internal fun lostPlaybackService(channel: MethodChannel, id: Int, removed: Boolean) {
        if (id<=0 || id!=activePlayback || channel !== floating || isDestroyed) return
        val closePicture=removed && inSystemPicture(id)
        if (removed) playbackTaskRemoved=true
        val oldOutput=currentOutput
        val orphan=panel
        panel=null
        closingOwner=id
        pictureOwner=0
        activePlayback=0
        mediaPlaying=false
        mediaWaiting=false
        mediaMuted=null
        mediaTitle="PureLive"
        mediaSubtitle=""
        mediaClock=null
        autoPip=false
        currentOutput=null
        refreshPicture()
        runCatching { orphan?.close() }
        runCatching { oldOutput?.let { videos?.pauseOutput(it) } }
        val action=if (removed) "removed" else "stop"
        channel.invokeMethod("media",mapOf("id" to id,"command" to action))
        if (orphan!=null || closePicture) sendWindow(id,"dismissed")
        // Only the surviving PiP activity belonging to this task may be
        // finished. A new intent or another playback cancels this action.
        if (closePicture) {
            val serial=reportSerial
            window.decorView.post {
                if (playbackTaskRemoved && serial==reportSerial && floating===channel && activePlayback==0 &&
                    !isDestroyed && !isFinishing && Build.VERSION.SDK_INT>=26 &&
                    isInPictureInPictureMode) finishAndRemoveTask()
            }
        }
    }

    private fun reportPlayback(): Boolean {
        if (playbackTaskRemoved) return false
        val channel=floating ?: return false
        val keep=keepPlayback || panel!=null || inSystemPicture(activePlayback)
        return PlaybackService.update(applicationContext,channel,
            if (keep) activePlayback else 0,mediaPlaying,mediaTitle,mediaSubtitle,mediaClock,mediaWaiting,artworkRevision)
    }

    private fun overlayAvailable(): Boolean =
        Build.VERSION.SDK_INT>=26 && !useSystemPip && currentOutput!=null &&
            android.provider.Settings.canDrawOverlays(this)

    private fun refreshPicture() {
        val video=activePlayback>0 && mediaMuted!=null && !mediaWaiting && !televisionDevice
        picture.apply(if (video) activePlayback else 0,pipRatio,video && mediaPlaying,mediaMuted,
            video && autoPip && !openingOverlaySettings && !overlayAvailable() && panel==null)
    }

    private fun endPanel(dismiss: Boolean) {
        val window=panel ?: return
        panel=null
        window.close()
        reportPlayback()
        refreshPicture()
        sendWindow(activePlayback,if (dismiss) "dismissed" else "normal")
    }

    private fun showPanel(): Boolean {
        if (Build.VERSION.SDK_INT<26 || useSystemPip || !android.provider.Settings.canDrawOverlays(this) ||
            activePlayback<=0 || !mediaPlaying || isFinishing || isDestroyed) return false
        if (panel!=null) return true
        val target=currentOutput ?: return false
        val sessions=videos ?: return false
        val playback=activePlayback
        val token=android.os.SystemClock.elapsedRealtimeNanos()
        lateinit var window: VideoOverlay
        window=VideoOverlay(this,target,{ command ->
            if (activePlayback==playback && panel===window) {
                floating?.invokeMethod("media",mapOf("id" to playback,"command" to command))
            }
        },{ if (panel===window) endPanel(true) },{ ratio,anchor,factor ->
            if (panel===window && activePlayback==playback && currentOutput==target &&
                !playbackTaskRemoved && ratio==pipRatio) {
                pipPlacement=anchor
                pipScale=factor*pipPreset
                floating?.invokeMethod("overlayPlaced",mapOf(
                    "id" to playback, "output" to target, "ratio" to ratio,"window" to token,
                    "position" to anchor, "factor" to factor))
            }
        })
        if (!window.show(pipRatio,pipScale,pipPreset,pipPlacement) { view ->
            sessions.borrowVideo(target,view,window::videoAspect) { if (panel===window) endPanel(true) }
        }) return false
        overlayId=token
        panel=window
        if (!reportPlayback()) {
            endPanel(false)
            return false
        }
        window.state(mediaPlaying)
        refreshPicture()
        sendWindow(playback,"floating")
        return true
    }

    private fun overlaySettings(): Boolean {
        if (Build.VERSION.SDK_INT<26) return false
        return try {
            openingOverlaySettings=true
            refreshPicture()
            startActivity(Intent(android.provider.Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                android.net.Uri.parse("package:"+packageName)))
            true
        } catch (_: RuntimeException) {
            openingOverlaySettings=false
            refreshPicture()
            false
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        panel?.configurationChanged()
    }

    private var appeared = false
    private var stoppedWithPicture = false

    private fun enterFloating(id: Int,automatic: Boolean=false): Boolean {
        if (id!=activePlayback || !mediaPlaying || mediaMuted==null || mediaWaiting ||
            openingOverlaySettings || televisionDevice) return false
        refreshPicture()
        return picture.enter(id,automatic)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (!autoPip || !mediaPlaying || activePlayback<=0 || mediaMuted==null ||
            isChangingConfigurations || openingOverlaySettings || inSystemPicture(activePlayback)) return
        if (!runCatching { showPanel() }.getOrDefault(false)) enterFloating(activePlayback,true)
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, config: Configuration) {
        super.onPictureInPictureModeChanged(inPip,config)
        if (inPip) {
            if(activePlayback<=0) return
            appeared=true
            stoppedWithPicture=false
            pictureOwner=activePlayback
            if (!reportPlayback()) {
                floating?.invokeMethod("media",mapOf("id" to activePlayback,"command" to "unavailable"))
            }
        } else {
            reportPlayback()
            // Some launchers report onStop before announcing PiP exit. A
            // screen-off event alone leaves us in PiP and is not a dismissal.
            if (appeared && !isChangingConfigurations && (stoppedWithPicture || isFinishing)) {
                dismissPicture()
                return
            }
        }
        sendWindow(pictureOwner,if(inPip) "floating" else "normal")
    }

    private fun dismissPicture() {
        appeared=false
        stoppedWithPicture=false
        sendWindow(pictureOwner,"dismissed")
        pictureOwner=0
    }

    override fun onStart() {
        super.onStart()
        videos?.windowVisibility(true)
        stoppedWithPicture=false
        PlaybackService.visibility(floating,false)
    }

    override fun onResume() {
        super.onResume()
        if (ready) intake?.let { SharedDocuments.listen(it) }
        resumedForBack = true
        videos?.windowVisibility(true)
        openingOverlaySettings=false
        endPanel(false)
        LiveNotices.visible=true
        if (!isFinishing && (Build.VERSION.SDK_INT < 26 || !isInPictureInPictureMode)) {
            playbackTaskRemoved=false
            appeared=false
            pictureOwner=0
        }
        refreshPicture()
    }

    override fun onTrimMemory(level: Int) {
        videos?.discardStandby()
        // UI_HIDDEN is a normal transition when the overlay takes over.
        if (level>=android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW &&
            level!=android.content.ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) panel?.trimComments()
        super.onTrimMemory(level)
    }

    override fun onStop() {
        resumedForBack = false
        videos?.windowVisibility(false)
        tvEditor.close()
        cancelBackPresses()
        if (!isChangingConfigurations) {
            PlaybackService.visibility(floating,true)
            ScreenMovie.end()
        }
        videos?.discardStandby()
        if (appeared && !isChangingConfigurations) {
            if (isFinishing || !inSystemPicture(pictureOwner)) dismissPicture()
            else stoppedWithPicture=true
        }
        controls?.restore()
        LiveNotices.visible=false
        super.onStop()
    }

    private var alerts: MethodChannel? = null
    private var alertReady=false
    private var permissionReply: MethodChannel.Result? = null
    private var networkReply: MethodChannel.Result? = null
    private val localNetwork = "android.permission.ACCESS_LOCAL_NETWORK"

    private fun localAccess(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 37 ||
            checkSelfPermission(localNetwork) == PackageManager.PERMISSION_GRANTED) {
            result.success("allowed")
            return
        }
        if (isFinishing || isDestroyed || networkReply != null || permissionReply != null) {
            result.success("busy")
            return
        }
        networkReply = result
        try {
            requestPermissions(arrayOf(localNetwork), 6391)
        } catch (_: RuntimeException) {
            networkReply = null
            result.success("unavailable")
        }
    }

    override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<out String>,grantResults:IntArray) {
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if (requestCode == 6391) {
            val pending = networkReply
            networkReply = null
            val allowed = Build.VERSION.SDK_INT < 37 ||
                checkSelfPermission(localNetwork) == PackageManager.PERMISSION_GRANTED
            pending?.success(when {
                allowed -> "allowed"
                grantResults.isEmpty() -> "cancelled"
                else -> "denied"
            })
        } else if (requestCode == 6389) {
            permissionReply?.success(LiveNotices.allowed(this))
            permissionReply=null
        }
    }

    private var recorder: MethodChannel? = null
    private val recordingFolders=RecordingFolders(this, ::observeDialogBack)
    private var host: MethodChannel? = null
    private var intake: MethodChannel? = null
    private var ready = false
    private fun refreshSystemLabels() {
        // Each surface is optional. Failure to update a system channel must
        // not discard an active notification or invalidate a media command.
        runCatching { LiveNotices.refreshLabels(this) }
        runCatching { PlaybackService.refreshLabels(this) }
        runCatching { RecordingService.refreshLabels(this) }
        runCatching { ScreenMovie.refreshLabels(this) }
        runCatching { MirrorIndicator.refreshLabels(this) }
        runCatching { panel?.refreshLabels() }
        picture.invalidateLabels()
        refreshPicture()
    }

    private fun takeShortcut(): String? {
        val target = intent ?: return null
        if (target.action != packageName + ".LAUNCH_ENTRY") return null
        val key = target.getStringExtra("entry") ?: return null
        target.removeExtra("entry")
        return key.takeIf { it == "search" || it == "records" || it.matches(Regex("room[.][a-f0-9]{24}")) }
    }

    @android.annotation.TargetApi(25)
    private fun publishEntries(titles: List<*>, labels: Map<*,*>?): Boolean {
        val launcher = getSystemService(android.content.pm.ShortcutManager::class.java) ?: return false
        if (launcher.isRateLimitingActive) return false
        val entries = mutableListOf<android.content.pm.ShortcutInfo>()
        fun add(key: String, title: String, icon: Int) {
            val entry = Intent(this, MainActivity::class.java)
                .setAction(packageName + ".LAUNCH_ENTRY")
                .putExtra("entry", key)
            entries.add(android.content.pm.ShortcutInfo.Builder(this, key)
                .setIntent(entry).setRank(entries.size).setShortLabel(title)
                .setIcon(android.graphics.drawable.Icon.createWithResource(this, icon)).build())
        }
        for (row in titles.take(2)) {
            if (row !is Map<*, *>) continue
            val key = row["id"]
            val name = row["title"]
            if (key is String && name is String && name.isNotBlank() && key.matches(Regex("room[.][a-f0-9]{24}"))) {
                add(key,name,R.drawable.shortcut_recent)
            }
        }
        add("search",labels?.get("search") as? String ?: SystemLabels["搜索直播"],R.drawable.shortcut_search)
        add("records",labels?.get("records") as? String ?: SystemLabels["录制中心"],R.drawable.shortcut_record)
        return launcher.setDynamicShortcuts(entries.take(launcher.maxShortcutCountPerActivity))
    }

    private val earlyShares = mutableListOf<String>()

    // The Android app picker may send a launcher intent into the task it
    // is about to share. A task started via SEND or VIEW can then receive a
    // second activity above the pending permission dialog. Keep the original
    // Flutter owner and let the system deliver the projection result to it.
    private var duplicateLauncher = false

    // FlutterActivity normally starts Dart during super.onCreate(), before
    // finish() can run. Supply an unstarted, plugin-free engine only for the
    // redundant window, and release it with that window.
    override fun provideFlutterEngine(context: Context): FlutterEngine? =
        if (duplicateLauncher) FlutterEngine(context, null, false) else super.provideFlutterEngine(context)

    override fun shouldDestroyEngineWithHost(): Boolean =
        duplicateLauncher || super.shouldDestroyEngineWithHost()

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        duplicateLauncher = savedInstanceState == null && intent.action == Intent.ACTION_MAIN &&
            intent.hasCategory(Intent.CATEGORY_LAUNCHER) && !isTaskRoot &&
            Build.VERSION.SDK_INT >= 34 && runCatching {
                getSystemService(android.app.ActivityManager::class.java).appTasks.any { task ->
                    val info = task.taskInfo
                    info != null && info.taskId == taskId && info.baseActivity == componentName
                }
            }.getOrDefault(false)
        super.onCreate(savedInstanceState)
        if (duplicateLauncher) {
            finish()
            return
        }
        // A restored Activity retains the original launch Intent. The
        // application queue survives a configuration change independently.
        if (savedInstanceState == null) SharedDocuments.receive(applicationContext, intent)
    }

    private fun takeSharedText(source: Intent?): String? {
        val intent = source ?: return null
        val value = when (intent.action) {
            Intent.ACTION_SEND -> {
                if (intent.type?.substringBefore(';')?.trim() != "text/plain") return null
                val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)
                intent.removeExtra(Intent.EXTRA_TEXT)
                text?.takeIf { it.length in 1..16384 }?.toString()
            }
            Intent.ACTION_VIEW -> {
                val page = intent.data ?: return null
                if (page.scheme !in setOf("purelive-share", "purelive", "mystyle") ||
                    page.host != "share" || page.userInfo != null || page.port != -1) return null
                intent.data = null
                page.toString()
            }
            else -> null
        }
        return value?.takeIf { it.length in 1..16384 && it.isNotBlank() }
    }

    // New intents can arrive before Flutter installs its intake listener.
    // Drain the previous intent before replacing it. Do not truncate a URL.
    private fun queueInitialShare() {
        val text = takeSharedText(intent) ?: return
        if (earlyShares.size < 12 && !earlyShares.contains(text)) earlyShares.add(text)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        playbackTaskRemoved=false
        reportSerial++
        if (!ready) queueInitialShare()
        setIntent(intent)
        SharedDocuments.receive(applicationContext, intent)
        RecordingService.incoming(intent)
        if (ready && intent.action == packageName + ".LAUNCH_ENTRY") intake?.invokeMethod("shortcutReady", null)
        if (alertReady) LiveNotices.consume(this,intent)?.let { alerts?.invokeMethod("open",it) }
        if (ready) takeSharedText(intent)?.let { intake?.invokeMethod("share", it) }
    }

    private var multicast: WifiManager.MulticastLock? = null
    private fun releaseMulticast() {
        val lock = multicast
        multicast = null
        if (lock?.isHeld == true) runCatching {
            lock.setReferenceCounted(false)
            lock.release()
        }
    }
    private var vault: DeviceVault? = null
    private var visitors: VisitorPages? = null
    private var publicHttp: PublicSiteHttp? = null
    private var videos: VideoSessions? = null
    private var movies: ScreenMoviePrompt? = null
    private var mirrorRecorder: MirrorRecorder? = null
    private var mirrorIndicator: MethodChannel? = null
    private var controls: DeviceControls? = null

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        if (duplicateLauncher) return
        updates.cancel()
        resumedForBack = false
        cancelBackPresses()
        permissionReply?.success(false)
        permissionReply = null
        networkReply?.success("cancelled")
        networkReply = null
        alertReady = false
        alerts?.setMethodCallHandler(null)
        alerts = null
        RecordingService.detach(recorder)
        recorder = null
        tvEditor.close()
        recordingFolders.detach()
        host?.setMethodCallHandler(null)
        host = null
        writing?.second?.error("closed", "Export disconnected", null)
        writing = null
        appeared = false
        reportSerial++
        pictureOwner=0
        closingOwner=0
        playbackTaskRemoved=false
        mediaWaiting=false
        mediaMuted=null
        ready = false
        panel?.close()
        panel=null
        currentOutput=null
        activePlayback=0
        keepPlayback=false
        mediaPlaying=false
        mediaTitle="PureLive"
        mediaSubtitle=""
        mediaClock=null
        refreshPicture()
        PlaybackService.detach(floating)
        floating?.setMethodCallHandler(null)
        floating = null
        autoPip = false
        SharedDocuments.detach(intake)
        intake?.setMethodCallHandler(null)
        intake = null
        export.dispose()
        releaseMulticast()
        vault?.dispose()
        vault = null
        publicHttp?.dispose()
        publicHttp = null
        visitors?.dispose()
        visitors = null
        controls?.close()
        controls=null
        mirrorRecorder?.detach()
        mirrorRecorder = null
        MirrorIndicator.detach(mirrorIndicator)
        mirrorIndicator=null
        movies?.detach()
        movies = null
        videos?.dispose()
        videos = null
        super.cleanUpFlutterEngine(engine)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        if (duplicateLauncher) return
        super.configureFlutterEngine(engine)
        recorder = RecordingService.bind(this,engine.dartExecutor.binaryMessenger) { intent }
        val backgroundGuide = BackgroundGuide(this)
        alerts=MethodChannel(engine.dartExecutor.binaryMessenger,"astra/alerts").also { channel ->
            channel.setMethodCallHandler { call,result ->
                try {
                    when (call.method) {
                        "ready" -> {
                            alertReady=true
                            result.success(LiveNotices.consume(this,intent))
                        }
                        "backgroundStatus" -> result.success(backgroundGuide.read())
                        "backgroundPage" -> result.success(backgroundGuide.open(call.arguments as? String))
                        "permission" -> result.success(LiveNotices.allowed(this))
                        "request" -> {
                            if (Build.VERSION.SDK_INT>=33 && checkSelfPermission(
                                android.Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED) {
                                if (permissionReply!=null || networkReply!=null) result.success(false)
                                else {
                                    permissionReply=result
                                    requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),6389)
                                }
                            } else result.success(LiveNotices.allowed(this))
                        }
                        "configure" -> result.success(LiveNotices.configure(this,call.arguments as Map<*,*>))
                        "observe" -> {
                            result.success(LiveNotices.observe(this,call.arguments as Map<*,*>))
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    if (permissionReply===result) permissionReply=null
                    result.error("alerts","Notification request failed",null)
                }
            }
        }
        vault = DeviceVault(engine.dartExecutor.binaryMessenger)
        visitors = VisitorPages(this, engine.dartExecutor.binaryMessenger)
        publicHttp = PublicSiteHttp(engine.dartExecutor.binaryMessenger)
        engine.platformViewsController.registry.registerViewFactory(
            "astra/account", AccountBrowserFactory(engine.dartExecutor.binaryMessenger)
        )
        controls = DeviceControls(this,engine.dartExecutor.binaryMessenger)
        videos = VideoSessions(applicationContext, engine, televisionDevice)
        movies = ScreenMoviePrompt(this,engine.dartExecutor.binaryMessenger)
        mirrorRecorder = MirrorRecorder(applicationContext, engine)
        mirrorIndicator=MirrorIndicator.bind(applicationContext,engine.dartExecutor.binaryMessenger)
        floating = MethodChannel(engine.dartExecutor.binaryMessenger, "astra/window").apply {
            PlaybackService.attach(this@MainActivity,this)
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "auto" -> {
                        if (call.argument<Int>("id")==activePlayback) {
                            autoPip=call.argument<Boolean>("enabled")==true
                            refreshPicture()
                        }
                        result.success(null)
                    }
                    "enter" -> result.success(enterFloating(call.argument<Int>("id") ?: 0))
                    "overlayAllowed" -> result.success(Build.VERSION.SDK_INT>=26 &&
                        android.provider.Settings.canDrawOverlays(this@MainActivity))
                    "overlaySettings" -> result.success(overlaySettings())
                    "overlayChat" -> {
                        val view=panel
                        val data=call.argument<Map<*,*>>("paint")
                        val owns=floating===this && !isDestroyed && !playbackTaskRemoved &&
                            call.argument<Int>("id")==activePlayback && activePlayback>0 &&
                            call.argument<Number>("window")?.toLong()==overlayId &&
                            call.argument<Number>("output")?.toLong()==currentOutput
                        if (!owns || view==null || view.output!=currentOutput || data==null) {
                            result.success(null)
                        } else {
                            val font=data["typeface"] as? String
                            if (font==null) result.success(view.comments(data))
                            else view.selectFont(font) { result.success(emptyList<Int>()) }
                        }
                    }
                    "artwork" -> {
                        val id=call.argument<Int>("id") ?: 0
                        val revision=call.argument<Number>("revision")?.toLong()
                        val image=call.argument<ByteArray>("image")
                        result.success(id>0 && id==activePlayback && floating===this &&
                            keepPlayback && !mediaWaiting && revision==artworkRevision &&
                            image!=null && PlaybackService.artwork(this,id,artworkRevision,image))
                    }
                    "playback" -> {
                        val id=call.argument<Int>("id") ?: 0
                        if (floating!==this) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        if (id>0 && playbackTaskRemoved) {
                            // A renewal or auto-advance already queued on Dart can
                            // have a different id. Stop its real surface as well.
                            val output=call.argument<Number>("output")?.toLong()
                            runCatching { output?.let { videos?.pauseOutput(it) } }
                            if (id!=closingOwner) {
                                closingOwner=id
                                invokeMethod("media",mapOf("id" to id,"command" to "removed"))
                            }
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        if (id>0 && id==closingOwner) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        if (id>0 && id!=activePlayback) {
                            reportSerial++
                            closingOwner=0
                        }
                        val old=activePlayback
                        activePlayback=id
                        autoPip=id>0 && call.argument<Boolean>("auto")==true
                        pipRatio=(call.argument<Int>("ratio") ?: 1778).coerceIn(430,2320)
                        pipScale=call.argument<Double>("scale") ?: 1.0
                        pipPreset=call.argument<Double>("preset") ?: 1.0
                        pipPlacement=call.argument<String>("placement").orEmpty()
                        useSystemPip=call.argument<Boolean>("system")!=false
                        currentOutput=call.argument<Number>("output")?.toLong()
                        mediaMuted=call.argument<Boolean>("muted")
                        mediaWaiting=call.argument<Boolean>("waiting")==true
                        artworkRevision=call.argument<Number>("artworkRevision")?.toLong() ?: 0L
                        keepPlayback=call.argument<Boolean>("background")==true
                        mediaPlaying=call.argument<Boolean>("playing")==true
                        mediaTitle=call.argument<String>("title")?.takeIf { it.isNotBlank() } ?: "PureLive"
                        mediaSubtitle=call.argument<String>("subtitle").orEmpty()
                        val music=call.argument<Boolean>("queue")==true
                        mediaClock=if (activePlayback>0 && !mediaWaiting &&
                            (music || call.argument<Boolean>("timed")==true)) {
                            val length=call.argument<Number>("lengthMs")?.toLong()?.coerceAtLeast(0L) ?: 0L
                            val position=call.argument<Number>("positionMs")?.toLong() ?: 0L
                            val rate=call.argument<Number>("rate")?.toFloat()?.takeIf { it.isFinite() && it in 0.25f..4f } ?: 1f
                            PlaybackService.Track(position.coerceIn(0L,length),length,rate,music,
                                call.argument<Boolean>("previous") ?: music,
                                call.argument<Boolean>("next") ?: music)
                        } else null
                        val previous=panel
                        if(previous!=null) {
                            if (old!=id || currentOutput!=previous.output || useSystemPip || mediaMuted==null) {
                                panel=null
                                previous.close()
                                sendWindow(id,"normal")
                            } else {
                                previous.layout(pipRatio,pipScale,pipPreset)
                                previous.state(mediaPlaying)
                            }
                        }
                        if (id!=old && inSystemPicture(id)) {
                            pictureOwner=id
                            sendWindow(id,"floating")
                        }
                        refreshPicture()
                        result.success(reportPlayback())
                    }
                    else -> result.notImplemented()
                }
            }
        }
        intake = MethodChannel(engine.dartExecutor.binaryMessenger, "astra/intake").apply {
            SharedDocuments.attach(applicationContext, this)
            setMethodCallHandler { call, response ->
                if (SharedDocuments.handle(this, call, response)) return@setMethodCallHandler
                if (call.method == "takeShortcut") {
                    response.success(takeShortcut())
                } else if (call.method == "setSystemLabels") {
                    val labels=call.arguments as? Map<*,*>
                    if (labels!=null && intake===this && !isDestroyed &&
                        SystemLabels.install(this@MainActivity,labels)) refreshSystemLabels()
                    response.success(null)
                } else if (call.method == "setShortcuts") {
                    val payload=call.arguments as? Map<*,*>
                    val rows=(payload?.get("rooms") ?: call.arguments) as? List<*>
                    val applied = if (Build.VERSION.SDK_INT >= 25 && !televisionDevice && rows != null) {
                        runCatching { publishEntries(rows,payload?.get("labels") as? Map<*,*>) }.getOrDefault(false)
                    } else false
                    response.success(applied)
                } else if (call.method == "readyShares" || call.method == "ready") {
                    queueInitialShare()
                    ready = true
                    val batch = earlyShares.toList()
                    earlyShares.clear()
                    if (call.method == "readyShares") response.success(batch)
                    else {
                        response.success(batch.firstOrNull())
                        batch.drop(1).forEach { intake?.invokeMethod("share", it) }
                    }
                    SharedDocuments.listen(this)
                } else response.notImplemented()
            }
        }
        host = MethodChannel(engine.dartExecutor.binaryMessenger, "astra/host")
        host?.setMethodCallHandler { call, result ->
            when (call.method) {
                "sharePublicRoom" -> {
                    val text = call.argument<String>("text")
                    if (text.isNullOrBlank() || text.length > 8192 || isFinishing || isDestroyed) {
                        result.success(false)
                    } else {
                        val share = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        val opened = runCatching {
                            startActivity(Intent.createChooser(share, SystemLabels["分享直播间"]))
                        }.isSuccess
                        result.success(opened)
                    }
                }
                "recordingFolder" -> recordingFolders.choose(result)
                "olderRecordings" -> recordingFolders.older(result)
                "requestLocalNetwork" -> localAccess(result)
                "openLocalNetworkSettings" -> result.success(runCatching {
                    startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        android.net.Uri.fromParts("package", packageName, null)))
                    true
                }.getOrDefault(false))
                "openTvEditor" -> {
                    // The dialog takes its own Back events. A press started
                    // in Flutter must not unwind the screen behind it.
                    if (!activeBackWindow()) {
                        result.success(null)
                    } else {
                        cancelBackPresses()
                        tvEditor.begin(call, result)
                    }
                }
                "closeTvEditor" -> result.success(tvEditor.close(call))
                "fillTvEditor", "keyTvEditor" -> result.success(tvEditor.control(call))
                "multicast" -> {
                    try {
                        if (call.arguments == true) {
                            if (multicast == null) {
                                val wifi = applicationContext.getSystemService(WifiManager::class.java)
                                multicast = wifi?.createMulticastLock("PureLive:Astra:Receiver")?.apply {
                                    setReferenceCounted(true)
                                }
                            }
                            multicast?.acquire()
                        } else if (multicast?.isHeld == true) {
                            multicast?.release()
                        }
                        result.success(null)
                    } catch (_: Exception) {
                        result.error("multicast", "Local discovery unavailable", null)
                    }
                }
                "stageDocument" -> stageDocument(call.argument<String>("uri"),
                    call.argument<Int>("limit"),result)
                "export" -> saveDocument(call.argument<String>("input") ?: "",result,
                    library = call.argument<String>("library"))
                "exportPackage" -> saveDocument(call.arguments as? String ?: "",result,update = true)
                "shareFrame" -> shareFrame(call.arguments as? ByteArray,result)
                "saveFrame" -> saveFrame(call.arguments as? ByteArray,result)
                "prepareInstall" -> updates.prepare(call.arguments as? String ?: "", result)
                "install" -> result.success(updates.launch(call.arguments as? String))
                "convert" -> export.convert(call, result)
                "accent" -> result.success(if (Build.VERSION.SDK_INT >= 31)
                    getColor(android.R.color.system_accent1_500).toLong() and 0xffffffffL else null)
                "television" -> result.success(televisionDevice)
                else -> result.notImplemented()
            }
        }
    }
}
