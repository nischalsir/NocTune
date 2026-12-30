package com.nischalpandey.noctune

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.nischalpandey.noctune.widget.NoticeBridge
import com.nischalpandey.noctune.widget.PlayerWidgetBridge
import com.nischalpandey.noctune.widget.PlayerWidgetConfigurationActivity
import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

// AudioServiceActivity shares one Flutter engine with the playback service, so
// audio keeps running when this activity is destroyed.
class NocTuneActivity : AudioServiceActivity() {
    private var deleteAudio: DeleteAudioChannel? = null
    private var editAudio: EditAudioChannel? = null
    private var backupFolder: BackupFolderChannel? = null
    private var artworkFolder: ArtworkFolderChannel? = null
    private var opening: MethodChannel? = null
    internal var appIconChannel: MethodChannel? = null
    private val displayRefresh = FlutterDisplayRefresh(this)
    private val frameBoost = FrameBoostSignal(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        // The app may still run for the music, without this activity.
        val runs = FlutterEngineCache.getInstance()
            .contains(AudioServicePlugin.getFlutterEngineId())
        super.onCreate(savedInstanceState)
        handOverOpening(runs) { opening?.invokeMethod("shown", null) }
        // Once the app shows: the launcher entries are rarely out of order.
        window.decorView.postDelayed({ if (!isDestroyed) repairAppIcon() }, 3000)
        PlayerWidgetBridge.handleIntent(intent)
        NoticeBridge.handleIntent(intent)
        SessionGrantBridge.handle(intent)
    }

    override fun onStart() {
        super.onStart()
        // Again on each return: the screen's resolution may have changed meanwhile.
        preferFastestRefreshRate()
        flutterEngine?.let(displayRefresh::start)
        flutterEngine?.let(frameBoost::start)
    }

    override fun onStop() {
        displayRefresh.stop()
        frameBoost.stop()
        super.onStop()
        applyAppIconAfterLeaving()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        PlayerWidgetBridge.handleIntent(intent)
        NoticeBridge.handleIntent(intent)
        SessionGrantBridge.handle(intent)
    }

    // Phones with 90 or 120 Hz screens may otherwise run the app at 60. Ask
    // for the fastest mode the screen has at its current resolution.
    private fun preferFastestRefreshRate() {
        runCatching {
            val screen = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            } ?: return
            val current = screen.mode
            val fastest = screen.supportedModes
                .filter {
                    it.physicalWidth == current.physicalWidth &&
                        it.physicalHeight == current.physicalHeight
                }
                .maxByOrNull { it.refreshRate } ?: return
            window.attributes = window.attributes.apply {
                preferredDisplayModeId = fastest.modeId
            }
        }
    }

    // Without its status bar the app also takes the strip beside the camera,
    // which would otherwise be left black.
    private fun hideStatusBar(hidden: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = if (hidden) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT
                }
            }
        }
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        bars.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (hidden) {
            bars.hide(WindowInsetsCompat.Type.statusBars())
        } else {
            bars.show(WindowInsetsCompat.Type.statusBars())
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        opening = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noctune/opening")
        registerAppIconChannel(flutterEngine.dartExecutor.binaryMessenger)
        EngineChannels.attach(applicationContext, flutterEngine)
        LockPlayer.window = WeakReference(this)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "noctune/microphone")
            .setStreamHandler(MicrophoneChannel())
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "noctune/session_grant")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    SessionGrantBridge.attach { uri -> events?.success(uri) }
                }

                override fun onCancel(arguments: Any?) {
                    SessionGrantBridge.detach()
                }
            })
        val systemVolume = SystemVolumeChannel(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noctune/system_volume")
            .setMethodCallHandler(systemVolume)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noctune/screen")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "keepOn" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                        result.success(null)
                    }
                    "hideStatusBar" -> {
                        hideStatusBar(call.arguments == true)
                        result.success(null)
                    }
                    "setUpWidget" -> {
                        PlayerWidgetConfigurationActivity.openFromSettings(this, downloads = call.arguments == true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        backupFolder = BackupFolderChannel(this).also {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noctune/backup_folder")
                .setMethodCallHandler(it)
        }
        artworkFolder = ArtworkFolderChannel(this).also {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noctune/artwork_folder")
                .setMethodCallHandler(it)
        }
        editAudio = EditAudioChannel(this).also {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noctune/edit_audio")
                .setMethodCallHandler(it)
        }
        deleteAudio = DeleteAudioChannel(this).also {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "noctune/delete_audio")
                .setMethodCallHandler(it)
        }
    }

    // Android's answer to "allow NocTune to delete or change this file?", or the folder chosen.
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (deleteAudio?.onActivityResult(requestCode, resultCode) == true) return
        if (editAudio?.onActivityResult(requestCode, resultCode) == true) return
        if (backupFolder?.onActivityResult(requestCode, resultCode, data) == true) return
        if (artworkFolder?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }
}

/** Forwards `noctune://session-grant?...` deep links to Flutter. */
private object SessionGrantBridge {
    private var sink: ((String) -> Unit)? = null
    private var pendingUri: String? = null

    fun attach(callback: (String) -> Unit) {
        sink = callback
        val pending = pendingUri
        if (pending != null) {
            pendingUri = null
            callback(pending)
        }
    }

    fun detach() {
        sink = null
    }

    fun handle(intent: Intent?) {
        val uri = intent?.data ?: return
        if (uri.scheme == "noctune" && uri.host == "session-grant") {
            val raw = uri.toString()
            val callback = sink
            if (callback != null) {
                callback(raw)
            } else {
                pendingUri = raw
            }
        }
    }
}
