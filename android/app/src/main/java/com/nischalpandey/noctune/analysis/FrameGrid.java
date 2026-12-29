// From Mornye (rust_backend/crates/core/src/media/hires/inspect/grid.rs),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: written in Java,
// and only for transforms whose size is a power of two.
package com.nischalpandey.noctune.analysis;

import java.util.Arrays;

/**
 * Finds the frame grid of a lapped transform (AAC, Vorbis) in decoded audio.
 *
 * <p>A lossy decoder's output, transformed again with the encoder's own window at the encoder's
 * own alignment, gives back the quantized coefficients, many of them zero. One sample off, the
 * zeros smear away. So the share of near-zero coefficients, measured at every alignment, has one
 * lone peak for audio that was lossy once and none for audio that never was.
 *
 * <p>A window is a short series of odd sines, which makes every windowed coefficient a fixed mix
 * of a few plain DFT bins, and the DFT of a frame moved by one sample costs one multiplication
 * per bin.
 */
final class FrameGrid {
    static final int SIZE = 2048;
    static final int HOP = SIZE / 2;
    /** A coefficient this far below its frame's RMS counts as zero. */
    private static final double ZERO = Math.pow(10, -50 / 20.0);

    private static final int SINE = 0;
    private static final int KBD = 1;
    private static final int VORBIS = 2;
    /** Odd sine terms that describe each window to about -60 dB. */
    private static final int[] TERMS = {1, 6, 10};

    /** The peak above the median over all alignments, in robust deviations. */
    double score;
    /** The peak against the highest share at any alignment away from it. */
    double ratio;
    boolean vorbis;

    private FrameGrid() {}

    private static double[] window(int shape) {
        double[] samples = new double[SIZE];
        if (shape == KBD) {
            int half = SIZE / 2;
            double[] kaiser = new double[half + 1];
            double total = 0;
            for (int j = 0; j <= half; j++) {
                double x = 2.0 * j / half - 1;
                kaiser[j] = bessel(Math.PI * 4 * Math.sqrt(Math.max(0, 1 - x * x)));
                total += kaiser[j];
            }
            double sum = 0;
            for (int j = 0; j < half; j++) {
                sum += kaiser[j];
                samples[j] = samples[SIZE - 1 - j] = Math.sqrt(sum / total);
            }
            return samples;
        }
        for (int t = 0; t < SIZE; t++) {
            double sine = Math.sin(Math.PI * (t + 0.5) / SIZE);
            samples[t] = shape == SINE ? sine : Math.sin(Math.PI / 2 * sine * sine);
        }
        return samples;
    }

    private static double bessel(double x) {
        double quarter = x * x / 4;
        double term = 1;
        double sum = 1;
        for (int k = 1; k < 64; k++) {
            term *= quarter / ((double) k * k);
            sum += term;
            if (term < sum * 1e-17) break;
        }
        return sum;
    }

    /** The window as {@code sum(c[m] * sin(pi * (2m + 1) * (t + 1/2) / size))}. */
    private static double[] series(int shape) {
        double[] samples = window(shape);
        double[] series = new double[TERMS[shape]];
        for (int m = 0; m < series.length; m++) {
            double step = Math.PI * (2 * m + 1) / SIZE;
            double sum = 0;
            for (int t = 0; t < SIZE; t++) sum += samples[t] * Math.sin(step * (t + 0.5));
            series[m] = 2.0 / SIZE * sum;
        }
        return series;
    }

    /**
     * Scans excerpts of one signal, each at least {@code SIZE * 3 / 2} samples long, in the
     * coefficients between two frequencies. {@code noise} is the level a coefficient of pure
     * rounding noise reaches. Null when too little audio qualified.
     */
    static FrameGrid scan(
            double[][] excerpts, int rate, double lowHz, double highHz, double noise, Cancelled stop) {
        int terms = TERMS[VORBIS];
        double hz = (double) rate / SIZE;
        int first = Math.max((int) Math.max(0, Math.ceil(lowHz / hz - 0.5)), terms);
        int last = Math.min((int) Math.floor(highHz / hz - 0.5), HOP - 1 - terms);
        if (last < first + 16) return null;
        int count = last - first + 1;
        int bin0 = first - terms;
        int bins = count + 2 * terms + 1;

        int shapes = TERMS.length;
        double[][][] upRe = new double[shapes][][];
        double[][][] upIm = new double[shapes][][];
        double[][][] downRe = new double[shapes][][];
        double[][][] downIm = new double[shapes][][];
        double shift = 0.5 + SIZE / 4.0;
        for (int w = 0; w < shapes; w++) {
            double[] series = series(w);
            upRe[w] = new double[series.length][count];
            upIm[w] = new double[series.length][count];
            downRe[w] = new double[series.length][count];
            downIm[w] = new double[series.length][count];
            for (int m = 0; m < series.length; m++) {
                double phi = Math.PI * (2 * m + 1) / SIZE;
                for (int i = 0; i < count; i++) {
                    double angle = 2 * Math.PI * (first + i + 0.5) / SIZE * shift;
                    double half = 0.5 * series[m];
                    upRe[w][m][i] = half * Math.cos(angle + phi / 2);
                    upIm[w][m][i] = half * Math.sin(angle + phi / 2);
                    downRe[w][m][i] = half * Math.cos(angle - phi / 2);
                    downIm[w][m][i] = half * Math.sin(angle - phi / 2);
                }
            }
        }

        Fft fft = new Fft(SIZE);
        double[] fftRe = new double[SIZE];
        double[] fftIm = new double[SIZE];
        double[] turnRe = new double[bins];
        double[] turnIm = new double[bins];
        for (int i = 0; i < bins; i++) {
            double angle = 2 * Math.PI * ((bin0 + i) % SIZE) / SIZE;
            turnRe[i] = Math.cos(angle);
            turnIm[i] = Math.sin(angle);
        }
        double[][] share = new double[shapes][HOP];
        int[][] frames = new int[shapes][HOP];
        double[] re = new double[bins];
        double[] im = new double[bins];
        double[] mixed = new double[count];

        for (double[] excerpt : excerpts) {
            if (excerpt.length < SIZE + HOP) continue;
            System.arraycopy(excerpt, 0, fftRe, 0, SIZE);
            Arrays.fill(fftIm, 0);
            fft.transform(fftRe, fftIm);
            System.arraycopy(fftRe, bin0, re, 0, bins);
            System.arraycopy(fftIm, bin0, im, 0, bins);
            for (int offset = 0; offset < HOP; offset++) {
                if (offset % 64 == 0) stop.check();
                for (int w = 0; w < shapes; w++) {
                    Arrays.fill(mixed, 0);
                    for (int m = 0; m < upRe[w].length; m++) {
                        // Coefficient k mixes bins k + m + 1 and k - m.
                        double[] ur = upRe[w][m];
                        double[] ui = upIm[w][m];
                        double[] dr = downRe[w][m];
                        double[] di = downIm[w][m];
                        int above = terms + m + 1;
                        int below = terms - m;
                        for (int i = 0; i < count; i++) {
                            mixed[i] +=
                                    ui[i] * re[above + i]
                                            - ur[i] * im[above + i]
                                            - (di[i] * re[below + i] - dr[i] * im[below + i]);
                        }
                    }
                    double power = 0;
                    for (int i = 0; i < count; i++) power += mixed[i] * mixed[i];
                    double rms = Math.sqrt(power / count);
                    if (rms <= 20 * noise) continue;
                    double limit = Math.max(noise, rms * ZERO);
                    int zeros = 0;
                    for (int i = 0; i < count; i++) if (Math.abs(mixed[i]) < limit) zeros++;
                    share[w][offset] += (double) zeros / count;
                    frames[w][offset]++;
                }
                // Move the frame one sample on.
                double change = excerpt[offset + SIZE] - excerpt[offset];
                for (int i = 0; i < bins; i++) {
                    double moved = re[i] + change;
                    double was = im[i];
                    re[i] = moved * turnRe[i] - was * turnIm[i];
                    im[i] = moved * turnIm[i] + was * turnRe[i];
                }
            }
        }

        FrameGrid best = null;
        double bestRise = 0;
        for (int w = 0; w < shapes; w++) {
            double[] z = new double[HOP];
            boolean covered = true;
            for (int o = 0; o < HOP && covered; o++) {
                covered = frames[w][o] > 0;
                if (covered) z[o] = share[w][o] / frames[w][o];
            }
            if (!covered) continue;
            int peak = 0;
            for (int o = 1; o < HOP; o++) if (z[o] >= z[peak]) peak = o;
            double median = Stats.median(z.clone());
            double[] away = new double[HOP];
            double second = 0;
            for (int o = 0; o < HOP; o++) {
                away[o] = Math.abs(z[o] - median);
                int distance = Math.abs(o - peak);
                if (Math.min(distance, HOP - distance) > 2) second = Math.max(second, z[o]);
            }
            double rise = z[peak] - median;
            if (best != null && rise <= bestRise) continue;
            bestRise = rise;
            best = new FrameGrid();
            best.score = rise / (1.4826 * Stats.median(away) + 1e-4);
            best.ratio = (z[peak] + 1e-3) / (second + 1e-3);
            best.vorbis = w == VORBIS;
        }
        return best;
    }
}
