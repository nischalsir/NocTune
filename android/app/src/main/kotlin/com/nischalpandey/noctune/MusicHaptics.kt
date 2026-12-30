// From Mornye (android/app/src/main/kotlin/com/zarz/mornye/MusicHapticsPlugin.kt),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// only the imports, and how it is attached.

package com.nischalpandey.noctune

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Renders one pulse at a time; Dart owns timing against playback. */
class MusicHaptics(context: Context) : MethodChannel.MethodCallHandler {
    private var vibrator: Vibrator? = null
    private var hasVibrator = false
    private var hasAmplitudeControl = false
    private var supportsThud = false
    private var supportsClick = false
    private var mediaVibrationAttrs: VibrationAttributes? = null
    private var touchVibrationAttrs: VibrationAttributes? = null
    private var mediaAudioAttrs: AudioAttributes? = null
    private var touchAudioAttrs: AudioAttributes? = null

    init {
        val deviceVibrator = if (Build.VERSION.SDK_INT >= 31) {
            context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
        vibrator = deviceVibrator
        if (deviceVibrator != null && Build.VERSION.SDK_INT >= 26) {
            hasVibrator = deviceVibrator.hasVibrator()
            hasAmplitudeControl = deviceVibrator.hasAmplitudeControl()
            if (Build.VERSION.SDK_INT >= 31) {
                supportsThud = deviceVibrator.areAllPrimitivesSupported(
                    VibrationEffect.Composition.PRIMITIVE_THUD,
                )
                supportsClick = deviceVibrator.areAllPrimitivesSupported(
                    VibrationEffect.Composition.PRIMITIVE_CLICK,
                )
            }
            if (Build.VERSION.SDK_INT >= 33) {
                mediaVibrationAttrs =
                    VibrationAttributes.createForUsage(VibrationAttributes.USAGE_MEDIA)
                touchVibrationAttrs =
                    VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH)
            } else {
                mediaAudioAttrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
                touchAudioAttrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "pulse") return result.notImplemented()
        runCatching {
            pulse(
                (call.argument<Double>("intensity") ?: 0.0).coerceIn(0.0, 1.0),
                (call.argument<Double>("sharpness") ?: 0.0).coerceIn(0.0, 1.0),
                touch = call.argument<String>("usage") == "touch",
            )
        }
        result.success(null)
    }

    /**
     * Music pulses answer to media vibration. [touch] pulses are UI feedback
     * (a swipe's ticks) and answer to the touch feedback setting instead.
     */
    private fun pulse(intensity: Double, sharpness: Double, touch: Boolean) {
        val vibrator = vibrator ?: return
        if (Build.VERSION.SDK_INT < 26 || !hasVibrator || intensity <= 0) return
        // Without tuned primitives the motor is often an eccentric mass that
        // needs tens of milliseconds to spin up, and stays still at low
        // amplitudes. Shorter or weaker one-shots are not felt at all.
        val effect = composed(intensity, sharpness)
            ?: if (hasAmplitudeControl) {
                // Bass hits are longer and softer; bright hits short and crisp.
                VibrationEffect.createOneShot(
                    (20 + 20 * (1 - sharpness)).toLong(),
                    (MIN_AMPLITUDE + (255 - MIN_AMPLITUDE) * intensity).toInt()
                        .coerceIn(MIN_AMPLITUDE, 255),
                )
            } else if (intensity >= 0.35) {
                // On/off motors cannot vary strength; accents last longer.
                VibrationEffect.createOneShot(
                    (25 + 25 * intensity).toLong(),
                    VibrationEffect.DEFAULT_AMPLITUDE,
                )
            } else {
                return
            }
        // Media usage honours the system's separate media vibration switch;
        // touch usage honours the touch feedback switch.
        if (Build.VERSION.SDK_INT >= 33) {
            val attrs = if (touch) touchVibrationAttrs else mediaVibrationAttrs
            if (attrs != null) {
                vibrator.vibrate(effect, attrs)
            }
        } else {
            val attrs = if (touch) touchAudioAttrs else mediaAudioAttrs
            if (attrs != null) {
                @Suppress("DEPRECATION")
                vibrator.vibrate(effect, attrs)
            }
        }
    }

    /** Device-tuned primitives feel cleaner than raw motor amplitudes. */
    private fun composed(intensity: Double, sharpness: Double): VibrationEffect? {
        if (Build.VERSION.SDK_INT < 31) return null
        val primitive = if (sharpness < 0.5) {
            if (!supportsThud) return null
            VibrationEffect.Composition.PRIMITIVE_THUD
        } else {
            if (!supportsClick) return null
            VibrationEffect.Composition.PRIMITIVE_CLICK
        }
        return VibrationEffect.startComposition()
            .addPrimitive(primitive, intensity.toFloat())
            .compose()
    }

    private companion object {
        /** The lowest amplitude that reliably moves an eccentric mass motor. */
        const val MIN_AMPLITUDE = 70
    }
}
