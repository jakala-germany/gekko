package com.jakala.gekko.agent

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.util.Base64
import com.jakala.gekko.protocol.MockRules
import com.jakala.gekko.protocol.Protocol
import java.io.File

/**
 * How the CLI hands the key and the startup mocks to an app whose build is not debuggable, where `run-as` is refused:
 * `adb shell content call --uri content://<appId>.gekko --method ...`. Only adb (shell) and root may call: the manifest
 * asks for `DUMP`, which no app outside the system can hold, and every call checks the uid of the caller as well. So no
 * other app can hand the agent a key of its own and give orders with it, as `run-as` ensures in a debuggable build.
 *
 * The provider writes the same files that the CLI writes with `run-as`, so the agent reads its key and its mocks the
 * same way in both builds.
 */
class GekkoShellProvider : ContentProvider() {
    override fun onCreate(): Boolean {
        return true
    }

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        if (!isShellOrRoot(Binder.getCallingUid())) {
            throw SecurityException("Only adb and root may call the gekko agent")
        }
        val directory = File(context?.applicationInfo?.dataDir ?: return null)
        val handled = handle(directory, method, arg)
        return if (handled) Bundle().apply { putString(Protocol.PROVIDER_RESULT_KEY, Protocol.PROVIDER_RESULT_OK) }
        else null
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? {
        return null
    }

    override fun getType(uri: Uri): String? {
        return null
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? {
        return null
    }

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int {
        return 0
    }

    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int {
        return 0
    }

    internal companion object {
        private const val ROOT_UID = 0
        private const val SHELL_UID = 2000
        private const val PER_USER_RANGE = 100_000
        private const val PART_SUFFIX = ".part"

        /** adb (shell) or root, in any user of the device. */
        fun isShellOrRoot(uid: Int): Boolean {
            val appId = uid % PER_USER_RANGE
            return appId == ROOT_UID || appId == SHELL_UID
        }

        /**
         * Carries out [method] in the private [directory] of the app; false for a method it does not know. [decode]
         * turns a Base64 part of the mocks into bytes.
         */
        fun handle(
            directory: File,
            method: String,
            arg: String?,
            decode: (String) -> ByteArray = { Base64.decode(it, Base64.DEFAULT) },
        ): Boolean {
            val mocks = File(directory, MockRules.STARTUP_FILE)
            val part = File(directory, MockRules.STARTUP_FILE + PART_SUFFIX)
            when (method) {
                Protocol.PROVIDER_SET_KEY -> {
                    val key = requireNotNull(arg?.trim()?.takeIf { it.isNotEmpty() }) { "No key" }
                    writeInPlace(File(directory, Protocol.AGENT_KEY_FILE), key.toByteArray(Charsets.UTF_8))
                }
                Protocol.PROVIDER_MOCKS_BEGIN -> part.writeBytes(decode(arg.orEmpty()))
                Protocol.PROVIDER_MOCKS_APPEND -> part.appendBytes(decode(arg.orEmpty()))
                Protocol.PROVIDER_MOCKS_COMMIT -> check(part.renameTo(mocks)) { "No mocks to put in place" }
                Protocol.PROVIDER_MOCKS_CLEAR -> {
                    part.delete()
                    mocks.delete()
                }
                else -> return false
            }
            return true
        }

        /** Renames the file into place, so the agent, which reads it with every request, never sees it half written. */
        private fun writeInPlace(file: File, content: ByteArray) {
            val part = File(file.parentFile, file.name + PART_SUFFIX)
            part.writeBytes(content)
            check(part.renameTo(file)) { "Could not write ${file.name}" }
        }
    }
}
