package com.mystyle.purelive.astra

import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Rational

/** System PiP is tied to one published video. The in-app dock never arms it. */
internal class PlaybackPicture(private val host: Activity) {
    private data class Shape(
        val owner: Int, val ratio: Int, val playing: Boolean,
        val muted: Boolean?, val auto: Boolean,
    )
    private var shown: Shape? = null
    private var systemAuto = false
    private val supported by lazy {
        Build.VERSION.SDK_INT >= 26 &&
            host.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    fun invalidateLabels() { shown=null }

    fun apply(owner: Int, ratio: Int, playing: Boolean, muted: Boolean?, auto: Boolean) {
        if (Build.VERSION.SDK_INT < 26 || !supported || host.isDestroyed) return
        val desired = Shape(owner,ratio,playing,muted,auto && playing && owner > 0)
        if (shown == desired) return
        val applied = runCatching {
            host.setPictureInPictureParams(parameters(desired))
        }.isSuccess
        shown = if (applied) desired else null
        systemAuto = applied && Build.VERSION.SDK_INT >= 31 && desired.auto
    }

    fun enter(owner: Int, automatic: Boolean = false): Boolean {
        if (Build.VERSION.SDK_INT < 26 || !supported || host.isFinishing || host.isDestroyed ||
            owner <= 0 || host.isChangingConfigurations) return false
        val shape = shown ?: return false
        if (shape.owner != owner || !shape.playing) return false
        if (host.isInPictureInPictureMode || automatic && systemAuto) return true
        return runCatching { host.enterPictureInPictureMode(parameters(shape)) }.getOrDefault(false)
    }

    @androidx.annotation.RequiresApi(26)
    private fun parameters(shape: Shape): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder().setAspectRatio(
            Rational(shape.ratio.coerceIn(430,2320),1000))
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setAutoEnterEnabled(shape.auto).setSeamlessResizeEnabled(false)
        }
        val controls = mutableListOf<RemoteAction>()
        fun action(name: String, title: String, image: Int) {
            val intent = Intent(host, PlaybackService::class.java)
                .setAction(name).putExtra("owner",shape.owner)
            val pending = PendingIntent.getService(host,shape.owner,intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            controls.add(RemoteAction(Icon.createWithResource(host,image),title,title,pending))
        }
        if (shape.owner > 0) {
            if (shape.playing) action(PlaybackService.PAUSE,SystemLabels["暂停"],android.R.drawable.ic_media_pause)
            else action(PlaybackService.PLAY,SystemLabels["继续播放"],android.R.drawable.ic_media_play)
            when (shape.muted) {
                true -> action(PlaybackService.UNMUTE,SystemLabels["取消静音"],android.R.drawable.ic_lock_silent_mode_off)
                false -> action(PlaybackService.MUTE,SystemLabels["静音"],android.R.drawable.ic_lock_silent_mode)
                null -> Unit
            }
        }
        return builder.setActions(controls).build()
    }
}
