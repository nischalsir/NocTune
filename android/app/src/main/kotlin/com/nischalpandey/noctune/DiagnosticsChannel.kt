package com.nischalpandey.noctune

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * What the Logs page tells beside the app's own log: "lastCrash" is how the
 * app ended unexpectedly, "device" the phone it runs on. "runtimeError" keeps
 * an error of the Dart side, in case the app ends because of it.
 */
class DiagnosticsChannel : MethodChannel.MethodCallHandler {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val work: () -> Any? = when (call.method) {
            "lastCrash" -> AppCrashReporter::lastReport
            "device" -> AppCrashReporter::device
            "runtimeError" -> {
                {
                    AppCrashReporter.recordRuntimeError(
                        call.argument<String>("error").orEmpty(),
                        call.argument<String>("stack").orEmpty(),
                        call.argument<String>("logs").orEmpty(),
                    )
                    null
                }
            }
            else -> return result.notImplemented()
        }
        worker.execute {
            val answer = runCatching(work)
            main.post {
                answer.fold(result::success) { result.error("failed", it.message, null) }
            }
        }
    }
}
