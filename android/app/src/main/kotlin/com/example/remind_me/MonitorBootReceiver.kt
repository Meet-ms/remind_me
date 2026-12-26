package com.example.remind_me

import android.Manifest
import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import id.flutter.flutter_background_service.BackgroundService
import id.flutter.flutter_background_service.Config

/**
 * Restarts the reminder monitoring service after a reboot or an app update.
 *
 * Takes the place of flutter_background_service's own boot receiver, which
 * AndroidManifest.xml removes. That one restarts the service with whatever
 * types it last ran with. Android 14+ refuses to start a location foreground
 * service in the background without "Allow all the time" location access, and
 * the app is then stopped, so the location type is dropped here when that
 * access is missing. MonitorService.sync adds it back when the app is opened.
 *
 * Whether to restart at all is the plugin's "auto start on boot" setting,
 * which MonitorService keeps on only while an enabled reminder needs the
 * service.
 */
class MonitorBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action !in RESTART_ACTIONS) return
        val config = Config(context)
        if (!config.isAutoStartOnBoot) {
            Log.i(TAG, "No reminder needs monitoring after $action")
            return
        }
        // After an update the app may have been opened and started it first,
        // with types this receiver must not overwrite.
        if (isRunning(context)) return
        val types = restartTypes(config.foregroundServiceTypes, hasBackgroundLocation(context))
        config.foregroundServiceTypes = types
        context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(LOCATION_TYPE_KEY, LOCATION in types.split(','))
            .apply()
        try {
            ContextCompat.startForegroundService(
                context,
                Intent(context, BackgroundService::class.java),
            )
            Log.i(TAG, "Monitoring restarted after $action ($types)")
        } catch (e: RuntimeException) {
            // For example ForegroundServiceStartNotAllowedException.
            Log.w(TAG, "Could not restart monitoring after $action", e)
        }
    }

    private fun isRunning(context: Context): Boolean {
        val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        // Deprecated, but still lists the app's own services.
        @Suppress("DEPRECATION")
        return manager.getRunningServices(Int.MAX_VALUE)
            .any { it.service.className == BackgroundService::class.java.name }
    }

    private fun hasBackgroundLocation(context: Context): Boolean {
        fun granted(permission: String) =
            ContextCompat.checkSelfPermission(context, permission) ==
                PackageManager.PERMISSION_GRANTED

        val location = granted(Manifest.permission.ACCESS_FINE_LOCATION) ||
            granted(Manifest.permission.ACCESS_COARSE_LOCATION)
        // Before Android 10 location access had no separate background level.
        return location && (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            granted(Manifest.permission.ACCESS_BACKGROUND_LOCATION))
    }

    companion object {
        private const val TAG = "MonitorBootReceiver"
        private const val LOCATION = "location"
        private const val SPECIAL_USE = "specialUse"

        // shared_preferences keeps the app's keys in this file, prefixed with
        // "flutter.". The key is MonitorService.locationTypeKey.
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val LOCATION_TYPE_KEY = "flutter.monitor_service_location_type"

        private val RESTART_ACTIONS = setOf(
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.QUICKBOOT_POWERON",
            "com.htc.intent.action.QUICKBOOT_POWERON",
        )

        /**
         * The saved [types], without location if it can't be used in the
         * background. Never empty: the plugin would then use every type in
         * the manifest, location included.
         */
        fun restartTypes(types: String?, backgroundLocation: Boolean): String =
            types.orEmpty()
                .split(',')
                .map { it.trim() }
                .filter { it.isNotEmpty() && (backgroundLocation || it != LOCATION) }
                .ifEmpty { listOf(SPECIAL_USE) }
                .joinToString(",")
    }
}
