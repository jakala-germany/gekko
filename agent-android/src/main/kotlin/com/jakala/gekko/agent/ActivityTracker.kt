package com.jakala.gekko.agent

import android.app.Activity
import android.app.Application
import android.os.Bundle
import java.lang.ref.WeakReference

internal class ActivityTracker : Application.ActivityLifecycleCallbacks {
    @Volatile private var resumed: WeakReference<Activity>? = null

    /** Read and written on the main thread only. */
    private val presence = AppPresence()

    val resumedActivity: Activity?
        get() = resumed?.get()

    /** See [AppPresence.inBackground]; read it on the main thread. */
    val inBackground: Boolean
        get() = presence.inBackground

    override fun onActivityResumed(activity: Activity) {
        resumed = WeakReference(activity)
    }

    override fun onActivityPaused(activity: Activity) {
        if (resumed?.get() === activity) {
            resumed = null
        }
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}

    override fun onActivityStarted(activity: Activity) {
        presence.started(activity)
    }

    override fun onActivityStopped(activity: Activity) {
        presence.stopped(activity)
    }

    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}

    override fun onActivityDestroyed(activity: Activity) {}
}
