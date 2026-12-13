package com.mystyle.purelive.astra

import android.app.UiModeManager
import android.net.wifi.WifiManager
import android.app.PictureInPictureParams
import android.util.Rational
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

// Back is owned by the Flutter embedding. Do not forward key-up in a second channel.
@androidx.media3.common.util.UnstableApi
class MainActivity : FlutterActivity() {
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

    private fun saveVideo(input: String, result: MethodChannel.Result) {
        if (writing != null) { result.error("busy", "Export pending", null); return }
        try {
            val file = File(input).canonicalFile
            val archive = File(filesDir, "astra-v1/recordings").canonicalFile
            require(file.path.startsWith(archive.path + File.separator) && file.isFile)
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = when (file.extension) {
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
        if (autoPip && !isChangingConfigurations) enterFloating()
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, config: Configuration) {
        super.onPictureInPictureModeChanged(inPip, config)
        if (inPip) appeared = true
        floating?.invokeMethod("pip", inPip)
    }

    override fun onResume() {
        super.onResume()
        LiveNotices.visible=true
        if (Build.VERSION.SDK_INT >= 26 && !isInPictureInPictureMode) appeared = false
    }

    override fun onStop() {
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
    private var controls: DeviceControls? = null

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        permissionReply?.success(false)
        permissionReply = null
        alertReady = false
        alerts?.setMethodCallHandler(null)
        alerts = null
        RecordingService.detach(recorder)
        recorder = null
        host?.setMethodCallHandler(null)
        host = null
        writing?.second?.error("closed", "Export disconnected", null)
        writing = null
        appeared = false
        ready = false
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
        videos?.dispose()
        videos = null
        super.cleanUpFlutterEngine(engine)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        recorder = RecordingService.bind(this,engine.dartExecutor.binaryMessenger) { intent }
        alerts=MethodChannel(engine.dartExecutor.binaryMessenger,"astra/alerts").also { channel ->
            channel.setMethodCallHandler { call,result ->
                try {
                    when (call.method) {
                        "ready" -> {
                            alertReady=true
                            result.success(LiveNotices.consume(this,intent))
                        }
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
        floating = MethodChannel(engine.dartExecutor.binaryMessenger, "astra/window").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "auto" -> { autoPip = call.arguments == true; result.success(null) }
                    "shape" -> {
                        pipRatio = ((call.arguments as? Number)?.toInt() ?: 1778).coerceIn(430,2320)
                        if (Build.VERSION.SDK_INT >= 26 && isInPictureInPictureMode) {
                            runCatching {
                                setPictureInPictureParams(PictureInPictureParams.Builder()
                                    .setAspectRatio(Rational(pipRatio,1000)).build())
                            }
                        }
                        result.success(null)
                    }
                    "enter" -> result.success(enterFloating())
                    "playback" -> result.success(PlaybackService.update(
                        applicationContext,this,if (call.argument<Boolean>("background") == true)
                            call.argument<Int>("id") ?: 0 else 0,call.argument<Boolean>("playing") == true
                    ))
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
                "export" -> saveVideo(call.argument<String>("input") ?: "",result)
                "saveFrame" -> saveFrame(call.arguments as? ByteArray,result)
                "install" -> installUpdate(call.arguments as? String ?: "", result)
                "convert" -> export.convert(call, result)
                "accent" -> result.success(if (Build.VERSION.SDK_INT >= 31)
                    getColor(android.R.color.system_accent1_500).toLong() and 0xffffffffL else null)
                "television" -> result.success(
                    packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                        getSystemService(UiModeManager::class.java)?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
                )
                else -> result.notImplemented()
            }
        }
    }
}
