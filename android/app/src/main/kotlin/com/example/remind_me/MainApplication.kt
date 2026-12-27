package com.example.remind_me

import android.app.Application

/**
 * Starts listening for the monitoring service's wake-up requests in every
 * process start, including the ones Android makes for the service alone
 * after a reboot (see [TimeWake]).
 */
class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        TimeWake.listen(this)
    }
}
