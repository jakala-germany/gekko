package com.jakala.gekko.cli

import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch

/** Hands every item to the first free worker; no item is repeated and all workers run concurrently. */
suspend fun <T> distribute(items: List<T>, workerCount: Int, work: suspend (worker: Int, item: T) -> Unit) {
    val queue = Channel<T>(Channel.UNLIMITED)
    items.forEach { queue.trySend(it) }
    queue.close()
    coroutineScope {
        repeat(workerCount) { worker ->
            launch {
                for (item in queue) {
                    work(worker, item)
                }
            }
        }
    }
}

/** Hands every item to every worker, in order; all workers run concurrently. */
suspend fun <T> replicate(items: List<T>, workerCount: Int, work: suspend (worker: Int, item: T) -> Unit) {
    coroutineScope {
        repeat(workerCount) { worker ->
            launch {
                for (item in items) {
                    work(worker, item)
                }
            }
        }
    }
}

class DeviceRef(val platform: Platform, val id: String, val physical: Boolean = false) {
    /** Devices of a group share the tests of the run; every browser engine is a group of its own. */
    val group: String
        get() {
            return if (platform == Platform.Web) WebSessions.engineOf(id) else platform.key
        }

    fun create(config: GekkoConfig): Device {
        return when (platform) {
            Platform.Android -> AdbDevice(id).also { it.requireSupportedApi() }
            Platform.Ios -> if (physical) PhysicalIosDevice(id) else SimctlDevice(id)
            Platform.Web -> WebDevice(id, config)
        }
    }
}

object DeviceResolver {
    const val ALL = "all"

    /**
     * Maps adb serials, booted simulator UDIDs, the UDIDs of iPhones on a USB cable and browser names (`chromium`,
     * `firefox-2`, ...) to devices; `all` stands for every attached device, booted simulator, iPhone and running web
     * session, unknown ids are an error listing what is available. A browser needs no session to be named: it is
     * started when the run needs it.
     */
    fun resolve(
        ids: List<String>,
        androidSerials: List<String>,
        simulatorUdids: List<String>,
        webSessions: List<String> = emptyList(),
        physicalUdids: List<String> = emptyList(),
    ): List<DeviceRef> {
        if (ids == listOf(ALL)) {
            check(
                androidSerials.isNotEmpty() ||
                    simulatorUdids.isNotEmpty() ||
                    webSessions.isNotEmpty() ||
                    physicalUdids.isNotEmpty()
            ) {
                "No device connected, no simulator booted and no web session running"
            }
            return androidSerials.map { DeviceRef(Platform.Android, it) } +
                simulatorUdids.map { DeviceRef(Platform.Ios, it) } +
                physicalUdids.map { DeviceRef(Platform.Ios, it, physical = true) } +
                webSessions.map { DeviceRef(Platform.Web, it) }
        }
        return ids.map { id ->
            // An iPhone is found by its UDID with or without the dash, in any case
            val iphone = physicalUdids.firstOrNull { Usbmux.normalize(it) == Usbmux.normalize(id) }
            when {
                id in androidSerials -> DeviceRef(Platform.Android, id)
                id in simulatorUdids -> DeviceRef(Platform.Ios, id)
                iphone != null -> DeviceRef(Platform.Ios, iphone, physical = true)
                WebSessions.isWebId(id) -> DeviceRef(Platform.Web, id)
                else ->
                    error(
                        "Unknown device '$id'. Android: ${androidSerials.joinToString().ifEmpty { "none" }}; " +
                            "iOS simulators: ${simulatorUdids.joinToString().ifEmpty { "none" }}; " +
                            "iPhones: ${physicalUdids.joinToString().ifEmpty { "none" }}; " +
                            "web: chromium, firefox or webkit, with -2, -3 for more of one"
                    )
            }
        }
    }
}
