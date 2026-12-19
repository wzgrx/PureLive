package com.mystyle.purelive.astra

import android.app.Activity
import android.app.ActivityManager
import android.app.NotificationManager
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat

/** Only fixed, user-selected system destinations. Do not infer a vendor
 * setting from the existence of a settings screen. */
internal class BackgroundGuide(private val activity: Activity) {
    private val sdk = Build.VERSION.SDK_INT
    private val app = activity.packageName
    private val appUri = Uri.fromParts("package", app, null)
    private val vendor: String by lazy {
        val label = (Build.MANUFACTURER + " " + Build.BRAND).lowercase()
        when {
            listOf("xiaomi", "redmi", "poco").any { it in label } -> "xiaomi"
            listOf("oppo", "oneplus", "realme").any { it in label } -> "oppo"
            "vivo" in label || "iqoo" in label -> "vivo"
            "honor" in label -> "honor"
            "huawei" in label -> "huawei"
            "samsung" in label -> "samsung"
            "meizu" in label -> "meizu"
            else -> ""
        }
    }

    fun read(): Map<String, Any?> {
        val power = activity.getSystemService(PowerManager::class.java)
        return mapOf(
            "brand" to Build.BRAND, "vendor" to vendor, "release" to Build.VERSION.RELEASE,
            "sdk" to sdk,
            "notifications" to runCatching {
                NotificationManagerCompat.from(activity).areNotificationsEnabled()
            }.getOrNull(),
            "channel" to runCatching {
                if (sdk < 26) null else activity.getSystemService(NotificationManager::class.java)
                    ?.getNotificationChannel(PlaybackService.GROUP)?.let {
                        it.importance != NotificationManager.IMPORTANCE_NONE
                    }
            }.getOrNull(),
            "powerSave" to runCatching { power?.isPowerSaveMode }.getOrNull(),
            "exempt" to runCatching { power?.isIgnoringBatteryOptimizations(app) }.getOrNull(),
            "restricted" to runCatching {
                if (sdk >= 28) activity.getSystemService(ActivityManager::class.java)?.isBackgroundRestricted else null
            }.getOrNull(),
            "data" to runCatching {
                if (sdk >= 24) activity.getSystemService(ConnectivityManager::class.java)?.restrictBackgroundStatus else null
            }.getOrNull()
        )
    }

    private fun vendorPages(battery: Boolean): List<Intent> {
        fun page(pkg: String, name: String) = Intent().setClassName(pkg, name)
        return when (vendor) {
            "xiaomi" -> if (battery) listOf(
                page("com.miui.powerkeeper", "com.miui.powerkeeper.ui.HiddenAppsConfigActivity")
                    .putExtra("package_name", app).putExtra("package_label", activity.applicationInfo.loadLabel(activity.packageManager).toString())
            ) else listOf(page("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"))
            "oppo" -> if (battery) listOf(
                page("com.coloros.oppoguardelf", "com.coloros.powermanager.fuelgaue.PowerUsageModelActivity")
            ) else listOf(
                page("com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity"),
                page("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
                page("com.oppo.safe", "com.oppo.safe.permission.startup.StartupAppListActivity")
            )
            "vivo" -> if (battery) listOf(
                page("com.vivo.abe", "com.vivo.applicationbehaviorengine.ui.ExcessivePowerManagerActivity"),
                page("com.iqoo.powersaving", "com.iqoo.powersaving.PowerSavingManagerActivity")
            ) else listOf(
                page("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
                page("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager")
            )
            "huawei", "honor" -> listOf(
                page("com.hihonor.systemmanager", "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
                page("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
                page("com.huawei.systemmanager", "com.huawei.systemmanager.optimize.process.ProtectActivity")
            )
            "samsung" -> listOf(
                page("com.samsung.android.lool", "com.samsung.android.sm.battery.ui.BatteryActivity"),
                page("com.samsung.android.lool", "com.samsung.android.sm.ui.battery.BatteryActivity")
            )
            "meizu" -> listOf(page("com.meizu.safe", "com.meizu.safe.permission.SmartBGActivity"))
            else -> emptyList()
        }
    }

    fun open(target: String?): String {
        val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, appUri)
        val routes: List<Intent> = when (target) {
            "notifications", "channel", "recordChannel", "alertChannel" -> buildList {
                if (sdk >= 26) {
                    val channel = when (target) {
                        "channel" -> PlaybackService.GROUP
                        "recordChannel" -> RecordingService.GROUP
                        "alertChannel" -> runCatching {
                            // App-level denial must lead to the application
                            // permission switch, not an unrelated channel.
                            if (!NotificationManagerCompat.from(activity).areNotificationsEnabled()) null
                            else activity.getSystemService(NotificationManager::class.java)
                                ?.getNotificationChannel(LiveNotices.group)?.id
                        }.getOrNull()
                        else -> null
                    }
                    if (channel!=null) add(Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, app)
                        .putExtra(Settings.EXTRA_CHANNEL_ID,channel))
                    add(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, app))
                }
            }
            "exempt" -> listOf(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            "powerSave" -> listOf(Intent(Settings.ACTION_BATTERY_SAVER_SETTINGS))
            "data" -> if (sdk >= 24) listOf(Intent(Settings.ACTION_IGNORE_BACKGROUND_DATA_RESTRICTIONS_SETTINGS, appUri)) else emptyList()
            "vendorPower", "startup" -> vendorPages(target == "vendorPower")
            "restricted", "details" -> emptyList()
            else -> return "unavailable"
        }
        for (intent in routes + details) {
            try {
                activity.startActivity(intent)
                return if (intent === details) "details" else "opened"
            } catch (_: RuntimeException) {
                // The manufacturer may not export this page on this build.
            }
        }
        return "unavailable"
    }
}
