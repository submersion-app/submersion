package app.submersion

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class VoiceAnswerTest {
    /** Stands in for the engine and the clock. */
    private class Phone {
        val started = mutableListOf<String>()
        val stopped = mutableListOf<String>()
        val answers = mutableListOf<(Any?) -> Unit>()
        val timers = mutableListOf<() -> Unit>()
        val runner = VoiceActionRunner(
            start = { argument, onAnswer ->
                started += argument
                answers += onAnswer
                { stopped += argument }
            },
            later = { delay, action -> if (delay == 0L) action() else timers += action },
        )
    }

    private fun sentence(text: String) = mapOf("kind" to "answered", "text" to text)

    @Test
    fun theSentenceIsReadFromTheAnswer() {
        assertEquals("Today.", voiceAnswerText(sentence("Today.")))
        for (bad in listOf(null, "Today.", emptyMap<String, Any>(), sentence(""), mapOf("text" to 3))) {
            assertNull(voiceAnswerText(bad))
        }
    }

    @Test
    fun anAnswerIsGivenOnceAndTheEngineStopped() {
        val phone = Phone()
        val given = mutableListOf<String?>()
        phone.runner.ask("last_dive") { given += it }
        phone.answers.single()(sentence("Today."))
        phone.answers.single()(sentence("again"))
        phone.timers.single()()
        assertEquals(listOf<String?>("Today."), given)
        assertEquals(listOf("last_dive"), phone.stopped)
    }

    @Test
    fun noAnswerInTimeIsNull() {
        val phone = Phone()
        val given = mutableListOf<String?>()
        phone.runner.ask("last_dive") { given += it }
        phone.timers.single()()
        assertEquals(listOf<String?>(null), given)
        assertEquals(listOf("last_dive"), phone.stopped)
    }

    @Test
    fun aSecondQuestionWaitsForTheFirst() {
        val phone = Phone()
        val given = mutableListOf<String?>()
        phone.runner.ask("last_dive") { given += it }
        phone.runner.ask("dives_this_year") { given += it }
        assertEquals(listOf("last_dive"), phone.started)
        phone.answers[0](sentence("one"))
        assertEquals(listOf("last_dive", "dives_this_year"), phone.started)
        phone.answers[1](sentence("two"))
        assertEquals(listOf<String?>("one", "two"), given)
    }

    @Test
    fun aCancelledQuestionIsNotAnsweredAndTheNextOneRuns() {
        val phone = Phone()
        val given = mutableListOf<String?>()
        val cancelRunning = phone.runner.ask("last_dive") { given += it }
        val cancelWaiting = phone.runner.ask("last_dive") { given += it }
        phone.runner.ask("dives_this_year") { given += it }
        cancelWaiting()
        cancelRunning()
        assertEquals(listOf("last_dive", "dives_this_year"), phone.started)
        phone.answers[1](sentence("two"))
        assertEquals(listOf<String?>("two"), given)
    }

    @Test
    fun anEngineThatCannotStartIsNoAnswer() {
        val given = mutableListOf<String?>()
        val runner = VoiceActionRunner(
            start = { _, _ -> throw IllegalStateException("no engine") },
            later = { _, _ -> },
        )
        repeat(2) { runner.ask("last_dive") { given += it } }
        assertEquals(listOf<String?>(null, null), given)
    }
}
