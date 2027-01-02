package com.submersion.libdivecomputer

import org.junit.Assert.assertEquals
import org.junit.Test

// Issue #5294: a line handed to the app's log is gone if the engine goes away
// before its Dart side takes it, so it is kept until an engine confirms it.
class LogHandoffTest {

    private class FakeEngine {
        val replies = mutableListOf<(Boolean) -> Unit>()
    }

    private val engines = EngineListeners<FakeEngine>()
    private val handoff = LogHandoff(engines)
    private val lost = mutableListOf<String>()

    private fun hand(line: String) =
        handoff.hand({ lost.add(line) }) { engine, reply ->
            engine.replies.add(reply)
        }

    private fun detach(engine: FakeEngine) {
        engines.detach(engine)
        handoff.detach(engine)
    }

    @Test
    fun aConfirmedLineIsNotLost() {
        val app = FakeEngine().also(engines::attach)

        hand("line")
        app.replies.single()(true)
        detach(app)

        assertEquals(emptyList<String>(), lost)
    }

    @Test
    fun aLineIsLostWhenTheEngineLeftBeforeItWasSent() {
        val app = FakeEngine().also(engines::attach)
        detach(app)

        hand("line")

        assertEquals(listOf("line"), lost)
    }

    @Test
    fun aLineIsLostWhenTheEngineLeavesBeforeConfirmingIt() {
        val app = FakeEngine().also(engines::attach)

        hand("first")
        hand("second")
        app.replies[0](true)
        detach(app)

        assertEquals(listOf("second"), lost)
    }

    @Test
    fun aLineNoEngineTakesIsLostOnce() {
        val first = FakeEngine().also(engines::attach)
        val second = FakeEngine().also(engines::attach)

        hand("line")
        first.replies.single()(false)
        assertEquals(emptyList<String>(), lost)
        second.replies.single()(false)
        detach(first)
        detach(second)

        assertEquals(listOf("line"), lost)
    }

    @Test
    fun oneEngineThatTakesTheLineIsEnough() {
        val app = FakeEngine().also(engines::attach)
        val background = FakeEngine().also(engines::attach)

        hand("line")
        app.replies.single()(true)
        background.replies.single()(false)
        detach(background)

        assertEquals(emptyList<String>(), lost)
    }

    @Test
    fun anEngineThatThrowsHasNotTakenTheLine() {
        engines.attach(FakeEngine())

        handoff.hand({ lost.add("line") }) { _, _ ->
            throw IllegalStateException("engine is gone")
        }

        assertEquals(listOf("line"), lost)
    }
}
