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

/** A simulator whose `xcrun simctl` calls are answered here and remembered, see [SimctlDevice]. */
private class FakeSimctl(private val terminateExit: Int = 0, private val callMillis: Long = 0) {
    private val lock = Mutex()
    private val calls = mutableListOf<String>()

    /** The simctl subcommands in the order they were asked; the steps of a clear can come in any order. */
    val asked: List<String>
        get() = calls.toList()

    fun execute(request: ProcessRequest): ProcessOutcome {
        val subcommand = request.command.drop(2).firstOrNull().orEmpty()
        runBlocking { lock.withLock { calls += subcommand } }
        busyWait(callMillis)
        val exit = if (subcommand == "terminate") terminateExit else 0
        return ProcessOutcome(exit, ByteArray(0), timedOut = false)
    }
}

class SimctlDeviceTest {
    private val config = GekkoConfig(app = AppIds(ios = "com.example.app"))

    private fun device(simctl: FakeSimctl): SimctlDevice? {
        // There are no simulators on Windows: the device refuses to exist there
        if (isWindowsHost) return null
        return SimctlDevice("11111111-1111-1111-1111-111111111111", simctl::execute)
    }

    @Test
    fun aFreshStartStopsTheAppFirstAndThenResetsDataKeychainAndPermissions() {
        val simctl = FakeSimctl()
        val device = device(simctl) ?: return

        device.clearData(config)

        assertEquals("terminate", simctl.asked.first())
        assertEquals(
            listOf("get_app_container", "keychain", "privacy"),
            simctl.asked.drop(1).sorted(),
        )
    }

    @Test
    fun anAppThatGekkoStoppedIsNotStoppedAgainByTheNextFreshStart() {
        val simctl = FakeSimctl()
        val device = device(simctl) ?: return

        device.terminate(config)
        device.clearData(config)

        assertEquals(1, simctl.asked.count { it == "terminate" })
    }

    @Test
    fun anAppThatALinkCouldHaveStartedIsStoppedAgain() {
        val simctl = FakeSimctl()
        val device = device(simctl) ?: return

        device.terminate(config)
        device.openLink("example://home")
        device.clearData(config)

        assertEquals(2, simctl.asked.count { it == "terminate" })
    }

    @Test
    fun anAppThatWasInstalledSinceIsStoppedAgain() {
        val simctl = FakeSimctl()
        val device = device(simctl) ?: return

        device.terminate(config)
        device.install(config, "/")
        device.clearData(config)

        assertEquals(2, simctl.asked.count { it == "terminate" })
    }

    @Test
    fun anAppThatDidNotStopIsStoppedAgain() {
        val simctl = FakeSimctl(terminateExit = 1)
        val device = device(simctl) ?: return

        device.terminate(config)
        device.clearData(config)

        assertEquals(2, simctl.asked.count { it == "terminate" })
    }

    @Test
    fun dataKeychainAndPermissionsAreResetAtTheSameTime() {
        val simctl = FakeSimctl(callMillis = 50)
        val device = device(simctl) ?: return
        val phases = Phases()

        phases.measure("clear") { device.clearData(config, phases) }

        val summary = phases.summary()
        val match = Regex("""clear (\d+) \[terminate \d+, (.*)]""").matchEntire(summary)
        assertTrue(match != null, summary)
        assertEquals(
            listOf("keychain", "privacy", "wipe"),
            match.groupValues[2].split(", ").map { it.substringBefore(' ') }.sorted(),
        )
        // One after another the four calls take 200 ms
        assertTrue(match.groupValues[1].toLong() < 190, summary)
    }
}
