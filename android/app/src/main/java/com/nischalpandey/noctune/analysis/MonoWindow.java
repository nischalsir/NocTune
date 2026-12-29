package com.nischalpandey.noctune.analysis;

/**
 * Turns decoded audio into a short window of 16-bit mono at a low sample rate, for finding the
 * beat. Everything above what that rate can hold is filtered out first.
 */
public final class MonoWindow {
    /** Zero crossings of the filter on each side, and its steps between two of them. */
    private static final int CROSSINGS = 12;

    private static final int STEPS = 256;

    private final int channels;

    /** Samples read for each one written. */
    private final double ratio;

    private final int reach;
    private final float[] weights;
    private final float[] input;
    private final byte[] output;

    /** Samples read so far, and written so far. */
    private long read;

    private int written;

    public MonoWindow(int sampleRate, int channels, int outputRate, double seconds) {
        this.channels = channels;
        ratio = (double) sampleRate / outputRate;
        // A window at a lower rate than asked for is only filled in between.
        double stretch = Math.max(1, ratio) / 0.92;
        reach = (int) Math.ceil(CROSSINGS * stretch);
        weights = new float[reach * STEPS + 2];
        for (int i = 0; i < weights.length; i++) {
            double x = (double) i / STEPS;
            double t = x / stretch;
            double window = x >= reach ? 0 : 0.5 + 0.5 * Math.cos(Math.PI * x / reach);
            double sinc = t == 0 ? 1 : Math.sin(Math.PI * t) / (Math.PI * t);
            weights[i] = (float) (window * sinc / stretch);
        }
        input = new float[Integer.highestOneBit(2 * reach + 2) * 4];
        output = new byte[2 * (int) (seconds * outputRate)];
    }

    public boolean isFull() {
        return 2 * written >= output.length;
    }

    /** Takes interleaved samples between -1 and 1. */
    public void push(float[] samples, int frames) {
        for (int frame = 0; frame < frames && !isFull(); frame++) {
            float sum = 0;
            for (int channel = 0; channel < channels; channel++) {
                sum += samples[frame * channels + channel];
            }
            add(sum / channels);
        }
    }

    /** What there is, once no more audio comes. */
    public byte[] finish() {
        for (int i = 0; i <= reach && !isFull(); i++) add(0);
        return isFull() ? output : java.util.Arrays.copyOf(output, 2 * written);
    }

    private void add(float sample) {
        int mask = input.length - 1;
        input[(int) (read & mask)] = sample;
        read++;
        while (!isFull() && written * ratio + reach < read) {
            double center = written * ratio;
            double sum = 0;
            for (long i = Math.max(0, (long) Math.ceil(center - reach));
                    i <= center + reach && i < read;
                    i++) {
                double x = Math.abs(i - center) * STEPS;
                int step = (int) x;
                float weight = weights[step];
                weight += (float) (x - step) * (weights[step + 1] - weight);
                sum += weight * input[(int) (i & mask)];
            }
            int value = (int) Math.round(Math.max(-32768, Math.min(32767, sum * 32767)));
            output[2 * written] = (byte) value;
            output[2 * written + 1] = (byte) (value >> 8);
            written++;
        }
    }
}
