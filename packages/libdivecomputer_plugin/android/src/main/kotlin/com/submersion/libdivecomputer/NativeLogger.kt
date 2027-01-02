package com.submersion.libdivecomputer

import android.os.Handler
import android.os.Looper
import android.util.Log

/**
 * Centralized logger that sends log events back to Flutter via Pigeon
 * while also logging to Android logcat.
 */
object NativeLogger {
    // One link per Flutter engine, as on iOS (issue #6088).
    private val flutterApis = EngineListeners<DiveComputerFlutterApi>()
    private val handoff = LogHandoff(flutterApis)
    private val mainHandler = Handler(Looper.getMainLooper())

    /** Sends log lines to [api] as well, from the next one on. */
    fun attach(api: DiveComputerFlutterApi) = flutterApis.attach(api)

    /** Stops sending to [api], whose engine is going away. Main thread only. */
    fun detach(api: DiveComputerFlutterApi) {
        flutterApis.detach(api)
        handoff.detach(api)
    }

    fun d(tag: String, category: String, message: String) {
        Log.d(tag, message)
        sendToFlutter(category, "DEBUG", message)
    }

    fun i(tag: String, category: String, message: String) {
        Log.i(tag, message)
        sendToFlutter(category, "INFO", message)
    }

    fun w(tag: String, category: String, message: String) {
        Log.w(tag, message)
        sendToFlutter(category, "WARN", message)
    }

    fun e(tag: String, category: String, message: String) {
        Log.e(tag, message)
        sendToFlutter(category, "ERROR", message)
    }

    /**
     * Sends a line to the app's log alone, for a caller that wrote it to
     * logcat itself. Returns false when no engine is there to take it, as in
     * the :dc process. After true, [onLost] runs on the main thread if it
     * turns out that no engine took the line: one can leave before Dart does.
     */
    fun forward(
        category: String, level: String, message: String, onLost: () -> Unit
    ): Boolean {
        if (flutterApis.isEmpty) return false
        mainHandler.post {
            handoff.hand(onLost) { api, reply ->
                api.onLogEvent(category, level, message) { reply(it.isSuccess) }
            }
        }
        return true
    }

    private fun sendToFlutter(category: String, level: String, message: String) {
        mainHandler.post {
            flutterApis.forEach { it.onLogEvent(category, level, message) {} }
        }
    }
}
