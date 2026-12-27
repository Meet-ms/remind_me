package com.example.remind_me

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.util.Log
import id.flutter.flutter_background_service.FlutterBackgroundServicePlugin
import id.flutter.flutter_background_service.Pipe
import org.json.JSONObject

/**
 * Wakes the reminder monitoring service when a time trigger starts.
 *
 * The service checks its triggers once a minute, but Android pauses it while
 * the phone sleeps (Doze) unless the app is exempt from battery optimisation.
 * Time-only reminders are handed to the system ahead of time; for the others,
 * such as time combined with location, Wi-Fi or battery, the service asks for
 * a wake-up at the next start. An exact allow-while-idle alarm goes off in
 * Doze and puts the app on a short allow list, about 10 seconds, in which the
 * service's wakelock holds again, long enough to check.
 *
 * Messages go through flutter_background_service's pipes: the service's
 * `invoke` reaches [FlutterBackgroundServicePlugin.mainPipe], and
 * [FlutterBackgroundServicePlugin.servicePipe] reaches the service's `on`.
 * The method names are `scheduleTimeWakeMethod` and `timeWakeMethod` in
 * background_service.dart.
 */
object TimeWake {
    private const val TAG = "TimeWake"
    private const val SCHEDULE_METHOD = "scheduleTimeWake"
    const val WAKE_METHOD = "timeWake"
    private const val REQUEST_CODE = 7311

    @Volatile
    private var listening = false

    fun listen(context: Context) {
        if (listening) return
        listening = true
        val app = context.applicationContext
        FlutterBackgroundServicePlugin.mainPipe.addListener(object : Pipe.PipeListener {
            override fun onReceived(data: JSONObject) {
                if (data.optString("method") != SCHEDULE_METHOD) return
                val args = data.optJSONObject("args")
                val at = if (args == null || args.isNull("at")) null else args.optLong("at")
                schedule(app, at)
            }
        })
    }

    /** Sets the wake-up for [atMillis] (ms since the epoch), or cancels it if null. */
    fun schedule(context: Context, atMillis: Long?) {
        val manager = context.getSystemService(AlarmManager::class.java) ?: return
        val intent = PendingIntent.getBroadcast(
            context,
            REQUEST_CODE,
            Intent(context, TimeWakeReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        if (atMillis == null) {
            manager.cancel(intent)
            return
        }
        val exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            manager.canScheduleExactAlarms()
        try {
            if (exact) {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, intent)
                return
            }
        } catch (e: SecurityException) {
            // The permission was taken away since the check above.
            Log.w(TAG, "Exact wake-up refused", e)
        }
        // Without the "Alarms & reminders" permission: may come a few minutes late.
        manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, intent)
    }
}

/** Receives the wake-up [TimeWake] sets and asks the service to check. */
class TimeWakeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val power = context.getSystemService(PowerManager::class.java)
        // Keeps the phone awake while the message reaches the service's Dart
        // code. Released by the timeout.
        power?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "remind_me:time_wake")
            ?.acquire(WAKE_LOCK_MILLIS)
        val pipe = FlutterBackgroundServicePlugin.servicePipe
        if (!pipe.hasListener()) {
            Log.i(TAG, "Monitoring isn't running; nothing to wake")
            return
        }
        pipe.invoke(JSONObject().put("method", TimeWake.WAKE_METHOD))
    }

    private companion object {
        const val TAG = "TimeWakeReceiver"
        const val WAKE_LOCK_MILLIS = 10_000L
    }
}
