package com.jakala.gekko.agent

import java.util.Collections
import java.util.WeakHashMap

/**
 * Whether the user has left the app, from the start and stop of its activities. Not thread-safe: the activity callbacks
 * and the readers run on the main thread.
 */
internal class AppPresence {
    /** The activities between onStart and onStop; weak, so an activity that is never stopped is not kept. */
    private val started: MutableSet<Any> = Collections.newSetFromMap(WeakHashMap())

    /** Whether an activity has stopped since the agent runs: before that the app is starting, not left. */
    private var stoppedOnce = false

    /**
     * True when the app was left (home, back from its last screen, another app in front): an activity has stopped and
     * none is started. An activity that hands over to the next one stays started until that one is shown, one under a
     * dialog stays started, and so does the app during a cold start before its first activity.
     */
    val inBackground: Boolean
        get() = stoppedOnce && started.isEmpty()

    fun started(activity: Any) {
        started += activity
    }

    fun stopped(activity: Any) {
        started -= activity
        stoppedOnce = true
    }
}
