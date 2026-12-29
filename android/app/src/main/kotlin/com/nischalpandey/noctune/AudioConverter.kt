package com.nischalpandey.noctune

import android.content.Context
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import androidx.media3.decoder.ffmpeg.FfmpegPcmReader
import com.nischalpandey.noctune.analysis.Cancelled
import com.nischalpandey.noctune.convert.FlacEncoder
import com.nischalpandey.noctune.convert.HalfRate
import java.io.File
import java.io.IOException
import java.nio.ByteOrder

/** Writes a song's audio to a new file in another format. The song itself is only read. */
object AudioConverter {
    /** Takes a song's samples as they are decoded. */
    private interface Target {
        fun push(samples: FloatArray, frames: Int)
        fun finish()
        fun release()
    }

    fun convert(
        context: Context,
        uri: Uri,
        to: File,
        format: String,
        bitrate: Int,
        stop: Cancelled,
    ) {
        var target: Target? = null
        try {
            val whole = FfmpegPcmReader.read(context, uri, object : FfmpegPcmReader.Sink {
                override fun onStart(info: FfmpegPcmReader.Info) {
                    target = if (format == "flac") flac(to, info) else Aac(to, info, bitrate)
                }

                override fun onSamples(samples: FloatArray, frames: Int) =
                    target!!.push(samples, frames)

                override fun isCancelled() = stop.get()
            })
            stop.check()
            if (!whole) throw IOException("The song could not be read to its end.")
            (target ?: throw IOException("no audio was decoded")).finish()
        } catch (e: Throwable) {
            to.delete()
            throw e
        } finally {
            target?.release()
        }
    }

    private fun flac(to: File, info: FfmpegPcmReader.Info) = object : Target {
        val encoder =
            FlacEncoder(to, info.sampleRate, info.channels, if (info.bits > 16) 24 else 16)

        override fun push(samples: FloatArray, frames: Int) = encoder.push(samples, frames)
        override fun finish() = encoder.close()
        override fun release() = encoder.close()
    }

    private class Aac(to: File, info: FfmpegPcmReader.Info, bitrate: Int) : Target {
        private val channels = info.channels

        /** The phone's encoder takes no more than 48 kHz. */
        private val step = (info.sampleRate + 47999) / 48000
        private val rate = info.sampleRate / step
        private val lower = if (step > 1) HalfRate(channels, step) else null
        private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        private val muxer = MediaMuxer(to.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        private val about = MediaCodec.BufferInfo()
        private var track = -1
        private var sent = 0L

        init {
            val format = MediaFormat.createAudioFormat(
                MediaFormat.MIMETYPE_AUDIO_AAC, rate, channels,
            )
            format.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            format.setInteger(
                MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC,
            )
            format.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 1 shl 16)
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
        }

        override fun push(samples: FloatArray, frames: Int) {
            if (lower == null) return encode(samples, frames)
            val count = lower.push(samples, frames)
            encode(lower.out(), count)
        }

        private fun encode(samples: FloatArray, frames: Int) {
            var at = 0
            while (at < frames) {
                val index = codec.dequeueInputBuffer(10_000)
                if (index >= 0) {
                    val buffer = codec.getInputBuffer(index)!!.order(ByteOrder.nativeOrder())
                    val count = minOf(frames - at, buffer.capacity() / (2 * channels))
                    for (i in at * channels until (at + count) * channels) {
                        val value = Math.round(samples[i] * 32768f).coerceIn(-32768, 32767)
                        buffer.putShort(value.toShort())
                    }
                    codec.queueInputBuffer(index, 0, 2 * count * channels, time(), 0)
                    sent += count
                    at += count
                }
                drain(0)
            }
        }

        private fun time() = sent * 1_000_000 / rate

        /** Moves what is ready to the file. True once the encoder has nothing more. */
        private fun drain(waitUs: Long): Boolean {
            while (true) {
                val index = codec.dequeueOutputBuffer(about, waitUs)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    track = muxer.addTrack(codec.outputFormat)
                    muxer.start()
                } else if (index >= 0) {
                    val config = about.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                    if (about.size > 0 && !config) {
                        muxer.writeSampleData(track, codec.getOutputBuffer(index)!!, about)
                    }
                    codec.releaseOutputBuffer(index, false)
                    if (about.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return true
                } else {
                    return false
                }
            }
        }

        override fun finish() {
            if (lower != null) push(FloatArray(lower.tail() * channels), lower.tail())
            var ended = false
            var idle = 0
            while (true) {
                if (!ended) {
                    val index = codec.dequeueInputBuffer(10_000)
                    if (index >= 0) {
                        val flag = MediaCodec.BUFFER_FLAG_END_OF_STREAM
                        codec.queueInputBuffer(index, 0, 0, time(), flag)
                        ended = true
                    }
                }
                if (drain(10_000)) break
                if (++idle > 1000) throw IOException("The encoder stopped answering.")
            }
            muxer.stop()
        }

        override fun release() {
            codec.release()
            try {
                muxer.release()
            } catch (_: IllegalStateException) {
                // It never got anything to write.
            }
        }
    }
}
