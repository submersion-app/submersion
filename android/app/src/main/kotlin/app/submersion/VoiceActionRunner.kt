package app.submersion

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.github.dart_lang.jni.JniPlugin
import com.github.dart_lang.jni_flutter.JniFlutterPlugin
import com.it_nomads.fluttersecurestorage.FlutterSecureStoragePlugin
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin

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

    /**
     * Like [ask], but a locked phone only gets Dart's sentence saying so: when
     * it is locked now, and when it locks before the answer is given.
     */
    fun askUnlocked(
        argument: String,
        isLocked: () -> Boolean,
        onDone: (String?) -> Unit,
    ): () -> Unit {
        if (isLocked()) return ask(DEVICE_LOCKED, onDone)
        var cancel = {}
        cancel = ask(argument) { text ->
            if (text != null && isLocked()) {
                cancel = ask(DEVICE_LOCKED, onDone)
            } else {
                onDone(text)
            }
        }
        return { cancel() }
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
        /** Dart declines in the phone's language and reads nothing. */
        private const val DEVICE_LOCKED = "device_locked"

        /**
         * Dart gives up after 10 seconds and says so, but counts only from
         * when it runs. The rest is for starting the engine, which is slow on
         * a busy phone.
         */
        private const val TIMEOUT_MS = 20_000L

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
 *
 * Only the plugins that reading the logbook needs are registered. Several of
 * the others keep static state, which would be taken from the open app and
 * left pointing at this engine after it is gone.
 */
private fun startEngine(context: Context, argument: String, onAnswer: (Any?) -> Unit): () -> Unit {
    val loader = FlutterInjector.instance().flutterLoader()
    loader.startInitialization(context)
    loader.ensureInitializationComplete(context, null)
    val engine = FlutterEngine(context, null, false)
    engine.plugins.add(SharedPreferencesPlugin())
    engine.plugins.add(FlutterSecureStoragePlugin())
    // These two are how path_provider finds the app's folders.
    engine.plugins.add(JniPlugin())
    engine.plugins.add(JniFlutterPlugin())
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
