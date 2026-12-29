package com.ryanheise.just_audio;

import androidx.media3.common.C;
import androidx.media3.common.audio.BaseAudioProcessor;
import java.nio.ByteBuffer;

/**
 * NocTune: what the end of a song goes through while it is mixed into the next one: a muffled
 * sound, less bass, an echo, or several of them. {@code wet} eases them in; at 0 the song passes
 * unchanged. Works on 16-bit audio.
 */
final class MixEffectProcessor extends BaseAudioProcessor {
    private static final double LOW_PASS_HZ = 1200;
    private static final double HIGH_PASS_HZ = 260;
    private static final double[] ECHO_SECONDS = {0.18, 0.36};
    private static final double[] ECHO_GAINS = {0.3, 0.15};

    /** Seconds the sound takes to follow a change of {@code wet}. */
    private static final double SMOOTHING = 0.03;

    private volatile boolean lowPass;
    private volatile boolean highPass;
    private volatile boolean echo;
    private volatile float wet;

    private double level;
    private Biquad[] low = new Biquad[0];
    private Biquad[] high = new Biquad[0];
    private float[][] delay = new float[0][];
    private int at;

    void set(boolean lowPass, boolean highPass, boolean echo, float wet) {
        this.lowPass = lowPass;
        this.highPass = highPass;
        this.echo = echo;
        this.wet = wet;
    }

    @Override
    protected AudioFormat onConfigure(AudioFormat format) throws UnhandledAudioFormatException {
        if (format.encoding != C.ENCODING_PCM_16BIT) {
            throw new UnhandledAudioFormatException(format);
        }
        return format;
    }

    @Override
    protected void onFlush() {
        int channels = Math.max(0, inputAudioFormat.channelCount);
        int rate = inputAudioFormat.sampleRate;
        low = new Biquad[channels];
        high = new Biquad[channels];
        delay = new float[channels][];
        for (int channel = 0; channel < channels; channel++) {
            low[channel] = Biquad.lowPass(rate, LOW_PASS_HZ);
            high[channel] = Biquad.highPass(rate, HIGH_PASS_HZ);
            delay[channel] = new float[(int) (rate * ECHO_SECONDS[1]) + 1];
        }
        at = 0;
        level = wet;
    }

    @Override
    public void queueInput(ByteBuffer input) {
        int channels = inputAudioFormat.channelCount;
        int frames = input.remaining() / (2 * channels);
        ByteBuffer output = replaceOutputBuffer(input.remaining());
        double step = 1 / (SMOOTHING * inputAudioFormat.sampleRate);
        int length = delay.length == 0 ? 1 : delay[0].length;
        int[] taps = new int[ECHO_SECONDS.length];
        for (int tap = 0; tap < taps.length; tap++) {
            taps[tap] = (int) (ECHO_SECONDS[tap] * inputAudioFormat.sampleRate);
        }
        for (int frame = 0; frame < frames; frame++) {
            level += Math.max(-step, Math.min(step, wet - level));
            for (int channel = 0; channel < channels; channel++) {
                double dry = input.getShort();
                float[] line = delay[channel];
                line[at] = (float) dry;
                // The filters run all the while, so easing them in never clicks.
                double muffled = low[channel].next(dry);
                double thin = high[channel].next(dry);
                double sound = lowPass ? muffled : highPass ? thin : dry;
                if (echo) {
                    // The echo leaves room for itself.
                    sound *= 0.75;
                    for (int tap = 0; tap < taps.length; tap++) {
                        sound += ECHO_GAINS[tap] * line[(at - taps[tap] + length) % length];
                    }
                }
                double mixed = dry + (sound - dry) * level;
                output.putShort(
                    (short) Math.round(Math.max(-32768, Math.min(32767, mixed))));
            }
            if (++at == length) at = 0;
        }
        output.flip();
    }

    /** A second-order Butterworth filter (RBJ's Audio EQ Cookbook). */
    static final class Biquad {
        private final double b0;
        private final double b1;
        private final double b2;
        private final double a1;
        private final double a2;
        private double x1;
        private double x2;
        private double y1;
        private double y2;

        private Biquad(double b0, double b1, double b2, double a0, double a1, double a2) {
            this.b0 = b0 / a0;
            this.b1 = b1 / a0;
            this.b2 = b2 / a0;
            this.a1 = a1 / a0;
            this.a2 = a2 / a0;
        }

        static Biquad lowPass(int rate, double hertz) {
            double w = 2 * Math.PI * Math.min(hertz / rate, 0.45);
            double alpha = Math.sin(w) / Math.sqrt(2);
            double cos = Math.cos(w);
            return new Biquad(
                (1 - cos) / 2, 1 - cos, (1 - cos) / 2, 1 + alpha, -2 * cos, 1 - alpha);
        }

        static Biquad highPass(int rate, double hertz) {
            double w = 2 * Math.PI * Math.min(hertz / rate, 0.45);
            double alpha = Math.sin(w) / Math.sqrt(2);
            double cos = Math.cos(w);
            return new Biquad(
                (1 + cos) / 2, -1 - cos, (1 + cos) / 2, 1 + alpha, -2 * cos, 1 - alpha);
        }

        double next(double x) {
            double y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
            x2 = x1;
            x1 = x;
            y2 = y1;
            y1 = y;
            return y;
        }
    }
}
