package com.nischalpandey.noctune.convert;

/** Brings audio down to a whole fraction of its sample rate, without what that rate can't hold. */
public final class HalfRate {
    private static final int CROSSINGS = 32;

    private final int channels;
    private final int step;
    private final float[] weights;
    private final float[] past;
    private int filled;
    private float[] out = new float[0];

    public HalfRate(int channels, int step) {
        this.channels = channels;
        this.step = step;
        int reach = CROSSINGS * step;
        weights = new float[2 * reach + 1];
        double sum = 0;
        for (int i = 0; i < weights.length; i++) {
            double t = (i - reach) * 0.93 / step;
            double sinc = t == 0 ? 1 : Math.sin(Math.PI * t) / (Math.PI * t);
            double x = (double) i / (weights.length - 1);
            // Blackman.
            double window = 0.42 - 0.5 * Math.cos(2 * Math.PI * x) + 0.08 * Math.cos(4 * Math.PI * x);
            weights[i] = (float) (sinc * window);
            sum += weights[i];
        }
        for (int i = 0; i < weights.length; i++) weights[i] /= sum;
        past = new float[(weights.length + 16384) * channels];
        // As if silence came before, so that nothing is moved in time.
        filled = reach;
    }

    /** What to end with, so that the last samples come out too. */
    public int tail() {
        return CROSSINGS * step;
    }

    /** Takes interleaved samples, and returns how many frames of {@link #out} are filled. */
    public int push(float[] samples, int count) {
        if (out.length < (count / step + 2) * channels) out = new float[(count / step + 2) * channels];
        int written = 0;
        int at = 0;
        while (at < count) {
            int take = Math.min(count - at, past.length / channels - filled);
            System.arraycopy(samples, at * channels, past, filled * channels, take * channels);
            filled += take;
            at += take;
            int start = 0;
            for (; start + weights.length <= filled; start += step) {
                for (int c = 0; c < channels; c++) {
                    float sum = 0;
                    for (int i = 0; i < weights.length; i++) {
                        sum += weights[i] * past[(start + i) * channels + c];
                    }
                    out[written * channels + c] = sum;
                }
                written++;
            }
            filled -= start;
            System.arraycopy(past, start * channels, past, 0, filled * channels);
        }
        return written;
    }

    public float[] out() {
        return out;
    }
}
