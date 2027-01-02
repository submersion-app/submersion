package com.submersion.libdivecomputer

/**
 * Hands log lines to the app's engines and keeps each one until an engine
 * confirms it.
 *
 * An engine can go away between the moment a line is sent and the moment its
 * Dart side takes it, or have no Dart side that listens. Once every engine a
 * line was sent to has refused it or left, its onLost runs, once, so that the
 * line can go somewhere else (issue #5294).
 *
 * Main thread only, where engines detach and replies arrive.
 */
internal class LogHandoff<T : Any>(private val engines: EngineListeners<T>) {
    private class Line<T>(val waitingFor: MutableSet<T>, val onLost: () -> Unit)

    // Every line no engine has confirmed yet.
    private val open = mutableSetOf<Line<T>>()

    /**
     * Calls [send] for each engine, with the callback that says whether it
     * took the line. An engine for which [send] throws has not.
     */
    fun hand(onLost: () -> Unit, send: (T, (Boolean) -> Unit) -> Unit) {
        val targets = mutableSetOf<T>()
        engines.forEach { targets.add(it) }
        val line = Line(targets.toMutableSet(), onLost)
        open.add(line)
        for (engine in targets) {
            try {
                send(engine) { taken ->
                    if (taken) open.remove(line) else giveUp(line, engine)
                }
            } catch (_: Exception) {
                giveUp(line, engine)
            }
        }
        if (targets.isEmpty()) lose(line)
    }

    /** Stops waiting for [engine], which is going away. */
    fun detach(engine: T) {
        for (line in open.toList()) giveUp(line, engine)
    }

    private fun giveUp(line: Line<T>, engine: T) {
        line.waitingFor.remove(engine)
        if (line.waitingFor.isEmpty()) lose(line)
    }

    private fun lose(line: Line<T>) {
        if (open.remove(line)) line.onLost()
    }
}
