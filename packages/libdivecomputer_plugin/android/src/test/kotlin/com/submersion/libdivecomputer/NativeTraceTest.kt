package com.submersion.libdivecomputer

import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

// Issue #5294: the app's Dart side writes submersion.log too, and finds the
// end of the file when it opens it, so a line appended from here in between
// is overwritten. While the app listens, its own writer takes the line.
class NativeTraceTest {

    private lateinit var log: File
    private val sentToApp = mutableListOf<String>()
    private val loseLine = mutableListOf<() -> Unit>()
    private val appLog = NativeTrace.appLog

    @Before
    fun setUp() {
        log = File.createTempFile("submersion", ".txt")
        NativeTrace.attach(log)
    }

    @After
    fun tearDown() {
        NativeTrace.appLog = appLog
        NativeTrace.attach(null)
        log.delete()
    }

    private fun appListens(listens: Boolean) {
        NativeTrace.appLog = { level, message, onLost ->
            if (listens) {
                sentToApp.add("$level $message")
                loseLine.add(onLost)
            }
            listens
        }
    }

    @Test
    fun aLibdivecomputerLineGoesToTheAppAloneWhileItListens() {
        appListens(true)

        NativeTrace.writeLibdc("INFO", "Transfer: 2 dives in 253.0 s")

        assertEquals(listOf("INFO Transfer: 2 dives in 253.0 s"), sentToApp)
        assertEquals("", log.readText())
    }

    @Test
    fun aLibdivecomputerLineGoesToTheFileWithNoAppToTakeIt() {
        // The :dc process, which runs serial downloads, has no Flutter engine.
        appListens(false)

        NativeTrace.writeLibdc("WARN", "Unexpected packet header byte (00).")

        val line = log.readText()
        assertTrue(line, line.endsWith(
            "] [LDC] [WARN] Unexpected packet header byte (00).\n"))
    }

    @Test
    fun aLineTheAppNeverTookGoesToTheFileUnderItsOwnTime() {
        // The engine went away with the line still on its way to Dart.
        appListens(true)

        val before = Date()
        NativeTrace.writeLibdc("WARN", "Failed to receive the answer.")
        val after = Date()
        assertEquals("", log.readText())
        Thread.sleep(20)
        loseLine.single()()

        val line = log.readText()
        assertTrue(line, line.endsWith(
            "] [LDC] [WARN] Failed to receive the answer.\n"))
        val logged = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS", Locale.US)
            .parse(line.substring(1, 24))!!
        assertTrue(line, !logged.before(before) && !logged.after(after))
    }

    @Test
    fun aCrashBreadcrumbAlwaysGoesToTheFile() {
        // It has to be on disk before the operation that may kill the process.
        appListens(true)

        NativeTrace.d("usb write req=2 timeout=3000")

        assertEquals(emptyList<String>(), sentToApp)
        assertTrue(log.readText().endsWith(
            "] [SER] [DEBUG] usb write req=2 timeout=3000\n"))
    }
}
