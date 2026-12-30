package com.nischalpandey.noctune

import android.content.Context
import android.net.Uri
import android.os.BatteryManager
import android.os.Handler
import android.os.Looper
import android.os.Process
import androidx.media3.decoder.ffmpeg.FfmpegPcmReader
import androidx.media3.decoder.ffmpeg.GainTagReader
import com.nischalpandey.noctune.analysis.AudioMeasures
import com.nischalpandey.noctune.analysis.Cancelled
import com.nischalpandey.noctune.analysis.HiResInspector
import com.nischalpandey.noctune.analysis.MonoWindow
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.abs

/**
 * Reads a whole song in the background for the audio info sheet: "measure" gives its levels and
 * spectrogram, "loudness" only its loudness, "inspect" checks a lossless file, "gainTags" reads its
 * ReplayGain tags. "window" decodes a few seconds, as 16-bit mono, for finding the beat. Playback is
 * not involved. "convert" writes the song to a new file in another format. "charging" says whether
 * the phone charges. "cancel" ends the request with that id.
 */
class AudioAnalysisChannel(private val context: Context) : MethodChannel.MethodCallHandler {
    private val worker = Executors.newSingleThreadExecutor()

    /** For tags, which the player waits for: they don't queue behind a whole song. */
    private val reader = Executors.newSingleThreadExecutor()

    /** For the beat of the song that is next, which can't wait for a whole song either. */
    private val beats = Executors.newSingleThreadExecutor()

    /** For the vibrations of the song that is on, a whole song that can't wait either. */
    private val haptics = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val wanted = ConcurrentHashMap.newKeySet<Int>()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Int>("id") ?: 0
        val source = call.argument<String>("uri")
        when (call.method) {
            "measure" -> run(id, result) { measure(uriOf(source!!), it) }
            "inspect" -> {
                val seconds = (call.argument<Number>("durationMs")?.toLong() ?: 0) / 1000.0
                run(id, result) { inspect(uriOf(source!!), seconds, it) }
            }
            "loudness" -> run(id, result) { loudness(uriOf(source!!), it) }
            "gainTags" -> run(id, result, reader) { GainTagReader.read(context, uriOf(source!!)) }
            "window" -> {
                val start = call.argument<Number>("offsetMs")!!.toLong()
                val seconds = call.argument<Number>("seconds")!!.toDouble()
                val rate = call.argument<Int>("rate")!!
                val on = if (call.argument<Boolean>("whole") == true) haptics else beats
                run(id, result, on) { window(uriOf(source!!), start, seconds, rate, it) }
            }
            "convert" -> {
                val to = File(call.argument<String>("to")!!)
                val format = call.argument<String>("format")!!
                val bitrate = call.argument<Int>("bitrate")!!
                val bits = call.argument<Int>("maxBits") ?: 0
                val rate = call.argument<Int>("maxRate") ?: 0
                val dither = call.argument<String>("dither") ?: "none"
                run(id, result) {
                    AudioConverter.convert(
                        context, uriOf(source!!), to, format, bitrate, bits, rate, dither, it,
                    )
                    mapOf("done" to true)
                }
            }
            "charging" -> result.success(
                context.getSystemService(BatteryManager::class.java).isCharging,
            )
            "cancel" -> {
                wanted.remove(id)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun uriOf(source: String): Uri =
        if (source.startsWith("/")) Uri.fromFile(File(source)) else Uri.parse(source)

    private fun run(
        id: Int,
        result: MethodChannel.Result,
        on: ExecutorService = worker,
        work: (Cancelled) -> Any,
    ) {
        wanted.add(id)
        on.execute {
            Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
            val stop = Cancelled { id !in wanted }
            val answer: MethodChannel.Result.() -> Unit = try {
                stop.check()
                val found = work(stop)
                stop.check();
                { success(found) }
            } catch (e: Cancelled.Stop) {
                { error("cancelled", null, null) }
            } catch (e: FfmpegPcmReader.UnsupportedException) {
                { error("unsupported", e.message, null) }
            } catch (e: Throwable) {
                // Out of memory included: a file too large to analyse must not end the app.
                { error("failed", e.message ?: e.javaClass.simpleName, null) }
            }
            wanted.remove(id)
            main.post { result.answer() }
        }
    }

    private class Reader(val stop: Cancelled, val start: (FfmpegPcmReader.Info) -> Unit) :
        FfmpegPcmReader.Sink {
        var info: FfmpegPcmReader.Info? = null
        lateinit var push: (FloatArray, Int) -> Unit

        override fun onStart(info: FfmpegPcmReader.Info) {
            this.info = info
            start(info)
        }

        override fun onSamples(samples: FloatArray, frames: Int) = push(samples, frames)

        override fun isCancelled() = stop.get()
    }

    private fun measure(uri: Uri, stop: Cancelled): Map<String, Any?> {
        var measures: AudioMeasures? = null
        val reader = Reader(stop) { measures = AudioMeasures(it.sampleRate, it.channels) }
        reader.push = { samples, frames -> measures!!.push(samples, frames) }
        FfmpegPcmReader.read(context, uri, reader)
        stop.check()
        val info = reader.info ?: error("no audio was decoded")
        return measures!!.finish() + mapOf(
            "mime" to info.mime,
            "sampleRate" to info.sampleRate,
            "channels" to info.channels,
            "bits" to info.bits,
        )
    }

    private fun loudness(uri: Uri, stop: Cancelled): Map<String, Any?> {
        var loudness: AudioMeasures.Loudness? = null
        var channels = 0
        var peak = 0f
        val reader = Reader(stop) {
            channels = it.channels
            loudness = AudioMeasures.Loudness(it.sampleRate, it.channels)
        }
        reader.push = { samples, frames ->
            loudness!!.push(samples, frames)
            for (i in 0 until frames * channels) peak = maxOf(peak, abs(samples[i]))
        }
        val whole = FfmpegPcmReader.read(context, uri, reader)
        stop.check()
        return mapOf(
            "lufs" to loudness?.integrated(),
            "peak" to peak.toDouble(),
            "blocks" to loudness?.blocks(),
            "whole" to whole,
        )
    }

    private fun window(
        uri: Uri,
        startMs: Long,
        seconds: Double,
        rate: Int,
        stop: Cancelled,
    ): ByteArray {
        var window: MonoWindow? = null
        // Full is done: the rest of the song isn't needed.
        val reader = Reader(Cancelled { stop.get() || window?.isFull == true }) {
            window = MonoWindow(it.sampleRate, it.channels, rate, seconds)
        }
        reader.push = { samples, frames -> window!!.push(samples, frames) }
        FfmpegPcmReader.read(context, uri, startMs * 1000, reader)
        stop.check()
        return window?.finish() ?: error("no audio was decoded")
    }

    private fun inspect(uri: Uri, seconds: Double, stop: Cancelled): Map<String, Any?> {
        var inspector: HiResInspector? = null
        val reader = Reader(stop) {
            if (it.mime !in LOSSLESS) throw FfmpegPcmReader.UnsupportedException(it.mime)
            val expected = if (it.frames > 0) it.frames else (seconds * it.sampleRate).toLong()
            inspector = HiResInspector(
                it.sampleRate, it.channels, it.bits, expected, it.frames > 0, it.md5,
            )
        }
        reader.push = { samples, frames -> inspector!!.push(samples, frames) }
        val whole = FfmpegPcmReader.read(context, uri, reader)
        stop.check()
        return inspector?.finish(!whole, stop) ?: error("no audio was decoded")
    }

    private companion object {
        val LOSSLESS = setOf("audio/flac", "audio/alac", "audio/raw")
    }
}
