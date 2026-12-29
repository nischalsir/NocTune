package androidx.media3.decoder.ffmpeg;

import android.content.Context;
import android.net.Uri;
import androidx.media3.common.C;
import androidx.media3.common.MediaItem;
import androidx.media3.common.Metadata;
import androidx.media3.common.TrackGroup;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.MetadataRetriever;
import androidx.media3.exoplayer.source.TrackGroupArray;
import androidx.media3.extractor.metadata.id3.InternalFrame;
import androidx.media3.extractor.metadata.id3.TextInformationFrame;
import androidx.media3.extractor.metadata.vorbis.VorbisComment;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

/** NocTune: reads the ReplayGain tags of a file, whichever kind of tag it uses. */
@UnstableApi
public final class GainTagReader {
  private static final String PREFIX = "replaygain_";
  private static final String BPM = "bpm";

  private GainTagReader() {}

  /** The tags by their usual lower-case names, such as {@code replaygain_track_gain}, and {@code bpm}. */
  public static Map<String, String> read(Context context, Uri uri)
      throws ExecutionException, InterruptedException, TimeoutException {
    TrackGroupArray groups =
        MetadataRetriever.retrieveMetadata(context, MediaItem.fromUri(uri))
            .get(10, TimeUnit.SECONDS);
    Map<String, String> tags = new HashMap<>();
    for (int g = 0; g < groups.length; g++) {
      TrackGroup group = groups.get(g);
      if (group.type != C.TRACK_TYPE_AUDIO) continue;
      Metadata metadata = group.getFormat(0).metadata;
      for (int i = 0; metadata != null && i < metadata.length(); i++) {
        Metadata.Entry entry = metadata.get(i);
        if (entry instanceof VorbisComment) {
          VorbisComment comment = (VorbisComment) entry;
          add(tags, comment.key, comment.value);
        } else if (entry instanceof TextInformationFrame) {
          TextInformationFrame frame = (TextInformationFrame) entry;
          String name = "TBPM".equals(frame.id) ? BPM : frame.description;
          if (!frame.values.isEmpty()) add(tags, name, frame.values.get(0));
        } else if (entry instanceof InternalFrame) {
          InternalFrame frame = (InternalFrame) entry;
          add(tags, frame.description, frame.text);
        }
      }
    }
    return tags;
  }

  private static void add(Map<String, String> tags, String key, String value) {
    if (key == null) return;
    String name = key.toLowerCase(Locale.ROOT);
    if (name.startsWith(PREFIX) || name.equals(BPM)) tags.put(name, value);
  }
}
