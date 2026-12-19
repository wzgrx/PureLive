package com.mystyle.purelive.astra

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.PowerManager

/** Owned by a single published playback or recording foreground service. */
internal class PlaybackHold(private val app: Context, private val main: Handler,
                            private val recording: Boolean = false) {
    private var cpu: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null
    private var owner = 0
    private var recovering = false
    private var network = true
    private val refresh = Runnable { if (owner > 0 && !recovering) acquire() }

    fun update(id: Int, waiting: Boolean, useWifi: Boolean = true) {
        if (owner == id && waiting == recovering && useWifi == network) return
        clear()
        if (id <= 0) return
        owner = id
        recovering = waiting
        network = useWifi
        acquire()
    }

    @Suppress("DEPRECATION")
    private fun acquire() {
        // A lost engine must not leave an indefinite CPU lock. On an
        // outage only cover the first few retry delays, with no renewal.
        val timeout = if (recovering) 90000L else 180000L
        runCatching {
            val power = app.getSystemService(Context.POWER_SERVICE) as PowerManager
            val lock = cpu ?: power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,
                app.packageName + (if (recording) ":recording" else ":playback")).apply { setReferenceCounted(false) }.also { cpu = it }
            lock.acquire(timeout)
        }
        if (recovering) return
        if (network && (recording || Build.VERSION.SDK_INT < 34)) {
            val wireless = runCatching {
                val network = app.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                network.getNetworkCapabilities(network.activeNetwork)
                    ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            }.getOrDefault(false)
            if (!wireless) dropWifi()
            else if (wifi == null) runCatching {
                val manager = app.getSystemService(Context.WIFI_SERVICE) as WifiManager
                val mode = if (recording && Build.VERSION.SDK_INT >= 29)
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY else WifiManager.WIFI_MODE_FULL_HIGH_PERF
                wifi = manager.createWifiLock(mode,
                    app.packageName + (if (recording) ":capture" else ":stream")).apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        }
        main.removeCallbacks(refresh)
        main.postDelayed(refresh,120000L)
    }

    private fun dropWifi() {
        val saved=wifi
        wifi=null
        runCatching { if (saved?.isHeld==true) saved.release() }
    }

    fun clear() {
        main.removeCallbacks(refresh)
        owner=0
        recovering=false
        dropWifi()
        val saved=cpu
        cpu=null
        runCatching { if (saved?.isHeld==true) saved.release() }
    }
}
