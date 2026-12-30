package com.nischalpandey.noctune

import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.flutter.plugin.common.EventChannel

/**
 * Tells Dart whether what it draws reaches the screen. The app is resumed a
 * little before its window has a surface again, and a picture made in between
 * (`toImageSync`) ends the app where Flutter draws with OpenGL.
 */
class ScreenSurfaceEvents(private val engine: FlutterEngine) :
    EventChannel.StreamHandler, FlutterUiDisplayListener {
    private var sink: EventChannel.EventSink? = null

    init {
        EventChannel(engine.dartExecutor.binaryMessenger, "noctune/screen_surface")
            .setStreamHandler(this)
        engine.renderer.addIsDisplayingFlutterUiListener(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        events?.success(engine.renderer.isDisplayingFlutterUi)
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onFlutterUiDisplayed() {
        sink?.success(true)
    }

    override fun onFlutterUiNoLongerDisplayed() {
        sink?.success(false)
    }
}
