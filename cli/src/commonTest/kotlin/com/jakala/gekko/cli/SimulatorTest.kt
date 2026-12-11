package com.jakala.gekko.cli

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

class SimulatorTest {
    private val listing =
        """
        {
          "devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-18-0": [
              { "state": "Booted", "udid": "11111111-1111-1111-1111-111111111111", "name": "iPhone 16" },
              { "state": "Shutdown", "udid": "22222222-2222-2222-2222-222222222222", "name": "iPhone SE" }
            ],
            "com.apple.CoreSimulator.SimRuntime.tvOS-18-0": [
              { "state": "Booted", "udid": "33333333-3333-3333-3333-333333333333", "name": "Apple TV 4K" }
            ],
            "com.apple.CoreSimulator.SimRuntime.watchOS-11-0": []
          }
        }
        """

    @Test
    fun theBootedSimulatorsComeWithTheRuntimeTheyRun() {
        val booted = BootedSimulator.parse(listing)

        assertEquals(
            listOf(
                BootedSimulator("11111111-1111-1111-1111-111111111111", "com.apple.CoreSimulator.SimRuntime.iOS-18-0"),
                BootedSimulator("33333333-3333-3333-3333-333333333333", "com.apple.CoreSimulator.SimRuntime.tvOS-18-0"),
            ),
            booted,
        )
    }

    @Test
    fun anAppleTvIsTheSimulatorOfATvosRuntime() {
        val booted = BootedSimulator.parse(listing)

        assertEquals(listOf(false, true), booted.map { it.isTv })
    }

    @Test
    fun outputThatIsNoJsonIsNoSimulator() {
        assertTrue(BootedSimulator.parse("").isEmpty())
        assertTrue(BootedSimulator.parse("CoreSimulator is out of date. Current version (1) is older").isEmpty())
        assertTrue(BootedSimulator.parse("{}").isEmpty())
        assertTrue(BootedSimulator.parse("""{ "devices": [] }""").isEmpty())
        assertTrue(BootedSimulator.parse("[]").isEmpty())
        assertTrue(BootedSimulator.parse("""{ "devices": { "r": [ 1, { "udid": {} } ] } }""").isEmpty())
    }
}

/**
 * A simulator whose programs are answered here and remembered, see [SimctlDevice]: the app is installed at [APP] unless
 * [installed] is false, runs while [running], and ends on a signal unless [survivesSignal].
 */
private class FakeSimulator(
    var running: Boolean = false,
    private val installed: Boolean = true,
    private val survivesSignal: Boolean = false,
    private val callMillis: Long = 0,
) {
    private val lock = Mutex()
    private val calls = mutableListOf<String>()

    /**
     * What was asked, in order: the simctl subcommand (`terminate`, `keychain`, ...) and `signal` for ending the
     * processes of the app. The steps of a clear can come in any order.
     */
    val asked: List<String>
        get() = runBlocking { lock.withLock { calls.toList() } }

    fun execute(request: ProcessRequest): ProcessOutcome {
        val command = request.command
        val name =
            when (command.first()) {
                "xcrun" -> command[2]
                "sh" -> "signal"
                else -> command.first()
            }
        runBlocking { lock.withLock { calls += name } }
        busyWait(callMillis)
        return when (name) {
            "get_app_container" ->
                when {
                    !installed -> answer("not installed", exit = 2)
                    command.lastOrNull() == "data" -> answer("")
                    else -> answer(APP)
                }
            "plutil" -> answer("Example")
            "signal" -> {
                assertEquals("^/sim/Containers/Bundle/Application/1/Example\\.app/Example( |$)", command.last())
                if (!survivesSignal) running = false
                answer("", exit = if (running) 1 else 0)
            }
            "terminate" -> {
                running = false
                answer("")
            }
            "launch" -> {
                running = true
                answer("")
            }
            else -> answer("")
        }
    }

    private fun answer(output: String, exit: Int = 0): ProcessOutcome {
        return ProcessOutcome(exit, output.encodeToByteArray(), timedOut = false)
    }

    companion object {
        const val APP = "/sim/Containers/Bundle/Application/1/Example.app"
    }
}

class SimctlDeviceTest {
    private val config = GekkoConfig(app = AppIds(ios = "com.example.app"))

    private fun device(simulator: FakeSimulator): SimctlDevice? {
        // There are no simulators on Windows: the device refuses to exist there
        if (isWindowsHost) return null
        return SimctlDevice("11111111-1111-1111-1111-111111111111", simulator::execute)
    }

    @Test
    fun aFreshStartEndsTheProcessOfTheAppBeforeItResetsDataKeychainAndPermissions() {
        val simulator = FakeSimulator(running = true)
        val device = device(simulator) ?: return

        device.clearData(config)

        val asked = simulator.asked
        assertTrue(!simulator.running, "$asked")
        val signal = asked.indexOf("signal")
        assertTrue(signal >= 0 && signal < asked.indexOf("keychain") && signal < asked.indexOf("privacy"), "$asked")
        // CoreSimulator, which can stall on a freshly booted simulator, is not asked to stop the app
        assertTrue("terminate" !in asked, "$asked")
    }

    @Test
    fun anAppThatGekkoStoppedIsNotStoppedAgainByTheNextFreshStart() {
        val simulator = FakeSimulator(running = true)
        val device = device(simulator) ?: return

        device.terminate(config)
        device.clearData(config)

        assertEquals(1, simulator.asked.count { it == "signal" })
    }

    @Test
    fun anAppThatALinkCouldHaveStartedIsStoppedAgain() {
        val simulator = FakeSimulator(running = true)
        val device = device(simulator) ?: return

        device.terminate(config)
        device.openLink("example://home")
        device.clearData(config)

        assertEquals(2, simulator.asked.count { it == "signal" })
    }

    @Test
    fun anAppThatWasInstalledSinceIsStoppedAgain() {
        val simulator = FakeSimulator(running = true)
        val device = device(simulator) ?: return

        device.terminate(config)
        device.install(config, "/")
        device.clearData(config)

        assertEquals(2, simulator.asked.count { it == "signal" })
    }

    @Test
    fun anAppThatDidNotEndIsStoppedAgain() {
        val simulator = FakeSimulator(running = true, survivesSignal = true)
        val device = device(simulator) ?: return

        device.terminate(config)
        device.clearData(config)

        assertEquals(2, simulator.asked.count { it == "signal" })
    }

    @Test
    fun anAppWhoseExecutableIsUnknownIsStoppedBySimctl() {
        val simulator = FakeSimulator(running = true, installed = false)
        val device = device(simulator) ?: return

        device.terminate(config)

        assertEquals(listOf("get_app_container", "terminate"), simulator.asked)
    }

    @Test
    fun dataKeychainAndPermissionsAreResetAtTheSameTime() {
        val simulator = FakeSimulator(callMillis = 50)
        val device = device(simulator) ?: return
        val phases = Phases()

        phases.measure("clear") { device.clearData(config, phases) }

        val summary = phases.summary()
        val match = Regex("""clear (\d+) \[terminate (\d+), (.*)]""").matchEntire(summary)
        assertTrue(match != null, summary)
        val steps = match.groupValues[3].split(", ").associate { it.substringBefore(' ') to it.substringAfter(' ') }
        assertEquals(setOf("keychain", "privacy", "wipe"), steps.keys)
        // One after another the three take 150 ms
        val resets = match.groupValues[1].toLong() - match.groupValues[2].toLong()
        assertTrue(resets < 140, summary)
    }
}
