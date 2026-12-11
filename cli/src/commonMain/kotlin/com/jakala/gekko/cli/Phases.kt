package com.jakala.gekko.cli

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking

/**
 * How long each part of a fresh start or of the end of a test took, in the order the parts ran, for the run log. A part
 * measured while another one runs is one of its steps (clearing the app data on a simulator: terminate, wipe, ...).
 */
class Phases {
    private class Phase(val name: String, val started: Long) {
        var millis: Long = 0
        val steps = mutableListOf<Phase>()
    }

    private val top = mutableListOf<Phase>()
    private val running = mutableListOf<Phase>()

    /** Runs [block] as the part [name]; a suspending block can be measured too, the function is inline. */
    inline fun <T> measure(name: String, block: () -> T): T {
        begin(name)
        try {
            return block()
        } finally {
            end()
        }
    }

    /**
     * Runs [steps] at the same time and waits for all of them; each is recorded as a part of the one that is running
     * (their sum can exceed it, that is what they saved). The first failure is thrown once every step has ended.
     */
    fun parallel(vararg steps: Pair<String, () -> Unit>) {
        val finished = runBlocking {
            steps
                .map { (name, step) ->
                    async(Dispatchers.IO) {
                        val started = nowMillis()
                        val failure = runCatching { step() }.exceptionOrNull()
                        Triple(name, nowMillis() - started, failure)
                    }
                }
                .awaitAll()
        }
        for ((name, millis, _) in finished) {
            val phase = Phase(name, 0)
            phase.millis = millis
            (running.lastOrNull()?.steps ?: top) += phase
        }
        finished.firstNotNullOfOrNull { it.third }?.let { throw it }
    }

    @PublishedApi
    internal fun begin(name: String) {
        val phase = Phase(name, nowMillis())
        (running.lastOrNull()?.steps ?: top) += phase
        running += phase
    }

    @PublishedApi
    internal fun end() {
        val phase = running.removeAt(running.lastIndex)
        phase.millis = nowMillis() - phase.started
    }

    /**
     * `clear 2100 [terminate 300, wipe 200], launch 900`; a part that took no time (and none of its steps did) is left
     * out. Empty when nothing took time.
     */
    fun summary(): String {
        return render(top)
    }

    private fun render(phases: List<Phase>): String {
        return phases
            .mapNotNull { phase ->
                val steps = render(phase.steps)
                when {
                    steps.isNotEmpty() -> "${phase.name} ${phase.millis} [$steps]"
                    phase.millis > 0 -> "${phase.name} ${phase.millis}"
                    else -> null
                }
            }
            .joinToString(", ")
    }
}
