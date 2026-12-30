package com.nischalpandey.noctune

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.media.MediaRouter2
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import kotlin.math.roundToInt

/** Sets the media volume for the player's volume row, and opens the system's output picker. */
class SystemVolumeChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val context: Context = activity.applicationContext
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "set" -> {
                val value = (call.arguments as? Double ?: 0.0).coerceIn(0.0, 1.0)
                // Refused while Do Not Disturb holds the volume.
                runCatching {
                    val level = (value * audio.getStreamMaxVolume(STREAM)).roundToInt()
                    audio.setStreamVolume(STREAM, level, 0)
                }
                result.success(null)
            }
            "showOutputPicker" -> {
                runCatching { showOutputPicker() }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // Apps can open the system's own picker from Android 14 on; before that
    // the Bluetooth settings are the closest there is.
    private fun showOutputPicker() {
        val shown = Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            runCatching { MediaRouter2.getInstance(activity).showSystemOutputSwitcher() }
                .getOrDefault(false)
        if (!shown) activity.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
    }
}

private const val STREAM = AudioManager.STREAM_MUSIC

/**
 * Tells how loud the media volume is, now and whenever it changes. The engine outlives the
 * activity, and so does what listens in it: this is attached to each engine once.
 */
class SystemVolumeEvents private constructor(private val context: Context) :
    EventChannel.StreamHandler {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var receiver: BroadcastReceiver? = null

    private val volume: Double
        get() = audio.getStreamVolume(STREAM).toDouble() /
            audio.getStreamMaxVolume(STREAM).coerceAtLeast(1)

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        events.success(volume)
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) = events.success(volume)
        }
        this.receiver = receiver
        val filter = IntentFilter(VOLUME_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(receiver, filter)
        }
    }

    override fun onCancel(arguments: Any?) = stop()

    private fun stop() {
        receiver?.let { context.unregisterReceiver(it) }
        receiver = null
    }

    companion object {
        private const val VOLUME_CHANGED = "android.media.VOLUME_CHANGED_ACTION"
        private var engine = WeakReference<FlutterEngine>(null)

        fun attach(context: Context, to: FlutterEngine) {
            if (engine.get() === to) return
            engine = WeakReference(to)
            EventChannel(to.dartExecutor.binaryMessenger, "noctune/system_volume/changes")
                .setStreamHandler(SystemVolumeEvents(context))
        }
    }
}
