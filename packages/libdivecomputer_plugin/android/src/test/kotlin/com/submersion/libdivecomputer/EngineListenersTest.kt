package com.submersion.libdivecomputer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// Issue #5294: a WorkManager task starts a second Flutter engine in the app's
// process, and registering the plugin on it replaced the one log link the app
// had. From then on every native Bluetooth line went to the background engine.
class EngineListenersTest {

    private class FakeEngine(private val broken: Boolean = false) {
        val lines = mutableListOf<String>()

        fun log(line: String) {
            if (broken) throw IllegalStateException("engine is gone")
            lines.add(line)
        }
    }

    @Test
    fun aBackgroundEngineLeavesTheAppsLinkAlone() {
        val listeners = EngineListeners<FakeEngine>()
        val app = FakeEngine()
        val background = FakeEngine()

        listeners.attach(app)
        listeners.forEach { it.log("before") }
        listeners.attach(background)
        listeners.forEach { it.log("during") }
        listeners.detach(background)
        listeners.forEach { it.log("after") }

        assertEquals(listOf("before", "during", "after"), app.lines)
        assertEquals(listOf("during"), background.lines)
    }

    @Test
    fun aReplacedEngineHandsOverToTheNewOne() {
        // Android can attach the new engine before the old one is gone.
        val listeners = EngineListeners<FakeEngine>()
        val old = FakeEngine()
        val new = FakeEngine()

        listeners.attach(old)
        listeners.attach(new)
        listeners.detach(old)
        listeners.forEach { it.log("reconnected") }

        assertEquals(listOf("reconnected"), new.lines)
        assertEquals(emptyList<String>(), old.lines)
    }

    @Test
    fun itIsEmptyOnceEveryEngineIsGone() {
        val listeners = EngineListeners<FakeEngine>()
        val app = FakeEngine()
        assertTrue(listeners.isEmpty)

        listeners.attach(app)
        assertFalse(listeners.isEmpty)

        listeners.detach(app)
        assertTrue(listeners.isEmpty)
    }

    @Test
    fun aListenerThatThrowsDoesNotStopTheOthers() {
        val listeners = EngineListeners<FakeEngine>()
        val app = FakeEngine()

        listeners.attach(FakeEngine(broken = true))
        listeners.attach(app)
        listeners.forEach { it.log("line") }

        assertEquals(listOf("line"), app.lines)
    }

    @Test
    fun aListenerMayDetachWhileALineIsHandedOver() {
        // Lines are handed over on the main thread while engines come and go.
        val listeners = EngineListeners<FakeEngine>()
        val first = FakeEngine()
        val second = FakeEngine()
        listeners.attach(first)
        listeners.attach(second)

        listeners.forEach {
            listeners.detach(first)
            it.log("line")
        }

        assertEquals(listOf("line"), first.lines)
        assertEquals(listOf("line"), second.lines)
    }
}
