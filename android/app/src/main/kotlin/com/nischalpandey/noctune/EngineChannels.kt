package com.nischalpandey.noctune

import android.app.Application
import android.content.Context
import com.nischalpandey.noctune.widget.OutsideNotices
import com.nischalpandey.noctune.widget.PlayerWidgetBridge
import com.ryanheise.audioservice.AudioServicePlugin
import com.ryanheise.just_audio.JustAudioPlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.function.Consumer

/**
 * The parts of the app's Android side that need no activity. They belong to
 * the engine, which headphones, a car or a widget may start for the music
 * alone, with no page of the app open.
 */
object EngineChannels {
    private var engine = WeakReference<FlutterEngine>(null)

    fun attach(context: Context, engine: FlutterEngine) {
        if (this.engine.get() === engine) return
        this.engine = WeakReference(engine)
        val app = context.applicationContext
        val messenger = engine.dartExecutor.binaryMessenger
        PlayerWidgetBridge.attach(app, engine)
        OutsideNotices.attach(app, engine)
        UpdateChannel.attach(app, engine)
        LockPlayer.attach(app, engine)
        MethodChannel(messenger, "noctune/media_store")
            .setMethodCallHandler(MediaStoreChannel(app))
        MethodChannel(messenger, "noctune/artwork")
            .setMethodCallHandler(ArtworkChannel())
        MethodChannel(messenger, "noctune/audio_capabilities")
            .setMethodCallHandler(AudioCapabilitiesChannel())
        MethodChannel(messenger, "noctune/audio_output")
            .setMethodCallHandler(AudioOutputChannel())
        MethodChannel(messenger, "noctune/audio_route")
            .setMethodCallHandler(AudioRouteChannel(app))
        MethodChannel(messenger, "noctune/audio_analysis")
            .setMethodCallHandler(AudioAnalysisChannel(app))
        MethodChannel(messenger, "noctune/device_profile")
            .setMethodCallHandler(DeviceProfileChannel(app))
        MethodChannel(messenger, "noctune/extensions")
            .setMethodCallHandler(ExtensionChannel(app))
        MethodChannel(messenger, "noctune/diagnostics")
            .setMethodCallHandler(DiagnosticsChannel())
        SystemVolumeEvents.attach(app, engine)
        SpatialAudioEvents.attach(app, engine)
        LockScreenEvents(app, messenger)
        ScreenSurfaceEvents(engine)
        MethodChannel(messenger, "noctune/haptics")
            .setMethodCallHandler(MusicHaptics(app))
    }
}

/**
 * Gives the engine its channels the moment it is made, whoever makes it. The
 * playback service makes one by itself when music is asked for while the app
 * is closed.
 */
class NocTuneApp : Application() {
    override fun onCreate() {
        super.onCreate()
        AppCrashReporter.initialize(this)
        JustAudioPlugin.onEngine = Consumer { engine ->
            // The lock screen's page has an engine of its own, made while the
            // app's is there.
            val runs = FlutterEngineCache.getInstance()
                .contains(AudioServicePlugin.getFlutterEngineId())
            if (!runs) EngineChannels.attach(this, engine)
        }
    }
}
