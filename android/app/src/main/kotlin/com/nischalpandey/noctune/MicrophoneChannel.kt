package com.nischalpandey.noctune

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * The microphone as a stream of 16 kHz mono 16-bit sound, open only while somebody listens to it.
 * Used to recognize a song; nothing is written to storage. The permission is asked for in Dart.
 */
class MicrophoneChannel : EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())

    @Volatile private var session: Thread? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        val thread = Thread { record(events) }
        session = thread
        thread.start()
    }

    override fun onCancel(arguments: Any?) {
        session = null
    }

    @SuppressLint("MissingPermission")
    private fun record(events: EventChannel.EventSink) {
        val self = Thread.currentThread()
        fun send(event: () -> Unit) = main.post { if (session === self) event() }

        var recorder: AudioRecord? = null
        try {
            val least = AudioRecord.getMinBufferSize(RATE, CHANNEL, ENCODING)
            check(least > 0) { "No microphone takes this format" }
            recorder = AudioRecord(MediaRecorder.AudioSource.MIC, RATE, CHANNEL, ENCODING, maxOf(least, CHUNK * 4))
            check(recorder.state == AudioRecord.STATE_INITIALIZED) { "The microphone did not open" }
            recorder.startRecording()
            check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING) { "The microphone is in use" }
            val buffer = ByteArray(CHUNK)
            while (session === self) {
                val count = recorder.read(buffer, 0, buffer.size)
                check(count >= 0) { "The microphone stopped ($count)" }
                if (count > 0) {
                    val chunk = buffer.copyOf(count)
                    send { events.success(chunk) }
                }
            }
        } catch (error: Exception) {
            send { events.error("microphone", error.message, null) }
        } finally {
            runCatching { recorder?.stop() }
            recorder?.release()
        }
    }

    private companion object {
        const val RATE = 16000
        const val CHANNEL = AudioFormat.CHANNEL_IN_MONO
        const val ENCODING = AudioFormat.ENCODING_PCM_16BIT

        /** A tenth of a second. */
        const val CHUNK = RATE * 2 / 10
    }
}
