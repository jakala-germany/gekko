package com.jakala.gekko.cli

import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/**
 * iOS simulator controlled through `xcrun simctl`; the simulator shares the host's loopback, so no port forwarding.
 * [execute] starts the programs (a test passes one that answers itself).
 */
class SimctlDevice(
    private val requestedUdid: String?,
    private val execute: (ProcessRequest) -> ProcessOutcome = ::executeProcess,
) : Device {
    private val udid: String by lazy { requestedUdid ?: singleBootedUdid() }

    init {
        if (isWindowsHost) {
            throw ConfigurationException(
                "iOS simulators need a Mac with Xcode; from Windows gekko drives Android devices and web browsers"
            )
        }
    }

    // Simulators share the host's loopback, so each one gets its own deterministic port pair.
    override fun agentPort(config: GekkoConfig): Int {
        return agentPort()
    }

    private fun agentPort(): Int {
        return SimulatorPorts.agent(udid)
    }

    // The servers know their port; it is part of what they sign, so an answer of a server on another port is refused
    override fun agentAuth(config: GekkoConfig): ClientAuth {
        return ClientAuth.ofUser(agentPort().toString())
    }

    override fun systemAuth(): ClientAuth {
        return ClientAuth.ofUser(systemPort().toString())
    }

    override fun systemPort(): Int {
        return SimulatorPorts.agent(udid) + 1
    }

    override val systemAlertCoversActiveApp: Boolean
        get() = true

    override val isTv: Boolean by lazy {
        bootedSimulators().firstOrNull { it.udid.equals(udid, ignoreCase = true) }?.isTv == true
    }

    private fun simctl(vararg args: String, mergeStderr: Boolean = true): ProcessResult {
        return process(listOf("xcrun", "simctl") + args.toList(), mergeStderr)
    }

    private fun process(
        command: List<String>,
        mergeStderr: Boolean = true,
        environment: Map<String, String> = emptyMap(),
    ): ProcessResult {
        return runProcess(command, mergeStderr, environment, execute = execute)
    }

    override fun screenshot(): ByteArray {
        val file = "/tmp/gekko-screenshot-$udid.png"
        simctl("io", udid, "screenshot", "--type=png", file)
        return process(listOf("cat", file), mergeStderr = false).stdout
    }

    override fun openLink(url: String) {
        // A link of the app's scheme starts it
        appStopped = false
        val result = simctl("openurl", udid, url)
        check(result.exitCode == 0) {
            val hint =
                if (isTv) "; an Apple TV has no browser, a link opens only in an app that registers its scheme" else ""
            "Opening $url failed: ${result.text}$hint"
        }
    }

    /**
     * True while the app under test is known to be stopped: gekko stopped it and nothing has started it since (a
     * launch, a link, an install or the system runner). A fresh start then does not stop it again.
     */
    private var appStopped = false

    override fun terminate(config: GekkoConfig) {
        appStopped = false
        appStopped = stopApp(bundleId(config))
    }

    /** The executable of the app under test on this simulator, see [appBinary]. */
    private var cachedAppBinary: String? = null

    /**
     * The executable of the installed app: `<container>/<Name>.app/<CFBundleExecutable>`, which is the command line of
     * its process on this Mac. Null when the app is not installed or its Info.plist cannot be read. Asked once; a new
     * install puts the app in a new container, so a path that is gone is asked again.
     */
    private fun appBinary(bundle: String): String? {
        val cached = cachedAppBinary
        if (cached != null && fileExists(cached)) {
            return cached
        }
        val app = simctl("get_app_container", udid, bundle, mergeStderr = false).text
        if (!app.startsWith("/")) return null
        val plist = "$app/Info.plist"
        val executable = process(listOf("plutil", "-extract", "CFBundleExecutable", "raw", plist), mergeStderr = false)
        val name = executable.text.trim()
        if (executable.exitCode != 0 || name.isEmpty()) return null
        return "$app/$name".also { cachedAppBinary = it }
    }

    /**
     * Stops the app under test by ending its process (SIGTERM, then SIGKILL after 3 s), which is what `simctl
     * terminate` does too. It does not go through CoreSimulator, which can stall `simctl terminate` for a minute and
     * more on a freshly booted simulator. True when the app runs no more. Without the path of the app (not installed,
     * Info.plist unreadable) `simctl terminate` is asked.
     */
    private fun stopApp(bundle: String): Boolean {
        val binary = appBinary(bundle) ?: return terminateApp(bundle).exitCode == 0
        // An app of a simulator is a process of this Mac whose command line starts with its executable
        val pattern = "^" + Regex("""[\\^$.|?*+()\[\]{}]""").replace(binary) { "\\" + it.value } + "( |$)"
        return process(listOf("sh", "-c", STOP_SCRIPT, "gekko", pattern)).exitCode == 0
    }

    /**
     * `simctl terminate` answers at once; one that hangs is asked again instead of holding the run for 300 s. A call
     * that runs out a second time throws.
     */
    private fun terminateApp(bundle: String): ProcessResult {
        return runProcessRetrying(
            listOf("xcrun", "simctl", "terminate", udid, bundle),
            TERMINATE_TIMEOUT_SECONDS,
            execute,
        )
    }

    override fun setDarkMode(enabled: Boolean): () -> Unit {
        check(!isTv) { "Switching the appearance is not supported on an Apple TV simulator" }
        val previous = simctl("ui", udid, "appearance").text.trim()
        val result = simctl("ui", udid, "appearance", if (enabled) "dark" else "light")
        check(result.exitCode == 0) { "Switching the appearance failed: ${result.text}" }
        return { if (previous == "light" || previous == "dark") simctl("ui", udid, "appearance", previous) }
    }

    override fun setLocation(latitude: Double, longitude: Double) {
        val result = simctl("location", udid, "set", "$latitude,$longitude")
        check(result.exitCode == 0) { "Setting the location failed: ${result.text}" }
    }

    /** Ending the simulation must never stop the other restores of a test, so a failure is not thrown. */
    override fun clearLocation() {
        simctl("location", udid, "clear")
    }

    override fun setPermissions(config: GekkoConfig, permissions: Map<String, Boolean>) {
        val bundle = bundleId(config)
        for ((name, granted) in permissions) {
            val result = simctl("privacy", udid, if (granted) "grant" else "revoke", PermissionNames.ios(name), bundle)
            check(result.exitCode == 0) { "Setting permission '$name' failed: ${result.text}" }
        }
    }

    /**
     * The app is stopped (unless it is known to be), then its data, the keychain and its permissions are reset at the
     * same time: none of them depends on another.
     */
    override fun clearData(config: GekkoConfig, phases: Phases) {
        val bundle = bundleId(config)
        if (!appStopped) phases.measure("terminate") { stopApp(bundle) }
        appStopped = false
        phases.parallel(
            "wipe" to
                {
                    val container = simctl("get_app_container", udid, bundle, "data").text
                    if (container.startsWith("/")) {
                        process(listOf("find", container, "-mindepth", "1", "-delete"))
                    }
                },
            "keychain" to { simctl("keychain", udid, "reset") },
            "privacy" to
                {
                    simctl("privacy", udid, "reset", "all", bundle)
                    config.ios.permissions.forEach { simctl("privacy", udid, "grant", it, bundle) }
                },
        )
        appStopped = true
    }

    override fun uninstall(config: GekkoConfig): List<String> {
        cachedAppBinary = null
        process(listOf("pkill", "-f", "xcodebuild test-without-building.*id=$udid"))
        val removed = mutableListOf<String>()
        val bundles = listOf(bundleId(config), RUNNER_HOST_BUNDLE, RUNNER_TESTS_BUNDLE)
        for (bundle in bundles.filter { isInstalled(it) }) {
            terminateApp(bundle)
            val result = simctl("uninstall", udid, bundle)
            check(result.exitCode == 0) { "Uninstalling $bundle failed: ${result.text}" }
            removed += bundle
        }
        process(
            listOf(
                "rm",
                "-rf",
                "/tmp/gekko-app-$udid",
                "/tmp/gekko-ios-runner-$udid.log",
                "/tmp/gekko-screenshot-$udid.png",
            )
        )
        removeStartupMocks()
        val left = bundles.filter { isInstalled(it) }
        check(left.isEmpty()) { "Still installed after uninstalling: ${left.joinToString()}" }
        return removed
    }

    private fun isInstalled(bundle: String): Boolean {
        return simctl("get_app_container", udid, bundle).exitCode == 0
    }

    override fun install(config: GekkoConfig, path: String?) {
        appStopped = false
        cachedAppBinary = null
        val source = path ?: config.ios.app ?: error("No app to install; pass a path or set ios.app in gekko.yaml")
        check(fileExists(source)) { "App not found: $source" }
        val app =
            if (source.endsWith(".zip")) AppleBuilds.appInArchive(source, "/tmp/gekko-app-$udid", bundleId(config))
            else source
        val result = simctl("install", udid, app)
        check(result.exitCode == 0) { "Installing $app failed: ${result.text}" }
    }

    /** The file with the mocks for the next start of the app; the agent in the app reads it and deletes it. */
    private var startupMocks: String? = null

    /** The private directory that holds that file; it stays until the mocks are taken back or the test ends. */
    private var startupMocksDirectory: String? = null

    /**
     * A simulator shares the file system of this computer, so the agent reads the mocks from a file. The mocks can hold
     * secrets (`${env.*}`), so the file is in a directory that only this user can enter and nobody can guess.
     */
    override fun setStartupMocks(config: GekkoConfig, mocks: String?) {
        removeStartupMocks()
        if (mocks == null) return
        val directory = createPrivateDirectory("gekko-mocks")
        startupMocksDirectory = directory
        val path = "$directory/mocks.json"
        writeTextFile(path, mocks)
        restrictToOwner(path)
        startupMocks = path
    }

    private fun removeStartupMocks() {
        startupMocksDirectory?.let { process(listOf("rm", "-rf", it)) }
        startupMocksDirectory = null
        startupMocks = null
    }

    override fun launch(config: GekkoConfig, arguments: Map<String, String>) {
        appStopped = false
        val framework = SimulatorArtifacts.agentFramework(config.ios, isTv)
        val environment =
            mutableMapOf("SIMCTL_CHILD_GEKKO_PORT" to "${agentPort()}", "SIMCTL_CHILD_GEKKO_TOKEN" to UserToken.value)
        if (framework != null) {
            val binary =
                if (framework.endsWith(".framework"))
                    "$framework/${framework.substringAfterLast('/').removeSuffix(".framework")}"
                else framework
            check(fileExists(binary)) {
                "${if (isTv) "ios.tvosAgentFramework" else "ios.agentFramework"} not found: $binary"
            }
            environment["SIMCTL_CHILD_DYLD_INSERT_LIBRARIES"] = binary
        }
        startupMocks?.let { environment["SIMCTL_CHILD_GEKKO_MOCKS"] = it }
        val result =
            process(
                listOf("xcrun", "simctl", "launch", udid, bundleId(config)) +
                    launchArguments +
                    arguments.flatMap { (key, value) -> listOf("-$key", value) },
                environment = environment,
            )
        // The app takes the mocks from the file once; a later start gets them again from the next setStartupMocks
        startupMocks = null
        if (result.exitCode != 0) {
            throw InfrastructureException("Launching ${bundleId(config)} on $udid failed: ${result.text}")
        }
    }

    // Building + launching the XCUITest runner takes a while; a second start on the same simulator kills the first
    override val runnerStartTimeoutMs: Long
        get() = 120_000

    // An Apple TV runner takes the screen when it starts, so it starts when a test needs it and gives the screen back
    override val startsSystemRunnerEarly: Boolean
        get() = !isTv

    override fun startSystemRunner(config: GekkoConfig, log: (String) -> Unit, appInFront: Boolean) {
        // The runner can bring the app to the front, which starts it
        appStopped = false
        val dir = SimulatorArtifacts.runnerDir(config.ios, isTv)
        log(if (isTv) "Starting tvOS system runner" else "Starting iOS system runner")
        // Starting the runner on an Apple TV takes the screen from the app: the runner gives it back
        val extra = if (appInFront && isTv) mapOf("TEST_RUNNER_GEKKO_ACTIVATE_TARGET" to "1") else emptyMap()
        AppleBuilds.startRunner(dir, udid, bundleId(config), systemPort(), extra)
    }

    override fun runnerDiagnostics(): String? {
        return AppleBuilds.tail(AppleBuilds.runnerLog(udid))
    }

    private var launchArguments: List<String> = emptyList()

    override fun startRecording(): Recording {
        val directory = env("TMPDIR")?.trimEnd('/') ?: "/tmp"
        val file = "$directory/gekko-record-${udid}-${nowMillis()}.mp4"
        val started =
            process(
                listOf(
                    "sh",
                    "-c",
                    "nohup xcrun simctl io \"\$1\" recordVideo --codec=h264 --force \"\$2\" >/dev/null 2>&1 & echo \$!",
                    "gekko",
                    udid,
                    file,
                )
            )
        val pid = started.text.lines().lastOrNull()?.trim().orEmpty()
        return object : Recording {
            override fun stop(path: String?): Boolean {
                // SIGINT lets simctl finish the file
                process(listOf("sh", "-c", "kill -2 \"\$1\" 2>/dev/null; sleep 2", "gekko", pid))
                val saved = path != null && process(listOf("cp", file, path)).exitCode == 0
                process(listOf("rm", "-f", file))
                return saved
            }
        }
    }

    override fun applySettings(config: GekkoConfig, settings: DeviceSettings): () -> Unit {
        launchArguments = AppleBuilds.settingsArguments(settings)
        return { launchArguments = emptyList() }
    }

    private fun bundleId(config: GekkoConfig): String {
        return config.app.ios ?: throw IllegalStateException("app.ios is not set in gekko.yaml")
    }

    companion object {
        /**
         * Terminating an app takes a second, on a slow CI machine up to 9 s; a call that takes longer hangs and is
         * asked again.
         */
        const val TERMINATE_TIMEOUT_SECONDS = 10

        /**
         * Ends the processes whose command line matches the pattern given as the argument: SIGTERM, then SIGKILL for
         * one that still runs after 3 s. Exits 0 when none of them runs any more.
         */
        private val STOP_SCRIPT =
            """pids=${'$'}(pgrep -f -- "${'$'}1") || exit 0
kill -TERM ${'$'}pids 2>/dev/null
for p in ${'$'}pids; do
  i=0
  while kill -0 "${'$'}p" 2>/dev/null && [ "${'$'}i" -lt 300 ]; do sleep 0.01; i=${'$'}((i + 1)); done
  kill -0 "${'$'}p" 2>/dev/null && kill -KILL "${'$'}p" 2>/dev/null
done
! pgrep -f -- "${'$'}1" >/dev/null"""
        const val RUNNER_HOST_BUNDLE = AppleBuilds.RUNNER_HOST_BUNDLE
        const val RUNNER_TESTS_BUNDLE = AppleBuilds.RUNNER_TESTS_BUNDLE

        fun bootedUdids(): List<String> {
            return bootedSimulators().map { it.udid }
        }

        /** The booted simulators with the runtime each one runs; empty without Xcode or when `simctl` fails. */
        fun bootedSimulators(): List<BootedSimulator> {
            if (isWindowsHost) {
                return emptyList()
            }
            // stderr stays out of the way: a warning of simctl would make the JSON unreadable
            val listed = runProcess(listOf("xcrun", "simctl", "list", "devices", "booted", "-j"), mergeStderr = false)
            return if (listed.exitCode == 0) BootedSimulator.parse(listed.text) else emptyList()
        }

        private fun singleBootedUdid(): String {
            val booted = bootedUdids()
            return when (booted.size) {
                0 -> error("No booted iOS simulator")
                1 -> booted[0]
                else -> error("Several simulators are booted (${booted.joinToString()}); choose one with -s")
            }
        }
    }
}

/**
 * A simulator that `simctl` lists as booted. The [runtime] is the key of its group in the list
 * (`com.apple.CoreSimulator.SimRuntime.tvOS-18-0`); an Apple TV is the one that runs a tvOS runtime.
 */
data class BootedSimulator(val udid: String, val runtime: String) {
    val isTv: Boolean
        get() = runtime.contains(".tvOS-")

    companion object {
        /** Reads the output of `xcrun simctl list devices booted -j`; unreadable output is an empty list. */
        fun parse(json: String): List<BootedSimulator> {
            val root =
                try {
                    Json.parseToJsonElement(json)
                } catch (unreadable: SerializationException) {
                    return emptyList()
                }
            val groups = (root as? JsonObject)?.get("devices") as? JsonObject ?: return emptyList()
            return groups.flatMap { (runtime, devices) ->
                (devices as? JsonArray).orEmpty().mapNotNull { device ->
                    val fields = device as? JsonObject
                    val udid = (fields?.get("udid") as? JsonPrimitive)?.contentOrNull
                    val state = (fields?.get("state") as? JsonPrimitive)?.contentOrNull
                    if (state == "Booted" && udid != null) BootedSimulator(udid, runtime) else null
                }
            }
        }
    }
}

object SimulatorPorts {
    private const val BASE = 20_000
    private const val SLOTS = 4_000

    /** Stable per simulator, so every CLI call finds the agent that an earlier call launched. */
    fun agent(udid: String): Int {
        return BASE + 2 * ((udid.hashCode() and 0x7fffffff) % SLOTS)
    }
}
