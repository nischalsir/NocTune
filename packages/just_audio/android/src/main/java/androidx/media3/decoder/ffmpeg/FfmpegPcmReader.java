package androidx.media3.decoder.ffmpeg;

import android.content.Context;
import android.media.MediaFormat;
import android.net.Uri;
import androidx.media3.common.C;
import androidx.media3.common.Format;
import androidx.media3.common.MimeTypes;
import androidx.media3.common.util.MediaFormatUtil;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.decoder.DecoderInputBuffer;
import androidx.media3.decoder.SimpleDecoderOutputBuffer;
import androidx.media3.exoplayer.MediaExtractorCompat;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Arrays;

/**
 * NocTune: decodes a whole file to samples, without playing it, with the decoder the player uses.
 * Lossless audio of up to 24 bits comes out exactly as stored.
 */
@UnstableApi
public final class FfmpegPcmReader {
  /** What the file says about its audio. */
  public static final class Info {
    public String mime;
    public int sampleRate;
    public int channels;

    /** Bits per sample of lossless audio; 0 for floating point and for lossy codecs. */
    public int bits;

    /** The exact number of samples of each channel, or 0 where the format does not store it. */
    public long frames;

    /** The checksum a FLAC file stores of its audio, or null. */
    public byte[] md5;
  }

  public interface Sink {
    /** Called once, before any samples. */
    void onStart(Info info);

    /** Takes interleaved samples between -1 and 1. */
    void onSamples(float[] samples, int frames);

    boolean isCancelled();
  }

  /** The file holds no audio this build can decode. */
  public static final class UnsupportedException extends IOException {
    public UnsupportedException(String mime) {
      super(mime);
    }
  }

  private FfmpegPcmReader() {}

  /**
   * Reads the first audio track of {@code uri} into {@code sink}. Returns false when decoding
   * broke off before the end.
   */
  public static boolean read(Context context, Uri uri, Sink sink) throws IOException {
    return read(context, uri, 0, sink);
  }

  /** The same from {@code startUs} on. */
  public static boolean read(Context context, Uri uri, long startUs, Sink sink)
      throws IOException {
    MediaExtractorCompat extractor = new MediaExtractorCompat(context);
    try {
      extractor.setDataSource(uri, 0);
      for (int track = 0; track < extractor.getTrackCount(); track++) {
        MediaFormat found = extractor.getTrackFormat(track);
        Format format = MediaFormatUtil.createFormatFromMediaFormat(found);
        if (!MimeTypes.isAudio(format.sampleMimeType)) continue;
        extractor.selectTrack(track);
        if (startUs > 0) {
          extractor.seekTo(startUs, MediaExtractorCompat.SEEK_TO_PREVIOUS_SYNC);
          sink = new From(sink, startUs - extractor.getSampleTime());
        }
        return MimeTypes.AUDIO_RAW.equals(format.sampleMimeType)
            ? readPcm(extractor, format, sink)
            : decode(extractor, format, sink);
      }
      throw new UnsupportedException("no audio");
    } finally {
      extractor.release();
    }
  }

  /** Leaves out what comes before the moment asked for. */
  private static final class From implements Sink {
    private final Sink sink;
    private final long skipUs;
    private int channels;
    private long skip;

    From(Sink sink, long skipUs) {
      this.sink = sink;
      this.skipUs = Math.max(0, skipUs);
    }

    @Override
    public void onStart(Info info) {
      channels = info.channels;
      skip = Math.round(skipUs * (double) info.sampleRate / 1000000);
      sink.onStart(info);
    }

    @Override
    public void onSamples(float[] samples, int frames) {
      int gone = (int) Math.min(skip, frames);
      skip -= gone;
      if (gone == frames) return;
      sink.onSamples(
          gone == 0 ? samples : Arrays.copyOfRange(samples, gone * channels, frames * channels),
          frames - gone);
    }

    @Override
    public boolean isCancelled() {
      return sink.isCancelled();
    }
  }

  private static Info describe(Format format) {
    Info info = new Info();
    info.mime = format.sampleMimeType;
    info.sampleRate = format.sampleRate;
    info.channels = format.channelCount;
    byte[] data =
        format.initializationData.isEmpty() ? new byte[0] : format.initializationData.get(0);
    if (MimeTypes.AUDIO_FLAC.equals(info.mime)) {
      // The STREAMINFO block, after the marker and its header where those are kept.
      int at = data.length >= 42 && data[0] == 'f' && data[1] == 'L' ? 8 : 0;
      if (data.length >= at + 34) {
        info.bits = ((data[at + 12] & 1) << 4 | (data[at + 13] & 0xF0) >> 4) + 1;
        info.frames =
            (long) (data[at + 13] & 0x0F) << 32
                | (data[at + 14] & 0xFFL) << 24
                | (data[at + 15] & 0xFF) << 16
                | (data[at + 16] & 0xFF) << 8
                | data[at + 17] & 0xFF;
        info.md5 = Arrays.copyOfRange(data, at + 18, at + 34);
      }
    } else if (MimeTypes.AUDIO_ALAC.equals(info.mime) && data.length > 5) {
      info.bits = data[5];
    }
    return info;
  }

  /** The next sample of the track in a buffer large enough for it, or null at the end. */
  private static ByteBuffer next(MediaExtractorCompat extractor, ByteBuffer buffer)
      throws IOException {
    while (true) {
      try {
        return extractor.readSampleData(buffer, 0) < 0 ? null : buffer;
      } catch (DecoderInputBuffer.InsufficientCapacityException tooSmall) {
        if (buffer.capacity() > 1 << 25) throw new IOException("sample too large", tooSmall);
        buffer = ByteBuffer.allocateDirect(buffer.capacity() * 2).order(ByteOrder.LITTLE_ENDIAN);
      }
    }
  }

  private static ByteBuffer newBuffer() {
    return ByteBuffer.allocateDirect(1 << 19).order(ByteOrder.LITTLE_ENDIAN);
  }

  private static boolean readPcm(MediaExtractorCompat extractor, Format format, Sink sink)
      throws IOException {
    Info info = describe(format);
    int encoding = format.pcmEncoding;
    int bytes;
    switch (encoding) {
      case C.ENCODING_PCM_8BIT:
        bytes = 1;
        break;
      case C.ENCODING_PCM_16BIT:
        bytes = 2;
        break;
      case C.ENCODING_PCM_24BIT:
        bytes = 3;
        break;
      case C.ENCODING_PCM_32BIT:
      case C.ENCODING_PCM_FLOAT:
        bytes = 4;
        break;
      default:
        throw new UnsupportedException(info.mime);
    }
    info.bits = encoding == C.ENCODING_PCM_FLOAT ? 0 : 8 * bytes;
    sink.onStart(info);
    float[] samples = new float[0];
    ByteBuffer buffer = newBuffer();
    for (ByteBuffer read; (read = next(extractor, buffer)) != null; extractor.advance()) {
      if (sink.isCancelled()) return true;
      buffer = read;
      int frames = buffer.remaining() / (bytes * info.channels);
      int count = frames * info.channels;
      if (samples.length < count) samples = new float[count];
      for (int i = 0; i < count; i++) {
        switch (encoding) {
          case C.ENCODING_PCM_8BIT:
            samples[i] = ((buffer.get() & 0xFF) - 128) / 128f;
            break;
          case C.ENCODING_PCM_16BIT:
            samples[i] = buffer.getShort() / 32768f;
            break;
          case C.ENCODING_PCM_24BIT:
            samples[i] =
                (buffer.get() & 0xFF | (buffer.get() & 0xFF) << 8 | buffer.get() << 16) / 8388608f;
            break;
          case C.ENCODING_PCM_32BIT:
            samples[i] = buffer.getInt() / 2147483648f;
            break;
          default:
            samples[i] = buffer.getFloat();
        }
      }
      if (frames > 0) sink.onSamples(samples, frames);
    }
    return true;
  }

  private static boolean decode(MediaExtractorCompat extractor, Format format, Sink sink)
      throws IOException {
    if (!FfmpegLibrary.supportsFormat(format.sampleMimeType)) {
      throw new UnsupportedException(format.sampleMimeType);
    }
    Info info = describe(format);
    boolean started = false;
    boolean ended = false;
    boolean flac = MimeTypes.AUDIO_FLAC.equals(format.sampleMimeType);
    long lastUs = C.TIME_UNSET;
    float[] samples = new float[0];
    ByteBuffer buffer = newBuffer();
    FfmpegAudioDecoder decoder = null;
    try {
      decoder = new FfmpegAudioDecoder(format, 8, 8, 64 * 1024, /* outputFloat= */ true);
      while (true) {
        if (sink.isCancelled()) return true;
        boolean idle = true;
        DecoderInputBuffer input = ended ? null : decoder.dequeueInputBuffer();
        if (input != null) {
          idle = false;
          long timeUs = extractor.getSampleTime();
          // At the end of a FLAC file the extractor gives its last frame over and over.
          ByteBuffer read = flac && timeUs == lastUs ? null : next(extractor, buffer);
          lastUs = timeUs;
          if (read == null) {
            ended = true;
            input.addFlag(C.BUFFER_FLAG_END_OF_STREAM);
          } else {
            buffer = read;
            input.timeUs = timeUs;
            input.ensureSpaceForWrite(buffer.remaining());
            input.data.put(buffer);
            input.flip();
            extractor.advance();
          }
          decoder.queueInputBuffer(input);
        }
        SimpleDecoderOutputBuffer output = decoder.dequeueOutputBuffer();
        if (output != null) {
          idle = false;
          if (output.isEndOfStream()) {
            output.release();
            return started;
          }
          if (!started) {
            started = true;
            info.channels = decoder.getChannelCount();
            info.sampleRate = decoder.getSampleRate();
            sink.onStart(info);
          }
          ByteBuffer data = output.data.order(ByteOrder.nativeOrder());
          int count = data.remaining() / 4;
          if (samples.length < count) samples = new float[count];
          data.asFloatBuffer().get(samples, 0, count);
          output.release();
          sink.onSamples(samples, count / info.channels);
        }
        if (idle) Thread.sleep(1);
      }
    } catch (FfmpegDecoderException e) {
      if (!started) throw new IOException(e);
      return false;
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      return true;
    } finally {
      if (decoder != null) decoder.release();
    }
  }
}
