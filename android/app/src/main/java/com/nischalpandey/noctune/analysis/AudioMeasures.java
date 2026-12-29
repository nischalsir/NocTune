package com.nischalpandey.noctune.analysis;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Everything the analysis card shows, gathered while a whole track goes by: peak and RMS of each
 * channel, integrated loudness and true peak (ITU-R BS.1770), and a spectrogram.
 */
public final class AudioMeasures {
    /** The spectrogram's height, lowest frequency first, and its greatest width. */
    public static final int ROWS = 512;

    static final int MAX_COLUMNS = 1200;
    private static final int FFT = 2 * ROWS * 2;
    private static final int FRAMES_PER_COLUMN = 2;
    /** The quietest level drawn. */
    private static final double FLOOR_DB = -120;

    private final int rate;
    private final int channels;
    private long frames;

    private final double[] peak;
    private final long[] peakCount;
    private final double[] squares;

    private final Loudness loudness;
    private final TruePeak truePeak;

    private final Fft fft = new Fft(FFT);
    private final double[] window = new double[FFT];
    private final double fullScale;
    private final float[][] ring;
    private int ringAt;
    private long untilFrame = FFT;
    private int hop = FFT / 2;
    private final double[] re = new double[FFT];
    private final double[] im = new double[FFT];
    private final double[] powerA = new double[FFT / 2 + 1];
    private final double[] powerB = new double[FFT / 2 + 1];
    /** Finished columns of each channel, as power, and the one being filled. */
    private final List<List<float[]>> columns = new ArrayList<>();

    private final float[][] column;
    private int columnFrames;

    public AudioMeasures(int rate, int channels) {
        this.rate = rate;
        this.channels = channels;
        peak = new double[channels];
        peakCount = new long[channels];
        squares = new double[channels];
        loudness = new Loudness(rate, channels);
        truePeak = new TruePeak(rate, channels);
        ring = new float[channels][FFT];
        column = new float[channels][ROWS];
        double sum = 0;
        for (int i = 0; i < FFT; i++) {
            window[i] = 0.5 - 0.5 * Math.cos(2 * Math.PI * i / FFT);
            sum += window[i];
        }
        fullScale = sum * sum / 4;
        for (int c = 0; c < channels; c++) columns.add(new ArrayList<>());
    }

    /** Adds {@code count} frames of interleaved samples. */
    public void push(float[] samples, int count) {
        for (int c = 0; c < channels; c++) {
            double loudest = peak[c];
            long times = peakCount[c];
            double sum = 0;
            for (int i = c, end = count * channels; i < end; i += channels) {
                double size = Math.abs(samples[i]);
                sum += size * size;
                if (size > loudest) {
                    loudest = size;
                    times = 1;
                } else if (size == loudest) {
                    times++;
                }
            }
            peak[c] = loudest;
            peakCount[c] = times;
            squares[c] += sum;
        }
        loudness.push(samples, count);
        truePeak.push(samples, count);
        for (int at = 0; at < count; ) {
            int run = (int) Math.min(count - at, Math.min(untilFrame, FFT - ringAt));
            for (int c = 0; c < channels; c++) {
                float[] into = ring[c];
                for (int i = 0, from = at * channels + c; i < run; i++, from += channels) {
                    into[ringAt + i] = samples[from];
                }
            }
            at += run;
            ringAt = (ringAt + run) % FFT;
            untilFrame -= run;
            if (untilFrame == 0) {
                spectrum();
                untilFrame = hop;
            }
        }
        frames += count;
    }

    private void spectrum() {
        for (int c = 0; c < channels; c += 2) {
            boolean pair = c + 1 < channels;
            for (int i = 0; i < FFT; i++) {
                int from = (ringAt + i) % FFT;
                re[i] = ring[c][from] * window[i];
                im[i] = pair ? ring[c + 1][from] * window[i] : 0;
            }
            fft.powers(re, im, powerA, powerB);
            add(column[c], powerA);
            if (pair) add(column[c + 1], powerB);
        }
        if (++columnFrames < FRAMES_PER_COLUMN) return;
        closeColumn();
        if (columns.get(0).size() < MAX_COLUMNS) return;
        // Full: every two columns become one, and the ones to come are twice as wide.
        for (List<float[]> all : columns) {
            for (int i = 0; i < MAX_COLUMNS / 2; i++) {
                float[] left = all.get(2 * i);
                float[] right = all.get(2 * i + 1);
                for (int row = 0; row < ROWS; row++) left[row] = (left[row] + right[row]) / 2;
                all.set(i, left);
            }
            all.subList(MAX_COLUMNS / 2, all.size()).clear();
        }
        hop *= 2;
    }

    private void closeColumn() {
        for (int c = 0; c < channels; c++) {
            float[] done = column[c].clone();
            for (int row = 0; row < ROWS; row++) done[row] /= columnFrames;
            columns.get(c).add(done);
            Arrays.fill(column[c], 0);
        }
        columnFrames = 0;
    }

    private static void add(float[] column, double[] power) {
        int bins = FFT / 2 / ROWS;
        for (int row = 0; row < ROWS; row++) {
            double loudest = 0;
            for (int bin = 1; bin <= bins; bin++) {
                loudest = Math.max(loudest, power[row * bins + bin]);
            }
            column[row] += (float) loudest;
        }
    }

    private byte level(double power) {
        double db = 10 * Math.log10(Math.max(power / fullScale, 1e-30));
        double share = 1 - db / FLOOR_DB;
        return (byte) Math.round(255 * Math.max(0, Math.min(1, share)));
    }

    /**
     * The spectrogram of each channel, and first that of all together: one byte a point, row by
     * row from the lowest frequency, 0 at -120 dB and 255 at full scale.
     */
    private List<byte[]> planes() {
        if (columnFrames > 0) closeColumn();
        int width = columns.get(0).size();
        List<byte[]> planes = new ArrayList<>();
        byte[] all = new byte[width * ROWS];
        for (int x = 0; x < width; x++) {
            for (int row = 0; row < ROWS; row++) {
                double sum = 0;
                for (int c = 0; c < channels; c++) sum += columns.get(c).get(x)[row];
                all[row * width + x] = level(sum / channels);
            }
        }
        planes.add(all);
        if (channels > 1) {
            for (int c = 0; c < channels; c++) {
                byte[] plane = new byte[width * ROWS];
                for (int x = 0; x < width; x++) {
                    float[] from = columns.get(c).get(x);
                    for (int row = 0; row < ROWS; row++) plane[row * width + x] = level(from[row]);
                }
                planes.add(plane);
            }
        }
        return planes;
    }

    private static Double decibels(double amplitude) {
        return amplitude > 0 ? 20 * Math.log10(amplitude) : null;
    }

    public Map<String, Object> finish() {
        if (frames == 0) throw new IllegalStateException("no audio was decoded");
        Map<String, Object> result = new HashMap<>();
        double loudest = 0;
        double sum = 0;
        List<Map<String, Object>> each = new ArrayList<>();
        for (int c = 0; c < channels; c++) {
            Map<String, Object> channel = new HashMap<>();
            channel.put("peakDb", decibels(peak[c]));
            channel.put("rmsDb", decibels(Math.sqrt(squares[c] / frames)));
            channel.put("peakCount", peak[c] > 0 ? peakCount[c] : 0L);
            each.add(channel);
            loudest = Math.max(loudest, peak[c]);
            sum += squares[c];
        }
        result.put("frames", frames);
        result.put("channelStats", each);
        result.put("peakDb", decibels(loudest));
        result.put("rmsDb", decibels(Math.sqrt(sum / frames / channels)));
        result.put("lufs", loudness.integrated());
        result.put("truePeakDb", decibels(Math.max(loudest, truePeak.loudest)));
        result.put("rows", ROWS);
        result.put("planes", planes());
        result.put("columns", columns.get(0).size());
        return result;
    }

    /** Integrated loudness: K-weighted power in 400 ms blocks, gated twice. */
    public static final class Loudness {
        private final int channels;
        private final double[] b = new double[3];
        private final double[] a = new double[2];
        private final double[] high = new double[2];
        /** Two delay values for each of the two filters of each channel. */
        private final double[][] state;

        private final double[] weight;
        private final int stepFrames;
        private int stepAt;
        private double stepSum;
        private final double[] lastSteps = new double[4];
        private long steps;
        private double[] blocks = new double[1024];
        private int blockCount;

        public Loudness(int rate, int channels) {
            this.channels = channels;
            state = new double[channels][4];
            stepFrames = Math.max(1, rate / 10);
            weight = new double[channels];
            for (int c = 0; c < channels; c++) {
                boolean lfe = channels >= 6 && c == 3;
                boolean surround = channels >= 6 ? c > 3 : channels == 5 ? c > 2 : channels == 4 && c > 1;
                weight[c] = lfe ? 0 : surround ? 1.41 : 1;
            }
            double k = Math.tan(Math.PI * 1681.974450955533 / rate);
            double q = 0.7071752369554196;
            double vh = Math.pow(10, 3.999843853973347 / 20);
            double vb = Math.pow(vh, 0.4996667741545416);
            double a0 = 1 + k / q + k * k;
            b[0] = (vh + vb * k / q + k * k) / a0;
            b[1] = 2 * (k * k - vh) / a0;
            b[2] = (vh - vb * k / q + k * k) / a0;
            a[0] = 2 * (k * k - 1) / a0;
            a[1] = (1 - k / q + k * k) / a0;
            k = Math.tan(Math.PI * 38.13547087602444 / rate);
            q = 0.5003270373238773;
            a0 = 1 + k / q + k * k;
            high[0] = 2 * (k * k - 1) / a0;
            high[1] = (1 - k / q + k * k) / a0;
        }

        public void push(float[] samples, int count) {
            for (int at = 0; at < count; ) {
                int run = Math.min(count - at, stepFrames - stepAt);
                for (int c = 0; c < channels; c++) {
                    if (weight[c] == 0) continue;
                    double[] s = state[c];
                    double s0 = s[0], s1 = s[1], s2 = s[2], s3 = s[3];
                    double sum = 0;
                    for (int i = 0, from = at * channels + c; i < run; i++, from += channels) {
                        double x = samples[from];
                        double shelf = b[0] * x + s0;
                        s0 = b[1] * x - a[0] * shelf + s1;
                        s1 = b[2] * x - a[1] * shelf;
                        double y = shelf + s2;
                        s2 = -2 * shelf - high[0] * y + s3;
                        s3 = shelf - high[1] * y;
                        sum += y * y;
                    }
                    s[0] = s0;
                    s[1] = s1;
                    s[2] = s2;
                    s[3] = s3;
                    stepSum += weight[c] * sum;
                }
                at += run;
                stepAt += run;
                if (stepAt == stepFrames) closeStep();
            }
        }

        private void closeStep() {
            lastSteps[(int) (steps++ % 4)] = stepSum / stepFrames;
            stepAt = 0;
            stepSum = 0;
            if (steps < 4) return;
            if (blockCount == blocks.length) blocks = Arrays.copyOf(blocks, 2 * blockCount);
            blocks[blockCount++] = (lastSteps[0] + lastSteps[1] + lastSteps[2] + lastSteps[3]) / 4;
        }

        /** The power of every 400 ms, for the loudness of several songs together. */
        public double[] blocks() {
            return Arrays.copyOf(blocks, blockCount);
        }

        public Double integrated() {
            double gate = power(-70);
            double mean = above(gate);
            if (mean <= 0) return null;
            mean = above(Math.max(gate, mean / 10));
            return mean <= 0 ? null : -0.691 + 10 * Math.log10(mean);
        }

        private static double power(double lufs) {
            return Math.pow(10, (lufs + 0.691) / 10);
        }

        private double above(double gate) {
            double sum = 0;
            int count = 0;
            for (int i = 0; i < blockCount; i++) {
                if (blocks[i] < gate) continue;
                sum += blocks[i];
                count++;
            }
            return count == 0 ? 0 : sum / count;
        }
    }

    /** The highest level between the samples, read at four times the rate (two above 96 kHz). */
    private static final class TruePeak {
        private static final int TAPS = 24;
        private final int channels;
        private final double[][] phases;
        private final float[][] history;
        double loudest;

        TruePeak(int rate, int channels) {
            this.channels = channels;
            int factor = rate < 96000 ? 4 : rate < 192000 ? 2 : 1;
            phases = new double[factor - 1][TAPS];
            for (int p = 1; p < factor; p++) {
                double sum = 0;
                for (int t = 0; t < TAPS; t++) {
                    double x = t - (TAPS / 2 - 1) - (double) p / factor;
                    double w = 0.5 + 0.5 * Math.cos(Math.PI * x / (TAPS / 2.0));
                    phases[p - 1][t] = Math.sin(Math.PI * x) / (Math.PI * x) * w;
                    sum += phases[p - 1][t];
                }
                for (int t = 0; t < TAPS; t++) phases[p - 1][t] /= sum;
            }
            history = new float[channels][TAPS - 1];
        }

        void push(float[] samples, int count) {
            if (phases.length == 0 || count == 0) return;
            float[] line = new float[TAPS - 1 + count];
            for (int c = 0; c < channels; c++) {
                System.arraycopy(history[c], 0, line, 0, TAPS - 1);
                for (int i = 0, from = c; i < count; i++, from += channels) {
                    line[TAPS - 1 + i] = samples[from];
                }
                double best = loudest;
                for (int i = 0; i < count; i++) {
                    // Between two quiet samples nothing rises to twice their size.
                    double near = Math.max(Math.abs(line[i + 11]), Math.abs(line[i + 12]));
                    if (near * 2 < best || near == 0) continue;
                    for (double[] taps : phases) {
                        double sum = 0;
                        for (int t = 0; t < TAPS; t++) sum += taps[t] * line[i + t];
                        best = Math.max(best, Math.abs(sum));
                    }
                }
                loudest = best;
                System.arraycopy(line, count, history[c], 0, TAPS - 1);
            }
        }
    }
}
