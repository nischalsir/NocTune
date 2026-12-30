package com.ryanheise.just_audio;

import java.lang.ref.WeakReference;

/**
 * NocTune's choices for how audio is decoded and handed to Android. Read
 * when the native player is built, so a change takes effect the next time
 * the player is created.
 */
public final class NocTuneAudioConfig {
    private NocTuneAudioConfig() {}

    /** Decode with FFmpeg in preference to Android's own decoders. */
    public static volatile boolean ffmpeg = false;

    /** The sample rate to resample to, in Hz, or 0 to keep each file's own. */
    public static volatile int outputSampleRateHz = 0;

    /** Silent parts are to be skipped, which works on 16-bit audio only. */
    public static volatile boolean skipSilence = false;

    /** Whether Android may spatialize the music, where it can. */
    static volatile boolean spatialAudio = true;

    /** The player that was built last. */
    static WeakReference<AudioPlayer> latest = new WeakReference<>(null);

    /** Takes effect at once. Call on the main thread. */
    public static void setSpatialAudio(boolean enabled) {
        if (spatialAudio == enabled) return;
        spatialAudio = enabled;
        AudioPlayer player = latest.get();
        if (player != null) player.renewAudioAttributes();
    }
}
