package com.jakala.gekko.protocol

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
sealed interface Response {
    @Serializable @SerialName("ok") data object Ok : Response

    /**
     * [protocol] is the wire format number (see [Protocol]), [role] one of [Protocol.ROLE_AGENT] /
     * [Protocol.ROLE_RUNNER]. [commands] are the wire names of the commands the server serves; a server older than
     * 1.4.0 leaves them out, which a client reads as the set of 1.3.0.
     */
    @Serializable
    @SerialName("hello")
    data class HelloResult(
        val protocol: Int,
        val version: String,
        val role: String,
        val commands: List<String> = emptyList(),
    ) : Response

    /**
     * [density] is pixels per dp (1 on iOS, where coordinates are points); [rtl] is true for a right-to-left layout.
     */
    @Serializable @SerialName("metrics") data class MetricsResult(val density: Float, val rtl: Boolean) : Response

    @Serializable @SerialName("tree") data class TreeResult(val windows: List<UiNode>) : Response

    /**
     * The answer to [Command.UiDump]: [rotation] is the rotation of the display (0 to 3, a quarter turn each),
     * [windows] the root of the window in front, as the dump reads it.
     */
    @Serializable
    @SerialName("uiDump")
    data class UiDumpResult(val rotation: Int, val windows: List<DumpNode>) : Response

    @Serializable @SerialName("foreground") data class ForegroundResult(val appInForeground: Boolean) : Response

    /** [present] is true while a system alert covers the app, see [Command.SystemAlert]. */
    @Serializable @SerialName("systemAlert") data class SystemAlertResult(val present: Boolean) : Response

    @Serializable @SerialName("screenshot") data class ScreenshotResult(val pngBase64: String) : Response

    /** The requests the network mocks answered since the last [Command.MockHits], oldest first. */
    @Serializable @SerialName("mockHits") data class MockHitsResult(val hits: List<MockHit>) : Response

    /**
     * The in-app agent only serves commands while the app owns the focus; the CLI then asks the system runner.
     * [inBackground] is true when the app was left (home, back, another app in front): none of its activities is
     * started any more, so it does not come back by itself and the CLI does not wait for it. False while the app is
     * only covered (a dialog or sheet of its own takes the focus for a moment), and always from older agents.
     */
    @Serializable @SerialName("notForeground") data class NotForeground(val inBackground: Boolean = false) : Response

    /**
     * [kind] is one of [ErrorKind] when the server knows what went wrong; [settled] tells whether the screen was done
     * loading when the wait ended (null when it was not checked).
     */
    @Serializable
    @SerialName("error")
    data class Error(val message: String, val kind: String? = null, val settled: Boolean? = null) : Response
}

object ErrorKind {
    /** No node matched the selector. */
    const val NOT_FOUND = "notFound"

    /** Nodes match but none is on screen. */
    const val NOT_ON_SCREEN = "notOnScreen"

    /** Nodes match but none is enabled. */
    const val DISABLED = "disabled"

    /** The matched node does not support the action (not editable, nothing scrollable). */
    const val REJECTED = "rejected"

    /** The request could not be understood or is not served by this server. */
    const val UNSUPPORTED = "unsupported"

    /** The wait for an expected state ran out. */
    const val TIMEOUT = "timeout"

    /** The request is not signed with the key of this server (the answer is not signed either). */
    const val UNAUTHORIZED = "unauthorized"

    /** The server has no key yet, so it cannot tell friend from foe (the answer is not signed). */
    const val NO_KEY = "noKey"

    /** The request names another session than the one of this server, e.g. because the app was restarted. */
    const val SESSION = "session"
}
