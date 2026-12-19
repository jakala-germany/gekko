package com.jakala.gekko.agent

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class AppPresenceTest {
    private val first = Any()
    private val second = Any()

    @Test
    fun anAppThatIsStillStartingIsNotInTheBackground() {
        assertFalse(AppPresence().inBackground)
    }

    @Test
    fun anAppWhoseLastActivityStoppedIsInTheBackground() {
        val presence = AppPresence()

        presence.started(first)
        assertFalse(presence.inBackground)
        presence.stopped(first)

        assertTrue(presence.inBackground)
    }

    @Test
    fun anActivityThatHandsOverToTheNextKeepsTheAppInFront() {
        val presence = AppPresence()
        presence.started(first)

        // The next one starts before the first one stops
        presence.started(second)
        presence.stopped(first)

        assertFalse(presence.inBackground)
    }

    @Test
    fun anAppThatComesBackIsNotInTheBackground() {
        val presence = AppPresence()
        presence.started(first)
        presence.stopped(first)

        presence.started(first)

        assertFalse(presence.inBackground)
    }

    @Test
    fun anActivityThatStartedBeforeTheAgentDoesNotCountTwice() {
        val presence = AppPresence()
        presence.started(second)

        // The agent missed the start of the first one: its stop leaves the second one started
        presence.stopped(first)

        assertFalse(presence.inBackground)
    }
}
