package com.submersion.libdivecomputer

import java.util.concurrent.CopyOnWriteArrayList

/**
 * One listener per Flutter engine the plugin is registered on.
 *
 * The app can run a second engine in the same process: WorkManager starts one
 * for a background task, and registering the plugin on it must not replace
 * the app's own listener (issue #5294). Every listener is served, and only
 * the engine whose Dart side listens keeps what it gets.
 *
 * Attaching, detaching and serving may happen on different threads; a pass
 * serves the listeners attached when it began.
 */
internal class EngineListeners<T : Any> {
    private val listeners = CopyOnWriteArrayList<T>()

    val isEmpty: Boolean get() = listeners.isEmpty()

    fun attach(listener: T) {
        listeners.add(listener)
    }

    fun detach(listener: T) {
        listeners.remove(listener)
    }

    /** Runs [action] on every listener; one that throws is skipped. */
    fun forEach(action: (T) -> Unit) {
        for (listener in listeners) {
            try {
                action(listener)
            } catch (_: Exception) {
                // An engine on its way out must not cost the others a line.
            }
        }
    }
}
