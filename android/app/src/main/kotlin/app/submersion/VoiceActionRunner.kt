package app.submersion

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/** The sentence in what Dart sent, or null when there is none. */
internal fun voiceAnswerText(arguments: Any?): String? =
    ((arguments as? Map<*, *>)?.get("text") as? String)?.takeIf { it.isNotEmpty() }

/**
 * Asks Dart a question with no screen, one question at a time. Main thread
 * only.
 *
 * [start] begins a question, calls back with what Dart sent and returns what
 * stops it. [later] runs an action after a delay in milliseconds.
 */
internal class VoiceActionRunner(
    private val start: (String, (Any?) -> Unit) -> () -> Unit,
    private val later: (Long, () -> Unit) -> Unit,
) {
    private class Question(val argument: String, val onDone: (String?) -> Unit) {
        var stop: (() -> Unit)? = null
        var over = false
    }

    private val waiting = ArrayDeque<Question>()
    private var current: Question? = null

    /**
     * Calls [onDone] with the sentence, or with null when Dart sent none in
     * time. Returns what cancels the question; [onDone] is then never called.
     */
    fun ask(argument: String, onDone: (String?) -> Unit): () -> Unit {
        val question = Question(argument, onDone)
        waiting.addLast(question)
        startNext()
        return { end(question) }
    }

    private fun startNext() {
        if (current != null) return
        val question = waiting.removeFirstOrNull() ?: return
        current = question
        later(TIMEOUT_MS) { finish(question, null) }
        try {
            question.stop = start(question.argument) { finish(question, voiceAnswerText(it)) }
        } catch (e: Exception) {
            finish(question, null)
        }
    }

    private fun finish(question: Question, text: String?) {
        if (end(question)) question.onDone(text)
    }

    /** False when [question] was over already. */
    private fun end(question: Question): Boolean {
        if (question.over) return false
        question.over = true
        waiting.remove(question)
        if (current === question) {
            current = null
            // After this message: the engine is still delivering the answer.
            question.stop?.let { later(0, it) }
            startNext()
        }
        return true
    }

    companion object {
        /** Dart gives up after 10 seconds and says so, so wait a bit longer. */
        private const val TIMEOUT_MS = 12_000L

        private var shared: VoiceActionRunner? = null

        fun shared(context: Context): VoiceActionRunner = shared ?: run {
            val app = context.applicationContext
            val main = Handler(Looper.getMainLooper())
            VoiceActionRunner(
                start = { argument, onAnswer -> startEngine(app, argument, onAnswer) },
                later = { delay, action -> main.postDelayed(action, delay) },
            ).also { shared = it }
        }
    }
}

/**
 * Runs `voiceActionMain` in an engine of its own. The app may be closed, and
 * when it is open its engine is left alone.
 */
private fun startEngine(context: Context, argument: String, onAnswer: (Any?) -> Unit): () -> Unit {
    val loader = FlutterInjector.instance().flutterLoader()
    loader.startInitialization(context)
    loader.ensureInitializationComplete(context, null)
    val engine = FlutterEngine(context)
    MethodChannel(engine.dartExecutor.binaryMessenger, "app.submersion/voice_actions")
        .setMethodCallHandler { call, result ->
            result.success(null)
            if (call.method == "answer") onAnswer(call.arguments)
        }
    engine.dartExecutor.executeDartEntrypoint(
        DartExecutor.DartEntrypoint(
            loader.findAppBundlePath(),
            "package:submersion/features/voice_actions/voice_entry_point.dart",
            "voiceActionMain",
        ),
        listOf(argument),
    )
    return { engine.destroy() }
}
