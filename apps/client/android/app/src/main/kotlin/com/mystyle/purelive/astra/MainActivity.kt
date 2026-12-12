package com.mystyle.purelive.astra

import android.app.UiModeManager
import android.content.pm.PackageManager
import android.content.res.Configuration
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Back is owned by the Flutter embedding. Do not forward key-up in a second channel.
@androidx.media3.common.util.UnstableApi
class MainActivity : FlutterActivity() {
    private var videos: VideoSessions? = null

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        videos?.dispose()
        videos = null
        super.cleanUpFlutterEngine(engine)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        videos = VideoSessions(applicationContext, engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "astra/host").setMethodCallHandler { call, result ->
            when (call.method) {
                "television" -> result.success(
                    packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                        getSystemService(UiModeManager::class.java)?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
                )
                else -> result.notImplemented()
            }
        }
    }
}
