// From Mornye (rust_backend/crates/core/src/media/hires/inspect/layer3.rs),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: written in Java.
package com.nischalpandey.noctune.analysis;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * Finds the granule grid of MPEG layer 3 in decoded audio.
 *
 * <p>A layer 3 decoder's output, analysed again with the encoder's own filterbank at the
 * encoder's own alignment, gives back the spectrum the file stored: every line is zero or
 * {@code n^(4/3) * 2^(q/4)} for whole n and q. One sample off, neither holds. Two readings of
 * the same coefficients tell that alignment from the other 575: the phases of
 * {@code 12 * log2|c|}, which is a whole number for n = 1, 2, 4, 8 and 16, and lines that are
 * loud at every other alignment and silent at this one.
 */
final class Layer3Grid {
    /** Samples from one granule to the next, and so the alignments to tell apart. */
    static final int GRANULE = 576;

    private static final int BANDS = 32;
    private static final int BAND_LINES = 18;
    private static final int TAPS = 512;
    private static final int BLOCK = 36;
    private static final int GRANULES = 3;
    private static final int POSITIONS = GRANULE * GRANULES + (BLOCK - 1) * BANDS;
    /** Samples of an excerpt. Excerpts must start a whole number of granules apart. */
    static final int EXCERPT = TAPS - 1 + POSITIONS;

    private static final int EXCERPTS = 3;
    private static final int LEVEL_BLOCKS = 5;
    private static final double CLIP_MARGIN = 1.0 / 16384;
    private static final double LATTICE_LOW_HZ = 2000;
    private static final double LATTICE_LEVEL = 20;
    private static final double ZERO_LOW_HZ = 5000;
    private static final double ZERO_GATE = 300;
    private static final double ZERO_LEVEL = 2;
    private static final double MIN_LATTICE_COUNT = 500;
    private static final int PHASE_BITS = 12;

    static final double FOUND_SCORE = 15;
    static final double FOUND_RATIO = 3;
    private static final double HINT_SCORE = 10;
    private static final double HINT_RATIO = 2;

    double score;
    double ratio;
    boolean found;
    boolean suspected;

    private Layer3Grid() {}

    /** The first half of the analysis window of ISO/IEC 11172-3 (table C.1). */
    private static final double[] WINDOW_HALF = {
        0.000000000, -0.000000477, -0.000000477, -0.000000477, -0.000000477, -0.000000477, -0.000000477, -0.000000954,
        -0.000000954, -0.000000954, -0.000000954, -0.000001431, -0.000001431, -0.000001907, -0.000001907, -0.000002384,
        -0.000002384, -0.000002861, -0.000003338, -0.000003338, -0.000003815, -0.000004292, -0.000004768, -0.000005245,
        -0.000006199, -0.000006676, -0.000007629, -0.000008106, -0.000009060, -0.000010014, -0.000011444, -0.000012398,
        -0.000013828, -0.000014782, -0.000016689, -0.000018120, -0.000019550, -0.000021458, -0.000023365, -0.000025272,
        -0.000027657, -0.000030041, -0.000032425, -0.000034809, -0.000037670, -0.000040531, -0.000043392, -0.000046253,
        -0.000049591, -0.000052929, -0.000055790, -0.000059605, -0.000062943, -0.000066280, -0.000070095, -0.000073433,
        -0.000076771, -0.000080585, -0.000083923, -0.000087261, -0.000090599, -0.000093460, -0.000096321, -0.000099182,
        0.000101566, 0.000103951, 0.000105858, 0.000107288, 0.000108242, 0.000108719, 0.000108719, 0.000108242,
        0.000106812, 0.000105381, 0.000102520, 0.000099182, 0.000095367, 0.000090122, 0.000084400, 0.000077724,
        0.000069618, 0.000060558, 0.000050545, 0.000039577, 0.000027180, 0.000013828, -0.000000954, -0.000017166,
        -0.000034332, -0.000052929, -0.000072956, -0.000093937, -0.000116348, -0.000140190, -0.000165462, -0.000191212,
        -0.000218868, -0.000247478, -0.000277042, -0.000307560, -0.000339031, -0.000371456, -0.000404358, -0.000438213,
        -0.000472546, -0.000507355, -0.000542164, -0.000576973, -0.000611782, -0.000646591, -0.000680923, -0.000714302,
        -0.000747204, -0.000779152, -0.000809669, -0.000838757, -0.000866413, -0.000891685, -0.000915051, -0.000935555,
        -0.000954151, -0.000968933, -0.000980854, -0.000989437, -0.000994205, -0.000995159, -0.000991821, -0.000983715,
        0.000971317, 0.000953674, 0.000930786, 0.000902653, 0.000868797, 0.000829220, 0.000783920, 0.000731945,
        0.000674248, 0.000610352, 0.000539303, 0.000462532, 0.000378609, 0.000288486, 0.000191689, 0.000088215,
        -0.000021458, -0.000137329, -0.000259876, -0.000388145, -0.000522137, -0.000661850, -0.000806808, -0.000956535,
        -0.001111031, -0.001269817, -0.001432419, -0.001597881, -0.001766682, -0.001937389, -0.002110004, -0.002283096,
        -0.002457142, -0.002630711, -0.002803326, -0.002974033, -0.003141880, -0.003306866, -0.003467083, -0.003622532,
        -0.003771782, -0.003914356, -0.004048824, -0.004174709, -0.004290581, -0.004395962, -0.004489899, -0.004570484,
        -0.004638195, -0.004691124, -0.004728317, -0.004748821, -0.004752159, -0.004737377, -0.004703045, -0.004649162,
        -0.004573822, -0.004477024, -0.004357815, -0.004215240, -0.004049301, -0.003858566, -0.003643036, -0.003401756,
        0.003134727, 0.002841473, 0.002521515, 0.002174854, 0.001800537, 0.001399517, 0.000971317, 0.000515938,
        0.000033379, -0.000475883, -0.001011848, -0.001573563, -0.002161503, -0.002774239, -0.003411293, -0.004072189,
        -0.004756451, -0.005462170, -0.006189346, -0.006937027, -0.007703304, -0.008487225, -0.009287834, -0.010103703,
        -0.010933399, -0.011775017, -0.012627602, -0.013489246, -0.014358521, -0.015233517, -0.016112804, -0.016994476,
        -0.017876148, -0.018756866, -0.019634247, -0.020506859, -0.021372318, -0.022228718, -0.023074150, -0.023907185,
        -0.024725437, -0.025527000, -0.026310921, -0.027073860, -0.027815342, -0.028532982, -0.029224873, -0.029890060,
        -0.030526638, -0.031132698, -0.031706810, -0.032248020, -0.032754898, -0.033225536, -0.033659935, -0.034055710,
        -0.034412861, -0.034730434, -0.035007000, -0.035242081, -0.035435200, -0.035586357, -0.035694122, -0.035758972,
        0.035780907,
    };

    private static final double[] BUTTERFLY = {
        -0.6, -0.535, -0.33, -0.185, -0.095, -0.041, -0.0142, -0.0037,
    };

    /** The window, oldest sample first. */
    private static double[] window() {
        double[] window = new double[TAPS];
        System.arraycopy(WINDOW_HALF, 0, window, 0, TAPS / 2 + 1);
        for (int i = 1; i < TAPS / 2; i++) {
            window[TAPS - i] = i % 64 == 0 ? WINDOW_HALF[i] : -WINDOW_HALF[i];
        }
        double[] reversed = new double[TAPS];
        for (int i = 0; i < TAPS; i++) reversed[i] = window[TAPS - 1 - i];
        return reversed;
    }

    /** The analysis side of the layer 3 hybrid filterbank. */
    private static final class Filterbank {
        final double[] window = window();
        final double[][] matrix = new double[BANDS][64];
        /** Window, sign and cosine of the 36-point transform, for even and odd subbands. */
        final double[][][] transform = new double[2][BLOCK][BAND_LINES];

        final double[] cs = new double[8];
        final double[] ca = new double[8];

        Filterbank() {
            for (int k = 0; k < BANDS; k++) {
                for (int u = 0; u < 64; u++) {
                    matrix[k][u] = Math.cos((2 * k + 1) * (63 - u - 16) * Math.PI / 64);
                }
            }
            for (int parity = 0; parity < 2; parity++) {
                for (int m = 0; m < BLOCK; m++) {
                    double sign = parity == 1 && m % 2 == 1 ? -1 : 1;
                    for (int i = 0; i < BAND_LINES; i++) {
                        transform[parity][m][i] =
                                sign
                                        * Math.sin(Math.PI / 36 * (m + 0.5))
                                        * Math.cos(Math.PI / 72 * ((2 * m + 19) * (2 * i + 1)))
                                        / 9;
                    }
                }
            }
            for (int i = 0; i < 8; i++) {
                double norm = Math.sqrt(1 + BUTTERFLY[i] * BUTTERFLY[i]);
                cs[i] = 1 / norm;
                ca[i] = BUTTERFLY[i] / norm;
            }
        }

        void subbands(float[] excerpt, int firstBand, double[] out, Cancelled stop) {
            double[] folded = new double[64];
            for (int p = 0; p < POSITIONS; p++) {
                if (p % 256 == 0) stop.check();
                Arrays.fill(folded, 0);
                for (int t = 0; t < TAPS; t++) folded[t & 63] += window[t] * excerpt[p + t];
                for (int b = 0; b < BANDS - firstBand; b++) {
                    double[] row = matrix[firstBand + b];
                    double sum = 0;
                    for (int u = 0; u < 64; u++) sum += row[u] * folded[u];
                    out[b * POSITIONS + p] = sum;
                }
            }
        }

        /** The coefficients of the block that starts at position q, 18 per subband. */
        void block(double[] subbands, int firstBand, int q, double[] lines, int at) {
            int count = BANDS - firstBand;
            for (int b = 0; b < count; b++) {
                int out = at + b * BAND_LINES;
                Arrays.fill(lines, out, out + BAND_LINES, 0);
                double[][] table = transform[(firstBand + b) % 2];
                for (int m = 0; m < BLOCK; m++) {
                    double sample = subbands[b * POSITIONS + q + BANDS * m];
                    double[] weights = table[m];
                    for (int i = 0; i < BAND_LINES; i++) lines[out + i] += sample * weights[i];
                }
            }
            for (int b = 1; b < count; b++) {
                for (int i = 0; i < 8; i++) {
                    int below = at + b * BAND_LINES - 1 - i;
                    int above = at + b * BAND_LINES + i;
                    double low = lines[below];
                    double high = lines[above];
                    lines[below] = low * cs[i] + high * ca[i];
                    lines[above] = high * cs[i] - low * ca[i];
                }
            }
        }
    }

    /** What the alignments add up to over excerpts, granules and signals. */
    private static final class Tally {
        // What 16-bit rounding leaves in one coefficient.
        final double noise = Math.pow(2, -15) / Math.sqrt(12) / Math.sqrt(288);
        final double latticeLevel = LATTICE_LEVEL * noise;
        final double zeroLevel = ZERO_LEVEL * noise;
        final double gate = GRANULE * Math.pow(ZERO_GATE * noise, 2);
        final double[] phaseCos = new double[1 << PHASE_BITS];
        final double[] phaseSin = new double[1 << PHASE_BITS];
        final double[] count = new double[GRANULE];
        final double[] cos = new double[GRANULE];
        final double[] sin = new double[GRANULE];
        final double[] zeros = new double[GRANULE];
        double gated;

        Tally() {
            for (int i = 0; i < phaseCos.length; i++) {
                double mantissa = 1 + (i + 0.5) / phaseCos.length;
                double angle = 2 * Math.PI * 12 * Math.log(mantissa) / Math.log(2);
                phaseCos[i] = Math.cos(angle);
                phaseSin[i] = Math.sin(angle);
            }
        }

        void add(double[] rows, int width, int latticeFrom, int zerosFrom) {
            double[] power = new double[width];
            for (int a = 0; a < GRANULE; a++) {
                int many = 0;
                double c = 0;
                double s = 0;
                for (int line = latticeFrom; line < width; line++) {
                    double size = Math.abs(rows[a * width + line]);
                    power[line] += size * size;
                    if (size >= latticeLevel) {
                        int index =
                                (int) (Double.doubleToRawLongBits(size) >>> (52 - PHASE_BITS))
                                        & (phaseCos.length - 1);
                        many++;
                        c += phaseCos[index];
                        s += phaseSin[index];
                    }
                }
                count[a] += many;
                cos[a] += c;
                sin[a] += s;
            }
            int[] loud = new int[width];
            int louds = 0;
            for (int line = Math.max(zerosFrom, latticeFrom); line < width; line++) {
                if (power[line] >= gate) loud[louds++] = line;
            }
            gated += louds;
            for (int a = 0; a < GRANULE; a++) {
                for (int i = 0; i < louds; i++) {
                    if (Math.abs(rows[a * width + loud[i]]) < zeroLevel) zeros[a]++;
                }
            }
        }
    }

    /** Where a curve over the alignments peaks and how far the peak stands out. */
    private static final class Peak {
        int at;
        final double score;
        final double ratio;

        Peak(double[] curve, double eps, double floor) {
            for (int a = 1; a < curve.length; a++) if (curve[a] > curve[at]) at = a;
            double median = Stats.median(curve.clone());
            double[] away = new double[curve.length];
            double second = 0;
            for (int a = 0; a < curve.length; a++) {
                away[a] = Math.abs(curve[a] - median);
                int distance = Math.abs(a - at);
                if (Math.min(distance, curve.length - distance) > 2) {
                    second = Math.max(second, curve[a]);
                }
            }
            score = (curve[at] - median) / (1.4826 * Stats.median(away) + floor);
            ratio = (curve[at] + eps) / Math.max(second + eps, 1e-30);
        }
    }

    private static int firstLine(double hz, int rate) {
        double line = Math.ceil(hz * 2 * GRANULE / rate - 0.5);
        return (int) Math.min(Math.max(line, 0), GRANULE);
    }

    /**
     * The excerpts to transform: free of clipping where the file allows it, from the louder half
     * of those, spread over the file, the steadiest of each stretch.
     */
    private static List<Integer> choose(List<float[]> left, List<float[]> right, float peak) {
        double clip = peak - CLIP_MARGIN;
        int[] clips = new int[left.size()];
        for (int e = 0; e < clips.length; e++) {
            for (int t = 0; t < EXCERPT; t++) {
                if (Math.abs(left.get(e)[t]) >= clip
                        || right != null && Math.abs(right.get(e)[t]) >= clip) {
                    clips[e]++;
                }
            }
        }
        int[] sorted = clips.clone();
        Arrays.sort(sorted);
        int limit = sorted[Math.min(2 * EXCERPTS, sorted.length) - 1];

        List<Integer> pool = new ArrayList<>();
        List<Double> energies = new ArrayList<>();
        List<Double> steadiness = new ArrayList<>();
        for (int e = 0; e < clips.length; e++) {
            if (clips[e] > limit) continue;
            // How much each stretch moves, by its second difference: loud bass alone brings no
            // coefficient above the lines read.
            double[] blocks = new double[LEVEL_BLOCKS];
            double loudest = 0;
            double energy = 0;
            for (int b = 0; b < LEVEL_BLOCKS; b++) {
                for (int t = b * GRANULE; t < (b + 1) * GRANULE; t++) {
                    double bend = bend(left.get(e), t);
                    if (right != null) bend = (bend + bend(right.get(e), t)) / 2;
                    blocks[b] += bend * bend;
                }
                loudest = Math.max(loudest, blocks[b]);
                energy += blocks[b];
            }
            pool.add(e);
            energies.add(energy);
            steadiness.add(loudest / Math.max(Stats.median(blocks), 1e-30));
        }
        double[] all = new double[energies.size()];
        for (int i = 0; i < all.length; i++) all[i] = energies.get(i);
        double median = Stats.median(all);
        List<Integer> kept = new ArrayList<>();
        for (int i = 0; i < pool.size(); i++) if (energies.get(i) >= median) kept.add(i);
        List<Integer> chosen = new ArrayList<>();
        if (kept.size() <= EXCERPTS) {
            for (int i : kept) chosen.add(pool.get(i));
            return chosen;
        }
        int from = 0;
        for (int group = 0; group < EXCERPTS; group++) {
            int to = from + kept.size() / EXCERPTS + (group < kept.size() % EXCERPTS ? 1 : 0);
            int best = kept.get(from);
            for (int i : kept.subList(from, to)) {
                if (steadiness.get(i) < steadiness.get(best)) best = i;
            }
            chosen.add(pool.get(best));
            from = to;
        }
        return chosen;
    }

    private static double bend(float[] samples, int t) {
        return (double) samples[t + 2] - 2.0 * samples[t + 1] + samples[t];
    }

    /**
     * Looks for the granule grid in excerpts of {@link #EXCERPT} samples; {@code right} holds the
     * same excerpts of the second channel or is null. Null when the audio brings too few loud
     * coefficients to say anything.
     */
    static Layer3Grid scan(
            List<float[]> left, List<float[]> right, float loudest, int rate, Cancelled stop) {
        int latticeLine = firstLine(LATTICE_LOW_HZ, rate);
        if (left.isEmpty() || latticeLine + BAND_LINES > GRANULE) return null;
        if (right != null && right.size() != left.size()) right = null;
        // One subband more than the lines need, as the butterfly partner of the lowest one read.
        int firstBand = Math.max(0, latticeLine / BAND_LINES - 1);
        int width = (BANDS - firstBand) * BAND_LINES;
        int latticeFrom = latticeLine - firstBand * BAND_LINES;
        int zerosFrom = firstLine(ZERO_LOW_HZ, rate) - firstBand * BAND_LINES;

        Filterbank bank = new Filterbank();
        Tally tally = new Tally();
        int channels = right == null ? 1 : 2;
        double[][] subbands = new double[channels][(BANDS - firstBand) * POSITIONS];
        double[][] rows = new double[channels][GRANULE * width];
        double[] mixed = new double[right == null ? 0 : GRANULE * width];
        for (int index : choose(left, right, loudest)) {
            bank.subbands(left.get(index), firstBand, subbands[0], stop);
            if (right != null) bank.subbands(right.get(index), firstBand, subbands[1], stop);
            for (int granule = 0; granule < GRANULES; granule++) {
                for (int c = 0; c < channels; c++) {
                    stop.check();
                    for (int step = 0; step < GRANULE; step++) {
                        int q = granule * GRANULE + step;
                        int alignment = (q + TAPS - BANDS) % GRANULE;
                        bank.block(subbands[c], firstBand, q, rows[c], alignment * width);
                    }
                    tally.add(rows[c], width, latticeFrom, zerosFrom);
                }
                if (right == null) continue;
                // Joint stereo codes some granules as mid and side: those are on the lattice only
                // in the sum and the difference.
                for (int sign = 1; sign >= -1; sign -= 2) {
                    for (int i = 0; i < mixed.length; i++) {
                        mixed[i] = (rows[0][i] + sign * rows[1][i]) / 2;
                    }
                    tally.add(mixed, width, latticeFrom, zerosFrom);
                }
            }
        }

        int signals = right == null ? 1 : 4;
        if (Stats.median(tally.count.clone()) < MIN_LATTICE_COUNT * signals) return null;
        double gated = Math.max(tally.gated, 1);
        double[] lengths = new double[GRANULE];
        double[] shares = new double[GRANULE];
        for (int a = 0; a < GRANULE; a++) {
            lengths[a] = Math.hypot(tally.cos[a], tally.sin[a]) / Math.max(tally.count[a], 1);
            shares[a] = tally.zeros[a] / gated;
        }
        Peak lattice = new Peak(lengths, 0, 1e-9);
        Peak zeros = new Peak(shares, 1e-3, 1 / gated);
        boolean agree = zeros.at == lattice.at;
        Layer3Grid grid = new Layer3Grid();
        grid.score = lattice.score;
        grid.ratio = lattice.ratio;
        grid.found = agree && lattice.ratio >= FOUND_RATIO && lattice.score >= FOUND_SCORE;
        grid.suspected =
                !grid.found
                        && (lattice.ratio >= HINT_RATIO && lattice.score >= HINT_SCORE
                                || agree && zeros.ratio >= HINT_RATIO && zeros.score >= HINT_SCORE);
        return grid;
    }
}
