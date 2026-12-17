package com.jakala.gekko.agent

import com.jakala.gekko.protocol.MockRules
import com.jakala.gekko.protocol.Protocol
import java.io.File
import java.util.Base64
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class GekkoShellProviderTest {
    private val directory = kotlin.io.path.createTempDirectory("gekko-provider").toFile().apply { deleteOnExit() }
    private val decode = { part: String -> Base64.getDecoder().decode(part) }

    private fun handle(method: String, arg: String? = null): Boolean {
        return GekkoShellProvider.handle(directory, method, arg, decode)
    }

    private fun encode(text: String): String {
        return Base64.getEncoder().encodeToString(text.toByteArray())
    }

    @Test
    fun adbAndRootMayCallInEveryUserButNoApp() {
        assertTrue(GekkoShellProvider.isShellOrRoot(2000))
        assertTrue(GekkoShellProvider.isShellOrRoot(0))
        assertTrue(GekkoShellProvider.isShellOrRoot(1_002_000))
        assertFalse(GekkoShellProvider.isShellOrRoot(10_123))
        assertFalse(GekkoShellProvider.isShellOrRoot(1000))
    }

    @Test
    fun theKeyLandsInTheFileTheAgentReads() {
        assertTrue(handle(Protocol.PROVIDER_SET_KEY, "abc123\n"))

        assertEquals("abc123", File(directory, Protocol.AGENT_KEY_FILE).readText())
        assertEquals("abc123", GekkoInitializer.readKey(File(directory, Protocol.AGENT_KEY_FILE))?.decodeToString())
    }

    @Test
    fun anEmptyKeyIsRefused() {
        assertFailsWith<IllegalArgumentException> { handle(Protocol.PROVIDER_SET_KEY, " ") }
    }

    @Test
    fun theMocksArePutInPlaceOnlyWhenAllPartsArrived() {
        handle(Protocol.PROVIDER_MOCKS_BEGIN, encode("{\"type\":"))
        handle(Protocol.PROVIDER_MOCKS_APPEND, encode("\"setMocks\"}"))
        val mocks = File(directory, MockRules.STARTUP_FILE)
        assertFalse(mocks.exists())

        handle(Protocol.PROVIDER_MOCKS_COMMIT)

        assertEquals("{\"type\":\"setMocks\"}", mocks.readText())
    }

    @Test
    fun aNewBeginDropsThePartsOfAnEarlierOne() {
        handle(Protocol.PROVIDER_MOCKS_BEGIN, encode("old"))
        handle(Protocol.PROVIDER_MOCKS_BEGIN, encode("new"))
        handle(Protocol.PROVIDER_MOCKS_COMMIT)

        assertEquals("new", File(directory, MockRules.STARTUP_FILE).readText())
    }

    @Test
    fun clearTakesBackMocksThatNoStartPickedUp() {
        handle(Protocol.PROVIDER_MOCKS_BEGIN, encode("mocks"))
        handle(Protocol.PROVIDER_MOCKS_COMMIT)

        handle(Protocol.PROVIDER_MOCKS_CLEAR)

        assertFalse(File(directory, MockRules.STARTUP_FILE).exists())
    }

    @Test
    fun anUnknownMethodIsNotHandled() {
        assertFalse(handle("somethingElse"))
    }
}
