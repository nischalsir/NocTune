// From Mornye (android/app/src/main/kotlin/com/zarz/mornye/SpatialAudioEvents.kt and AudioRouteInfo.kt),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// it is attached to the engine and holds what it reads.

package com.nischalpandey.noctune

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.Spatializer
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.annotation.RequiresApi
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import java.lang.ref.WeakReference

/**
 * `noctune/spatial_audio`: the spatializer facts of
 * [spatializer] on listen, then again whenever the
 * spatializer's state or head tracker changes (Android 12L and 13 listeners)
 * or an output device comes or goes. Read-only; main thread only.
 */
internal class SpatialAudioEvents private constructor(context: Context) : EventChannel.StreamHandler {
    private val appContext = context.applicationContext
    private val manager = appContext.getSystemService(AudioManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var listeners: Any? = null

    private val emitNow = Runnable { emit() }

    private val devices = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>?) = routeChanged()
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>?) = routeChanged()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        if (Build.VERSION.SDK_INT >= 32 && listeners == null) {
            listeners = SpatializerListeners(manager.spatializer, appContext) { emit() }
        }
        // It also reports the devices already present, a harmless re-read.
        manager.registerAudioDeviceCallback(devices, main)
        emit()
    }

    override fun onCancel(arguments: Any?) {
        manager.unregisterAudioDeviceCallback(devices)
        if (Build.VERSION.SDK_INT >= 32) (listeners as? SpatializerListeners)?.remove()
        listeners = null
        main.removeCallbacks(emitNow)
        sink = null
    }

    /** The spatializer may follow a new route a moment later; read twice. */
    private fun routeChanged() {
        emit()
        main.removeCallbacks(emitNow)
        main.postDelayed(emitNow, ROUTE_SETTLE_MS)
    }

    private fun emit() {
        val events = sink ?: return
        val spatializer = runCatching { spatializer(manager) }.getOrNull()
        events.success(spatializer)
    }

    @RequiresApi(32)
    private class SpatializerListeners(
        private val spatializer: Spatializer,
        context: Context,
        changed: () -> Unit,
    ) {
        private val state = object : Spatializer.OnSpatializerStateChangedListener {
            override fun onSpatializerEnabledChanged(spatializer: Spatializer, enabled: Boolean) = changed()
            override fun onSpatializerAvailableChanged(spatializer: Spatializer, available: Boolean) = changed()
        }
        private val headTracker: Any? = if (Build.VERSION.SDK_INT >= 33) {
            Spatializer.OnHeadTrackerAvailableListener { _, _ -> changed() }
        } else {
            null
        }

        init {
            val executor = context.mainExecutor
            spatializer.addOnSpatializerStateChangedListener(executor, state)
            if (Build.VERSION.SDK_INT >= 33) {
                spatializer.addOnHeadTrackerAvailableListener(
                    executor,
                    headTracker as Spatializer.OnHeadTrackerAvailableListener,
                )
            }
        }

        fun remove() {
            spatializer.removeOnSpatializerStateChangedListener(state)
            if (Build.VERSION.SDK_INT >= 33) {
                spatializer.removeOnHeadTrackerAvailableListener(
                    headTracker as Spatializer.OnHeadTrackerAvailableListener,
                )
            }
        }
    }

    companion object {
        private const val ROUTE_SETTLE_MS = 750L
        private var engine = WeakReference<FlutterEngine>(null)

        /** Once for each engine, which outlives the activity. */
        fun attach(context: Context, to: FlutterEngine) {
            if (engine.get() === to) return
            engine = WeakReference(to)
            EventChannel(to.dartExecutor.binaryMessenger, "noctune/spatial_audio")
                .setStreamHandler(SpatialAudioEvents(context))
        }

        private fun spatializer(manager: AudioManager): Map<String, Any?>? {
            if (Build.VERSION.SDK_INT < 32) return null
            val spatializer = manager.spatializer
            return mapOf(
                "available" to spatializer.isAvailable,
                "enabled" to spatializer.isEnabled,
                "headTracking" to (Build.VERSION.SDK_INT >= 33 && spatializer.isHeadTrackerAvailable),
                "stereo" to canSpatialize(spatializer, AudioFormat.CHANNEL_OUT_STEREO),
                "multichannel" to canSpatialize(spatializer, AudioFormat.CHANNEL_OUT_5POINT1),
            )
        }

        /** Independent of the system switch; it follows the routed device. */
        @RequiresApi(32)
        private fun canSpatialize(spatializer: Spatializer, channelMask: Int): Boolean = runCatching {
            val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .setSpatializationBehavior(AudioAttributes.SPATIALIZATION_BEHAVIOR_AUTO)
                .build()
            val format = AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(48_000)
                .setChannelMask(channelMask)
                .build()
            spatializer.canBeSpatialized(attributes, format)
        }.getOrDefault(false)
    }
}
