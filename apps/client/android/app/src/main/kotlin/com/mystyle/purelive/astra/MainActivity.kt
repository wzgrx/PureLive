package com.mystyle.purelive.astra

import android.app.UiModeManager
import android.net.wifi.WifiManager
import android.app.PictureInPictureParams
import android.util.Rational
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterView
import android.app.Activity
import android.os.Build
import android.provider.MediaStore
import android.content.ContentValues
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
    private val tvEditor = TvEditor(this)
    private val televisionDevice by lazy {
        packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            getSystemService(UiModeManager::class.java)?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
    }

    // Legacy TV remotes can deliver the same physical Back to both key
    // shortcuts and Activity navigation. Own the entire pair or neither.
    // Never debounce by time: two quick presses must still go back twice.
    private var heldBack: Pair<Int,Long>? = null
    private var releasedBack: Pair<Int,Long>? = null

    @Suppress("DEPRECATION")
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (Build.VERSION.SDK_INT>=33 || event.downTime<=0L || event.keyCode!=KeyEvent.KEYCODE_BACK ||
            !televisionDevice || !event.isFromSource(android.view.InputDevice.SOURCE_CLASS_BUTTON)) {
            return super.dispatchKeyEvent(event)
        }
        val key=event.deviceId to event.downTime
        when (event.action) {
            KeyEvent.ACTION_DOWN -> {
                if (heldBack==key || releasedBack==key) return true
                if (currentFocus !is FlutterView || event.repeatCount!=0 || !hasWindowFocus()) {
                    return super.dispatchKeyEvent(event)
                }
                heldBack=key
                return true
            }
            KeyEvent.ACTION_UP -> {
                if (releasedBack==key) return true
                if (heldBack!=key) return super.dispatchKeyEvent(event)
                heldBack=null
                releasedBack=key
                if (!event.isCanceled && currentFocus is FlutterView && hasWindowFocus() &&
                    !isFinishing && !isDestroyed) super.onBackPressed()
                return true
            }
            else -> return super.dispatchKeyEvent(event)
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

    private fun saveDocument(input: String, result: MethodChannel.Result, update: Boolean = false) {
        if (writing != null) { result.error("busy", "Export pending", null); return }
        try {
            val file = File(input).canonicalFile
            require(file.isFile)
            if (update) {
                val root = File(filesDir, "astra-v1/updates").canonicalFile
                require(file.parentFile?.parentFile == root && file.extension == "apk")
            } else {
                val archive = File(filesDir, "astra-v1/recordings").canonicalFile
                require(file.path.startsWith(archive.path + File.separator))
            }
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = when (file.extension) {
                    "apk" -> "application/vnd.android.package-archive"
                    "mp4" -> "video/mp4"
                    "ts" -> "video/mp2t"
                    "flv" -> "video/x-flv"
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
    private var autoPip = false
    private var pipRatio = 1778
    private var useSystemPip = true
    private var pipScale = 1.0
    private var currentOutput: Long? = null
    private var panel: VideoOverlay? = null
    private var activePlayback = 0
    private var keepPlayback = false
    private var mediaPlaying = false
    private var openingOverlaySettings = false

    fun lostPlaybackService() {
        val id=activePlayback
        activePlayback=0
        mediaPlaying=false
        autoPip=false
        val orphan=panel
        panel=null
        orphan?.close()
        currentOutput?.let { videos?.pauseOutput(it) }
        if (id>0) floating?.invokeMethod("media",mapOf("id" to id,"command" to "stop"))
        if (orphan!=null) floating?.invokeMethod("dismiss",null)
    }

    private fun reportPlayback(): Boolean {
        val channel=floating ?: return false
        return PlaybackService.update(applicationContext,channel,
            if (keepPlayback || panel!=null) activePlayback else 0,mediaPlaying)
    }

    private fun endPanel(dismiss: Boolean) {
        val window=panel ?: return
        panel=null
        window.close()
        reportPlayback()
        if (dismiss) floating?.invokeMethod("dismiss",null)
        else floating?.invokeMethod("pip",false)
    }

    private fun showPanel(): Boolean {
        if (Build.VERSION.SDK_INT<26 || useSystemPip || !android.provider.Settings.canDrawOverlays(this) ||
            activePlayback<=0 || !mediaPlaying || isFinishing || isDestroyed) return false
        if (panel!=null) return true
        val target=currentOutput ?: return false
        val sessions=videos ?: return false
        val playback=activePlayback
        val window=VideoOverlay(this,target,{ command ->
            if (activePlayback==playback && panel?.output==target) {
                floating?.invokeMethod("media",mapOf("id" to playback,"command" to command))
            }
        },{ endPanel(true) })
        if (!window.show(pipRatio,pipScale) { view ->
            sessions.borrowVideo(target,view) { if (panel===window) endPanel(true) }
        }) return false
        panel=window
        if (!reportPlayback()) {
            endPanel(false)
            return false
        }
        window.state(mediaPlaying)
        floating?.invokeMethod("pip",true)
        return true
    }

    private fun overlaySettings(): Boolean {
        if (Build.VERSION.SDK_INT<26) return false
        return try {
            openingOverlaySettings=true
            startActivity(Intent(android.provider.Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                android.net.Uri.parse("package:"+packageName)))
            true
        } catch (_: RuntimeException) {
            openingOverlaySettings=false
            false
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        panel?.layout(pipRatio,pipScale)
    }

    private var appeared = false

    private fun enterFloating(): Boolean {
        if (Build.VERSION.SDK_INT < 26 || isFinishing || isDestroyed ||
            !packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return false
        if (isInPictureInPictureMode) return true
        return try {
            val shape = Rational(pipRatio,1000)
            enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(shape).build())
        } catch (_: RuntimeException) { false }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (autoPip && !isChangingConfigurations && !openingOverlaySettings) {
            if (!runCatching { showPanel() }.getOrDefault(false)) enterFloating()
        }
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, config: Configuration) {
        super.onPictureInPictureModeChanged(inPip, config)
        if (inPip) appeared = true
        floating?.invokeMethod("pip", inPip)
    }

    override fun onResume() {
        super.onResume()
        openingOverlaySettings=false
        endPanel(false)
        LiveNotices.visible=true
        if (Build.VERSION.SDK_INT >= 26 && !isInPictureInPictureMode) appeared = false
    }

    override fun onTrimMemory(level: Int) {
        videos?.discardStandby()
        super.onTrimMemory(level)
    }

    override fun onStop() {
        tvEditor.close()
        heldBack?.let { releasedBack=it }
        heldBack=null
        if (!isChangingConfigurations) ScreenMovie.end()
        videos?.discardStandby()
        if (appeared && !isChangingConfigurations) {
            appeared = false
            floating?.invokeMethod("dismiss", null)
        }
        controls?.restore()
        LiveNotices.visible=false
        super.onStop()
    }

    private var alerts: MethodChannel? = null
    private var alertReady=false
    private var permissionReply: MethodChannel.Result? = null

    override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<out String>,grantResults:IntArray) {
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if (requestCode == 6389) {
            permissionReply?.success(LiveNotices.allowed(this))
            permissionReply=null
        }
    }

    private var recorder: MethodChannel? = null
    private var host: MethodChannel? = null
    private var intake: MethodChannel? = null
    private var ready = false
    private fun sharedText(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_SEND || intent.type != "text/plain") return null
        return intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.take(16384)?.toString()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        RecordingService.incoming(intent)
        if (alertReady) LiveNotices.consume(this,intent)?.let { alerts?.invokeMethod("open",it) }
        if (ready) sharedText(intent)?.let {
            intent.removeExtra(Intent.EXTRA_TEXT)
            intake?.invokeMethod("share",it)
        }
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
    private var videos: VideoSessions? = null
    private var movies: ScreenMoviePrompt? = null
    private var mirrorIndicator: MethodChannel? = null
    private var controls: DeviceControls? = null

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        permissionReply?.success(false)
        permissionReply = null
        alertReady = false
        alerts?.setMethodCallHandler(null)
        alerts = null
        RecordingService.detach(recorder)
        recorder = null
        tvEditor.close()
        host?.setMethodCallHandler(null)
        host = null
        writing?.second?.error("closed", "Export disconnected", null)
        writing = null
        appeared = false
        ready = false
        panel?.close()
        panel=null
        currentOutput=null
        activePlayback=0
        keepPlayback=false
        mediaPlaying=false
        PlaybackService.detach(floating)
        floating?.setMethodCallHandler(null)
        floating = null
        autoPip = false
        intake?.setMethodCallHandler(null)
        intake = null
        export.dispose()
        releaseMulticast()
        vault?.dispose()
        vault = null
        visitors?.dispose()
        visitors = null
        controls?.close()
        controls=null
        MirrorIndicator.detach(mirrorIndicator)
        mirrorIndicator=null
        movies?.detach()
        movies = null
        videos?.dispose()
        videos = null
        super.cleanUpFlutterEngine(engine)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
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
                                if (permissionReply!=null) result.success(false)
                                else {
                                    permissionReply=result
                                    requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),6389)
                                }
                            } else result.success(LiveNotices.allowed(this))
                        }
                        "configure" -> result.success(LiveNotices.configure(this,call.arguments as Map<*,*>))
                        "observe" -> {
                            LiveNotices.observe(this,call.arguments as Map<*,*>)
                            result.success(null)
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
        engine.platformViewsController.registry.registerViewFactory(
            "astra/account", AccountBrowserFactory(engine.dartExecutor.binaryMessenger)
        )
        controls = DeviceControls(this,engine.dartExecutor.binaryMessenger)
        videos = VideoSessions(applicationContext, engine)
        movies = ScreenMoviePrompt(this,engine.dartExecutor.binaryMessenger)
        mirrorIndicator=MirrorIndicator.bind(applicationContext,engine.dartExecutor.binaryMessenger)
        floating = MethodChannel(engine.dartExecutor.binaryMessenger, "astra/window").apply {
            PlaybackService.attach(this@MainActivity,this)
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "auto" -> { autoPip = call.arguments == true; result.success(null) }
                    "shape" -> {
                        pipRatio=(call.argument<Int>("ratio") ?: 1778).coerceIn(430,2320)
                        currentOutput=call.argument<Number>("output")?.toLong()
                        useSystemPip=call.argument<Boolean>("system")!=false
                        pipScale=call.argument<Double>("scale") ?: 1.0
                        if (panel!=null && panel?.output!=currentOutput) endPanel(true)
                        else panel?.layout(pipRatio,pipScale)
                        if (Build.VERSION.SDK_INT >= 26 && isInPictureInPictureMode) {
                            runCatching {
                                setPictureInPictureParams(PictureInPictureParams.Builder()
                                    .setAspectRatio(Rational(pipRatio,1000)).build())
                            }
                        }
                        result.success(null)
                    }
                    "enter" -> result.success(enterFloating())
                    "overlayAllowed" -> result.success(Build.VERSION.SDK_INT>=26 &&
                        android.provider.Settings.canDrawOverlays(this@MainActivity))
                    "overlaySettings" -> result.success(overlaySettings())
                    "playback" -> {
                        activePlayback=call.argument<Int>("id") ?: 0
                        keepPlayback=call.argument<Boolean>("background")==true
                        mediaPlaying=call.argument<Boolean>("playing")==true
                        if (activePlayback<=0) endPanel(false) else panel?.state(mediaPlaying)
                        result.success(reportPlayback())
                    }
                    else -> result.notImplemented()
                }
            }
        }
        intake = MethodChannel(engine.dartExecutor.binaryMessenger, "astra/intake").apply {
            setMethodCallHandler { call, response ->
                if (call.method != "ready") response.notImplemented()
                else {
                    ready = true
                    val text = sharedText(intent)
                    if (text != null) intent.removeExtra(Intent.EXTRA_TEXT)
                    response.success(text)
                }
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
                            startActivity(Intent.createChooser(share, "分享直播间"))
                        }.isSuccess
                        result.success(opened)
                    }
                }
                "openTvEditor" -> tvEditor.begin(call, result)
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
                "export" -> saveDocument(call.argument<String>("input") ?: "",result)
                "exportPackage" -> saveDocument(call.arguments as? String ?: "",result,update = true)
                "saveFrame" -> saveFrame(call.arguments as? ByteArray,result)
                "install" -> installUpdate(call.arguments as? String ?: "", result)
                "convert" -> export.convert(call, result)
                "accent" -> result.success(if (Build.VERSION.SDK_INT >= 31)
                    getColor(android.R.color.system_accent1_500).toLong() and 0xffffffffL else null)
                "television" -> result.success(televisionDevice)
                else -> result.notImplemented()
            }
        }
    }
}
