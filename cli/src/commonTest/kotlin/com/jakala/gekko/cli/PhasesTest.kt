package com.jakala.gekko.cli

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class PhasesTest {
    @Test
    fun partsAreListedInTheOrderTheyRanWithTheirSteps() {
        val phases = Phases()

        phases.measure("clear") {
            phases.measure("terminate") { busyWait(3) }
            phases.measure("wipe") { busyWait(3) }
        }
        phases.measure("launch") { busyWait(3) }

        val pattern = Regex("""clear (\d+) \[terminate (\d+), wipe (\d+)], launch (\d+)""")
        val match = pattern.matchEntire(phases.summary())
        assertTrue(match != null, phases.summary())
        val (clear, terminate, wipe, launch) = match.destructured.toList().map { it.toLong() }
        assertTrue(terminate >= 3 && wipe >= 3 && launch >= 3, phases.summary())
        assertTrue(clear >= terminate + wipe, phases.summary())
    }

    @Test
    fun aPartThatTookNoTimeIsLeftOut() {
        val phases = Phases()

        phases.measure("stop apps") {}
        phases.measure("clear") { phases.measure("keychain") {} }
        phases.measure("launch") { busyWait(2) }

        assertTrue(phases.summary().matches(Regex("""launch \d+""")), phases.summary())
    }

    @Test
    fun nothingMeasuredIsAnEmptySummary() {
        assertEquals("", Phases().summary())
    }

    @Test
    fun aPartThatFailsIsStillMeasuredAndTheNextOneIsNotItsStep() {
        val phases = Phases()

        runCatching {
            phases.measure("clear") {
                busyWait(2)
                error("simctl failed")
            }
        }
        phases.measure("launch") { busyWait(2) }

        assertTrue(phases.summary().matches(Regex("""clear \d+, launch \d+""")), phases.summary())
    }

    @Test
    fun theValueOfAPartIsReturned() {
        val phases = Phases()

        val answered = phases.measure("agent") { true }

        assertTrue(answered)
    }

    @Test
    fun stepsThatRanAtTheSameTimeAreRecordedAsPartsOfTheRunningOne() {
        val phases = Phases()

        phases.measure("clear") { phases.parallel("wipe" to { busyWait(3) }, "keychain" to { busyWait(3) }) }

        assertTrue(phases.summary().matches(Regex("""clear \d+ \[wipe \d+, keychain \d+]""")), phases.summary())
    }

    @Test
    fun aStepThatFailsFailsTheOthersOnlyAfterTheyEnded() {
        val phases = Phases()
        var finished = false

        val failure = runCatching {
            phases.parallel(
                "wipe" to { error("find failed") },
                "keychain" to
                    {
                        busyWait(20)
                        finished = true
                    },
            )
        }

        assertEquals("find failed", failure.exceptionOrNull()?.message)
        assertTrue(finished)
    }
}
