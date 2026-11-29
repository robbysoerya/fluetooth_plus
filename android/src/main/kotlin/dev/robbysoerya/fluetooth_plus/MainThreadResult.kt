package dev.robbysoerya.fluetooth_plus

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel.Result
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Thread-safe, idempotent wrapper around [Result] that guarantees at-most-once
 * completion on Android's main UI thread and ensures error details are codec-safe.
 */
internal class MainThreadResult(
    private val delegate: Result,
    private val mainHandler: Handler = Handler(Looper.getMainLooper())
) {
    private val completed = AtomicBoolean(false)

    fun success(value: Any?) {
        if (!completed.compareAndSet(false, true)) return
        runOnMain { delegate.success(value) }
    }

    fun error(code: String, message: String?, throwable: Throwable? = null) {
        if (!completed.compareAndSet(false, true)) return
        val safeDetails: String? = throwable?.stackTraceToString()
        runOnMain { delegate.error(code, message, safeDetails) }
    }

    fun notImplemented() {
        if (!completed.compareAndSet(false, true)) return
        runOnMain { delegate.notImplemented() }
    }

    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            block()
        } else {
            mainHandler.post(block)
        }
    }
}
