// From Mornye (rust_backend/crates/core/src/media/hires.rs, hires/evidence.rs
// and hires/inspect.rs), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: written in Java,
// only the inspection of a whole file, and fed by NocTune's own decoder.
package com.nischalpandey.noctune.analysis;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Reads every sample of a lossless file once and reports on its integrity, its real bit depth,
 * its frequency range and any trace of a lossy source.
 *
 * <p>Each finding says how far it reaches. Finding nothing is reported as that: a lossy file at a
 * high bitrate can leave no trace this can see.
 */
public final class HiResInspector {
    private static final double NOISE_FLOOR_DB = -80;
    private static final double HIRES_CUTOFF_HZ = 28000;
    private static final int MAX_STFT_FRAMES = 6000;
    private static final int CURVE_POINTS = 160;
    private static final int[] SOURCE_RATES = {44100, 48000};
    private static final int[][] RATE_FAMILIES = {
        {44100, 88200, 176400, 352800}, {48000, 96000, 192000, 384000},
    };

    /** Quiet samples, as 24-bit values, whose spacing the bit-depth audit maps. */
    private static final int LOW_LEVEL = 1 << 15;

    private static final int CELL = 256;
    private static final double MIN_EXPECTED_VALUES = 8192;
    private static final double COARSE_STEP = 4;

    /** Excerpts start a whole number of frames apart for every transform looked for. */
    private static final int EXCERPT_ALIGN = 9216;

    private static final int EXCERPT_CANDIDATES = 40;
    private static final int EXCERPTS_SCANNED = 10;
    private static final double GRID_SCORE = 12;
    private static final double GRID_RATIO = 1.25;

    private final int rate;
    private final int bits;
    private final long declaredFrames;
    private final boolean exactLength;
    private final byte[] storedMd5;
    private final MessageDigest md5;
    private byte[] md5Buffer = new byte[0];
    private final Channel[] channels;
    private final double scale;
    private long frames;

    // ---- The spectrum plan ----

    private final int nFft;
    private final int hop;
    private final double[] window;
    private double windowPower;
    private final int bandLow;
    private final int bandHigh;
    private final List<int[]> musicBands = new ArrayList<>();
    private final Fft fft;
    private final double[] re;
    private final double[] im;
    private final double[] power;
    private final double[] unused;
    private final double[] band;

    /**
     * @param bits bits per sample the file declares; 0 for floating point
     * @param declaredFrames the length the file declares; 0 when it does not
     * @param exactLength false when that length is only a duration, rounded
     * @param storedMd5 the checksum of the audio, or null when the format stores none
     */
    public HiResInspector(
            int rate,
            int channels,
            int bits,
            long declaredFrames,
            boolean exactLength,
            byte[] storedMd5) {
        this.rate = rate;
        this.bits = bits;
        this.declaredFrames = declaredFrames;
        this.exactLength = exactLength;
        this.storedMd5 = storedMd5;
        scale = Math.pow(2, bits - 1);
        try {
            md5 = storedMd5 != null && exact() ? MessageDigest.getInstance("MD5") : null;
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
        int size = 4096;
        while (size > 256 && declaredFrames > 0 && size > declaredFrames) size /= 2;
        nFft = size;
        hop = (int) Math.max(nFft / 4, declaredFrames / MAX_STFT_FRAMES);
        window = new double[nFft];
        for (int i = 0; i < nFft; i++) {
            window[i] = 0.5 - 0.5 * Math.cos(2 * Math.PI * i / nFft);
            windowPower += window[i] * window[i];
        }
        double binHz = (double) rate / nFft;
        bandLow = (int) Math.ceil(500 / binHz);
        bandHigh = Math.min((int) (20000 / binHz), nFft / 2);
        double nyquist = rate / 2.0;
        if (nyquist > 24000) {
            for (double low = 16000; low + 1000 <= nyquist; low += 1000) {
                int first = (int) Math.ceil(low / binHz);
                int last = Math.min((int) Math.ceil((low + 1000) / binHz), nFft / 2 + 1);
                if (last > first) musicBands.add(new int[] {first, last});
            }
        }
        fft = new Fft(nFft);
        re = new double[nFft];
        im = new double[nFft];
        power = new double[nFft / 2 + 1];
        unused = new double[nFft / 2 + 1];
        band = new double[Math.max(0, bandHigh - bandLow + 1)];
        this.channels = new Channel[channels];
        for (int c = 0; c < channels; c++) this.channels[c] = new Channel(c < 2);
    }

    /** Whole numbers are only known up to the 24 bits a float holds exactly. */
    private boolean exact() {
        return bits > 0 && bits <= 24;
    }

    /** Adds {@code count} frames of interleaved samples. */
    public void push(float[] samples, int count) {
        for (int c = 0; c < channels.length; c++) channels[c].push(samples, c, count);
        if (md5 != null) digest(samples, count);
        frames += count;
    }

    /** The checksum covers the samples interleaved, each in whole bytes, little-endian. */
    private void digest(float[] samples, int count) {
        int bytes = (bits + 7) / 8;
        int total = count * channels.length;
        if (md5Buffer.length < total * bytes) md5Buffer = new byte[total * bytes];
        for (int i = 0, at = 0; i < total; i++) {
            int value = (int) Math.rint(samples[i] * scale);
            for (int b = 0; b < bytes; b++, value >>= 8) md5Buffer[at++] = (byte) value;
        }
        md5.update(md5Buffer, 0, total * bytes);
    }

    // ---- What one channel gathers ----

    private final class Channel {
        long count;
        boolean nonSilent;

        final float[] signal = new float[nFft];
        int cursor;
        int untilFrame = nFft;
        long stftFrames;
        final double[] avgMagnitude = new double[nFft / 2 + 1];
        /** Mean and median power of each frame. */
        final List<double[]> levels = new ArrayList<>();
        final List<List<Double>> musicLevels = new ArrayList<>();

        int orBits;
        int before;
        int last;
        /**
         * Per upsampling ratio, per position in it: second differences by their size, then how
         * many samples there were, then how many moved.
         */
        final List<long[][]> ratios = new ArrayList<>();

        final long[] seen = new long[2 * LOW_LEVEL / 64];
        final long[] cellSamples = new long[2 * LOW_LEVEL / CELL];
        final long[] lowBytes = new long[256];
        float loudest;

        final List<float[]> excerpts = new ArrayList<>();
        long excerptStride;
        int excerptCount;

        Channel(boolean capture) {
            for (int i = 0; i < musicBands.size(); i++) musicLevels.add(new ArrayList<>());
            for (int source : SOURCE_RATES) {
                int ratio = rate / source;
                if (exact() && rate % source == 0 && ratio >= 2 && ratio <= 8) {
                    ratios.add(new long[ratio][35]);
                }
            }
            long span = declaredFrames - Layer3Grid.EXCERPT;
            if (capture && span >= 0) {
                excerptCount = (int) Math.min(span / EXCERPT_ALIGN + 1, EXCERPT_CANDIDATES);
                excerptStride =
                        span / (Math.max(excerptCount, 2) - 1) / EXCERPT_ALIGN * EXCERPT_ALIGN;
            }
        }

        void push(float[] samples, int offset, int many) {
            for (int i = 0, from = offset; i < many; i++, from += channels.length) {
                float sample = samples[from];
                float size = Math.abs(sample);
                if (size > 1e-9) nonSilent = true;
                if (size > loudest) loudest = size;
                if (exact()) integer((int) Math.rint(sample * scale));
                signal[cursor] = sample;
                if (++cursor == nFft) cursor = 0;
                if (--untilFrame == 0) {
                    untilFrame = hop;
                    spectrum();
                }
                if (excerptCount > 0) capture(sample);
                count++;
            }
        }

        private void integer(int value) {
            orBits |= value;
            if (!ratios.isEmpty()) {
                if (count >= 2) {
                    long bend = Math.abs((long) before - 2L * last + value) - 1;
                    int bucket = bend > 0 ? 63 - Long.numberOfLeadingZeros(bend) : -1;
                    for (long[][] positions : ratios) {
                        long[] state = positions[(int) ((count - 1) % positions.length)];
                        state[33]++;
                        if (last != before) state[34]++;
                        if (bucket >= 0) state[bucket]++;
                    }
                }
                before = last;
                last = value;
            }
            if (bits != 24) return;
            if (value != 0 && value >= -LOW_LEVEL && value < LOW_LEVEL) {
                int slot = value + LOW_LEVEL;
                seen[slot >> 6] |= 1L << (slot & 63);
                cellSamples[slot / CELL]++;
            }
            // Near silence every value is near the 16-bit grid.
            if (Math.abs(value) >= 128) lowBytes[value & 0xFF]++;
        }

        private void capture(float sample) {
            int index =
                    excerptStride == 0
                            ? 0
                            : (int) Math.min(count / excerptStride, excerptCount - 1);
            long at = count - index * excerptStride;
            if (at >= Layer3Grid.EXCERPT) return;
            if (at == 0) excerpts.add(new float[Layer3Grid.EXCERPT]);
            excerpts.get(index)[(int) at] = sample;
        }

        /** The excerpts that were read to their end. */
        List<float[]> complete() {
            List<float[]> whole = new ArrayList<>(excerpts);
            if (!whole.isEmpty()
                    && count < (whole.size() - 1) * excerptStride + Layer3Grid.EXCERPT) {
                whole.remove(whole.size() - 1);
            }
            return whole;
        }

        private void spectrum() {
            stftFrames++;
            boolean silent = true;
            for (int i = 0; i < nFft; i++) {
                float sample = signal[(cursor + i) & (nFft - 1)];
                if (sample != 0) silent = false;
                re[i] = sample * window[i];
                im[i] = 0;
            }
            if (silent) return;
            fft.powers(re, im, power, unused);
            for (int k = 0; k < power.length; k++) avgMagnitude[k] += Math.sqrt(power[k]);
            if (bandHigh <= bandLow) return;
            double sum = 0;
            for (int k = bandLow; k <= bandHigh; k++) {
                band[k - bandLow] = power[k];
                sum += power[k];
            }
            if (sum == 0) return;
            levels.add(new double[] {sum / band.length, Stats.median(band)});
            for (int i = 0; i < musicBands.size(); i++) {
                int[] edges = musicBands.get(i);
                double total = 0;
                for (int k = edges[0]; k < edges[1]; k++) total += power[k];
                double mean = total / (edges[1] - edges[0]);
                musicLevels.get(i).add(10 * Math.log10(Math.max(mean, 1e-30)));
            }
        }

        /** The white noise the quietest frames could hold, or NaN when none qualified. */
        double quietFloor() {
            if (levels.isEmpty()) return Double.NaN;
            levels.sort((a, b) -> Double.compare(a[0], b[0]));
            double[] estimates = new double[Math.max(1, (int) (levels.size() * 0.1))];
            for (int i = 0; i < estimates.length; i++) {
                estimates[i] = levels.get(i)[1] / Math.log(2) / windowPower;
            }
            return Stats.median(estimates);
        }

        /** How far the level of each 1 kHz band from 16 kHz up swings over the track. */
        double[] musicSpreads() {
            double[] spreads = new double[musicLevels.size()];
            for (int i = 0; i < spreads.length; i++) {
                List<Double> all = musicLevels.get(i);
                if (all.size() < 2) return new double[0];
                double[] sorted = new double[all.size()];
                for (int j = 0; j < sorted.length; j++) sorted[j] = all.get(j);
                Arrays.sort(sorted);
                spreads[i] = Stats.percentile(sorted, 0.95) - Stats.percentile(sorted, 0.05);
            }
            return spreads;
        }

        /** The exact fingerprint of upsampling by a whole ratio, or nothing. */
        String artifact() {
            if (orBits == 0 || count < 4) return "";
            int first = Integer.numberOfTrailingZeros(orBits) + 1;
            for (long[][] positions : ratios) {
                long all = 0;
                long moves = 0;
                long bends = 0;
                long[] each = new long[positions.length];
                for (int p = 0; p < positions.length; p++) {
                    all += positions[p][33];
                    moves += positions[p][34];
                    for (int b = first; b < 33; b++) each[p] += positions[p][b];
                    bends += each[p];
                }
                for (int p = 0; p < positions.length; p++) {
                    double most = (all - positions[p][33]) * 0.001;
                    if (positions[p][34] >= 1000 && moves - positions[p][34] <= most) {
                        return "sample_hold";
                    }
                    if (each[p] >= 1000 && bends - each[p] <= most) return "linear_interpolation";
                }
            }
            return "";
        }

        /**
         * Spacing of the quiet values in 24-bit steps: the one at which as many samples as each
         * cell received would leave as many distinct values as were seen. NaN when too few were.
         */
        double step() {
            long distinct = 0;
            for (long word : seen) distinct += Long.bitCount(word);
            if (expected(1) < MIN_EXPECTED_VALUES) return Double.NaN;
            double fine = 1;
            double coarse = 2.0 * LOW_LEVEL;
            for (int i = 0; i < 40; i++) {
                double middle = Math.sqrt(fine * coarse);
                if (expected(middle) > distinct) fine = middle;
                else coarse = middle;
            }
            return fine;
        }

        private double expected(double step) {
            double values = CELL / step;
            double sum = 0;
            for (long samples : cellSamples) sum += values * (1 - Math.exp(-samples / values));
            return sum;
        }

        /** Whether the samples sit on the 16-bit grid; null when too few were loud enough. */
        Boolean near16Bit() {
            long total = 0;
            long near = 0;
            for (int b = 0; b < 256; b++) {
                total += lowBytes[b];
                if (Math.min(b, 256 - b) <= 8) near += lowBytes[b];
            }
            return total < 100000 ? null : near >= total * 0.9;
        }
    }

    // ---- The verdicts ----

    private String verdict = "inconclusive";
    private String confidence = "";
    private String artifact = "";
    private double cutoffHz;
    private double brickwallHz;
    private double musicCutoffHz;
    private boolean ultrasonicNoiseOnly;
    private int usefulRate;
    private int usedBits;
    private double lowpassHz;
    private double lowpassDrop;
    private String lowpassClass = "none";

    /** What was found, with the keys the Dart side reads. */
    public Map<String, Object> finish(boolean decodeFailed, Cancelled stop) {
        if (frames == 0) throw new IllegalStateException("no audio was decoded");
        usefulRate = rate;
        double[] spectrum = conclude();
        Map<String, Object> lossy = new HashMap<>();
        lossy.put("status", "not_checked");
        Map<String, Object> curve = new HashMap<>();
        if (spectrum != null) {
            lowpass(spectrum);
            curve.put("step_hz", rate / 2.0 / Math.min(CURVE_POINTS, spectrum.length));
            curve.put("db", curve(spectrum));
            lossy = lossy(stop);
        }
        Map<String, Object> integrity = integrity(decodeFailed);
        Map<String, Object> depth = bitDepth();
        Map<String, Object> bandwidth = new HashMap<>();
        bandwidth.put("lowpass_hz", lowpassHz);
        bandwidth.put("lowpass_drop_db", lowpassDrop);
        bandwidth.put("lowpass_class", lowpassClass);
        Map<String, Object> report = new HashMap<>();
        report.put("grade", grade(integrity, depth, lossy));
        report.put("integrity", integrity);
        report.put("bit_depth", depth);
        report.put("bandwidth", bandwidth);
        report.put("lossy", lossy);
        report.put("spectrum", curve);
        Map<String, Object> result = new HashMap<>();
        result.put("verdict", verdict);
        result.put("confidence", confidence);
        result.put("declared_sample_rate", rate);
        result.put("total_duration_s", (double) Math.max(declaredFrames, frames) / rate);
        result.put("cutoff_frequency_hz", cutoffHz);
        result.put("brickwall_hz", brickwallHz);
        result.put("declared_bit_depth", bits);
        result.put("effective_bit_depth", usedBits);
        result.put("upsampling_artifact", artifact);
        result.put("music_cutoff_hz", musicCutoffHz);
        result.put("ultrasonic_noise_only", ultrasonicNoiseOnly);
        result.put("useful_sample_rate", usefulRate);
        result.put("report", report);
        return result;
    }

    /** Judges the claims; gives the spectrum in dB below its peak, or null for silence. */
    private double[] conclude() {
        boolean byRate = rate > 48000;
        double[] average = null;
        double[] spreads = null;
        boolean floorsAt16Bit = true;
        String common = null;
        int or = 0;
        for (Channel channel : channels) {
            or |= channel.orBits;
            if (!channel.nonSilent || channel.stftFrames == 0) continue;
            double[] own = channel.avgMagnitude;
            for (int k = 0; k < own.length; k++) own[k] /= channel.stftFrames;
            double vs16 = vs16Bit(channel.quietFloor());
            floorsAt16Bit &= vs16 >= -6 && vs16 <= 20;
            if (byRate) {
                // A pattern in one channel must not implicate full-resolution content in another.
                String found = channel.artifact();
                common = common == null || common.equals(found) ? found : "";
            }
            double[] ownSpreads = channel.musicSpreads();
            if (average == null) {
                average = own;
                spreads = ownSpreads;
                continue;
            }
            for (int k = 0; k < own.length; k++) average[k] = Math.max(average[k], own[k]);
            for (int i = 0; i < Math.min(spreads.length, ownSpreads.length); i++) {
                spreads[i] = Math.max(spreads[i], ownSpreads[i]);
            }
        }
        if (average == null) return null;
        double peak = 0;
        for (double value : average) peak = Math.max(peak, value);
        if (peak <= 0) return null;
        double[] db = new double[average.length];
        for (int k = 0; k < db.length; k++) {
            db[k] = 20 * Math.log10(Math.max(average[k], 1e-30) / peak);
        }
        for (int k = db.length - 1; k >= 0 && cutoffHz == 0; k--) {
            if (db[k] > NOISE_FLOOR_DB) cutoffHz = (double) k * rate / nFft;
        }
        // Digital silence carries no bits at all, which is no padding.
        if (exact() && or != 0) usedBits = Math.max(0, bits - Integer.numberOfTrailingZeros(or));

        boolean byDepth = bits > 16;
        if (byRate) {
            musicCutoffHz = musicCutoff(spreads, db);
            if (musicCutoffHz > 0 && cutoffHz - musicCutoffHz >= 8000) {
                ultrasonicNoiseOnly = true;
                usefulRate = usefulRate(musicCutoffHz);
            }
            // A resampler's cliff at 22.05 or 24 kHz betrays a 44.1 or 48 kHz source even when a
            // weak stopband leaves a flat plateau above it that reads as content.
            brickwallHz = brickwall(db);
        }
        boolean limited = byRate && cutoffHz < HIRES_CUTOFF_HZ || brickwallHz > 0;
        boolean fakeDepth = byDepth && usedBits > 0 && usedBits <= 16;
        artifact = common == null ? "" : common;
        // Imaging puts content back above 22 kHz, so such a file can pass the cutoff test.
        if (byRate && artifact.isEmpty() && imaging(db)) artifact = "imaging";
        boolean likelyUpsampled = brickwallHz > 0 && floorsAt16Bit;
        if (!byRate && !byDepth) {
            verdict = "standard_definition";
        } else if (likelyUpsampled || fakeDepth || !artifact.isEmpty()) {
            verdict = "fake_hires";
            boolean certain =
                    fakeDepth
                            || artifact.equals("sample_hold")
                            || artifact.equals("linear_interpolation");
            confidence = certain ? "certain" : "likely";
        } else {
            verdict = limited ? "band_limited" : "genuine_hires";
        }
        return db;
    }

    /** A noise floor against flat 16-bit quantization noise, in dB; NaN when not measured. */
    private static double vs16Bit(double floor) {
        if (Double.isNaN(floor) || floor <= 0) return Double.NaN;
        double lsb = Math.pow(2, -15);
        return 10 * Math.log10(floor / (lsb * lsb / 12));
    }

    /** The bins between two frequencies, both included. */
    private double[] bins(double[] db, double lowHz, double highHz) {
        double binHz = (double) rate / nFft;
        int low = (int) Math.max(0, Math.ceil(lowHz / binHz));
        int high = Math.min((int) (highHz / binHz), db.length - 1);
        return high < low ? new double[0] : Arrays.copyOfRange(db, low, high + 1);
    }

    private static double mean(double[] values) {
        double sum = 0;
        for (double value : values) sum += value;
        return sum / values.length;
    }

    /** Upper edge of the last contiguous 1 kHz band from 16 kHz up that moves with the music. */
    private double musicCutoff(double[] spreads, double[] db) {
        double cutoff = 0;
        for (int i = 0; i < spreads.length; i++) {
            double low = 16000 + i * 1000.0;
            double[] band = bins(db, low, low + 1000);
            if (band.length == 0 || spreads[i] < 10 || mean(band) <= NOISE_FLOOR_DB) break;
            cutoff = low + 1000;
        }
        return cutoff;
    }

    /** The lowest standard rate of the file's family that holds all the music. */
    private int usefulRate(double cutoff) {
        for (int[] family : RATE_FAMILIES) {
            if (rate % family[0] != 0) continue;
            for (int standard : family) {
                if (standard >= rate) break;
                if (standard / 2.0 >= cutoff) return standard;
            }
        }
        return rate;
    }

    /**
     * The source Nyquist (22050 or 24000 Hz) at which the spectrum stays flat right up to the
     * edge and then falls off a cliff, the shape a resampler leaves. 0 if neither.
     */
    private double brickwall(double[] db) {
        double best = 0;
        double bestDrop = Double.POSITIVE_INFINITY;
        for (int source : SOURCE_RATES) {
            double edge = source / 2.0;
            if (edge + 5000 > rate / 2.0) continue;
            double[] pass = bins(db, edge - 8000, edge - 5000);
            double[] below = bins(db, edge - 2500, edge - 500);
            double[] above = bins(db, edge + 2500, edge + 5000);
            if (pass.length == 0 || below.length == 0 || above.length == 0) continue;
            double level = Stats.median(below);
            double drop = Stats.median(pass) - level;
            double cliff = level - Stats.median(above);
            if (level <= NOISE_FLOOR_DB || drop > 20 || cliff < 40) continue;
            boolean flat = drop <= 6;
            boolean bestFlat = bestDrop <= 6;
            if (best == 0
                    || flat && (!bestFlat || edge > best)
                    || !flat && !bestFlat && drop < bestDrop) {
                best = edge;
                bestDrop = drop;
            }
        }
        return best;
    }

    /** Whether the band above a source Nyquist mirrors the band below it. */
    private boolean imaging(double[] db) {
        double binHz = (double) rate / nFft;
        for (int source : SOURCE_RATES) {
            double low = source / 2.0 + 500;
            double high = Math.min(source - 500.0, rate / 2.0 - 500);
            if (high - low < 2000) continue;
            List<double[]> pairs = new ArrayList<>();
            double sum = 0;
            for (int k = (int) Math.ceil(low / binHz); k * binHz <= high; k++) {
                long mirror = Math.round((source - k * binHz) / binHz);
                if (k < db.length && mirror >= 0 && mirror < db.length) {
                    pairs.add(new double[] {db[k], db[(int) mirror]});
                    sum += db[k];
                }
            }
            if (pairs.size() < 16 || sum / pairs.size() <= NOISE_FLOOR_DB) continue;
            if (correlation(pairs) >= 0.9) return true;
        }
        return false;
    }

    private static double correlation(List<double[]> pairs) {
        double a = 0;
        double b = 0;
        for (double[] pair : pairs) {
            a += pair[0] / pairs.size();
            b += pair[1] / pairs.size();
        }
        double both = 0;
        double left = 0;
        double right = 0;
        for (double[] pair : pairs) {
            both += (pair[0] - a) * (pair[1] - b);
            left += (pair[0] - a) * (pair[0] - a);
            right += (pair[1] - b) * (pair[1] - b);
        }
        return left == 0 || right == 0 ? 0 : both / Math.sqrt(left * right);
    }

    /** The largest step down in the spectrum, from 9 kHz up, after which it stays down. */
    private void lowpass(double[] db) {
        double nyquist = rate / 2.0;
        double bestEdge = 0;
        double bestDrop = 0;
        for (double edge = 9000; edge + 1200 < nyquist; edge += 100) {
            double before = level(db, edge - 1000, edge - 200);
            double after = level(db, edge + 400, edge + 1200);
            // Nothing above may come back to within 12 dB of the level before.
            double rest =
                    edge + 1500 < nyquist - 100
                            ? level(db, edge + 1200, Math.min(nyquist - 100, edge + 4000))
                            : after;
            if (before - after > bestDrop && (Double.isNaN(rest) || rest <= before - 12)) {
                bestEdge = edge;
                bestDrop = before - after;
            }
        }
        if (bestDrop < 18) return;
        lowpassHz = bestEdge;
        lowpassDrop = Math.round(bestDrop * 10) / 10.0;
        if (bestEdge <= 17000) lowpassClass = "low";
        else if (bestEdge <= 19300) lowpassClass = "medium";
        else if (bestEdge <= 20250 || rate >= 48000 && bestEdge <= 20600) lowpassClass = "high";
        else if (rate > 48000 && bestEdge < 25000) lowpassClass = "source_rate";
        else if (bestEdge >= nyquist * 0.9) lowpassClass = "format";
    }

    private double level(double[] db, double low, double high) {
        double binHz = (double) rate / nFft;
        int first = (int) (low / binHz);
        int last = Math.min((int) (high / binHz) + 1, db.length);
        return last <= first ? Double.NaN : Stats.median(Arrays.copyOfRange(db, first, last));
    }

    /** The loudest level of each stretch of the spectrum, for drawing. */
    private static double[] curve(double[] db) {
        double[] points = new double[Math.min(CURVE_POINTS, db.length)];
        for (int p = 0; p < points.length; p++) {
            int first = p * db.length / points.length;
            int last = Math.max((p + 1) * db.length / points.length, first + 1);
            double loudest = -140;
            for (int k = first; k < last; k++) loudest = Math.max(loudest, db[k]);
            points[p] = Math.round(loudest * 10) / 10.0;
        }
        return points;
    }

    private Map<String, Object> integrity(boolean decodeFailed) {
        Map<String, Object> integrity = new HashMap<>();
        boolean stored = false;
        boolean matches = false;
        if (md5 != null) {
            byte[] computed = md5.digest();
            integrity.put("computed_md5", hex(computed));
            for (byte value : storedMd5) stored |= value != 0;
            matches = Arrays.equals(computed, storedMd5);
        }
        long missing = declaredFrames > 0 ? Math.abs(declaredFrames - frames) : 0;
        integrity.put("declared_frames", missing > 0 ? declaredFrames : frames);
        integrity.put("decoded_frames", frames);
        String status;
        if (decodeFailed) status = "decode_error";
        else if (missing > (exactLength ? 0 : rate / 2)) status = "length_mismatch";
        else if (!stored) status = "unverified";
        else status = matches ? "verified" : "checksum_mismatch";
        integrity.put("status", status);
        return integrity;
    }

    private static String hex(byte[] bytes) {
        StringBuilder text = new StringBuilder();
        for (byte value : bytes) text.append(String.format("%02x", value));
        return text.toString();
    }

    private Map<String, Object> bitDepth() {
        // The finest channel speaks for the file: a silent or duplicated channel must not hide
        // real resolution in another.
        double step = Double.NaN;
        int judged = 0;
        boolean near = true;
        for (Channel channel : channels) {
            double own = channel.step();
            if (!Double.isNaN(own)) step = Double.isNaN(step) ? own : Math.min(step, own);
            Boolean sixteen = channel.near16Bit();
            if (sixteen == null) continue;
            judged++;
            near &= sixteen;
        }
        String status;
        double resolution = 0;
        if (bits == 0) {
            status = "float";
        } else if (usedBits > 0 && usedBits < bits) {
            status = "padded";
            resolution = usedBits;
        } else if (bits < 24) {
            status = usedBits == 0 ? "unmeasured" : "full";
            resolution = usedBits;
        } else if (judged > 0 && near) {
            status = "near_16bit";
            resolution = 16;
        } else if (!Double.isNaN(step)) {
            double fine = 24 - Math.log(Math.max(step, 1)) / Math.log(2);
            status = step >= COARSE_STEP ? "coarse" : "full";
            resolution = step >= COARSE_STEP ? Math.round(Math.max(1, fine) * 10) / 10.0 : 24;
        } else {
            status = "unmeasured";
        }
        Map<String, Object> depth = new HashMap<>();
        depth.put("status", status);
        depth.put("resolution_bits", resolution);
        return depth;
    }

    /** How far a peak stands out against what a grid must show: 1 is enough. */
    private static double strength(double score, double ratio, double needScore, double needRatio) {
        return Math.min(score / needScore, (ratio - 1) / (needRatio - 1));
    }

    private Map<String, Object> lossy(Cancelled stop) {
        boolean suspectLowpass =
                lowpassDrop >= 25 && (lowpassClass.equals("low") || lowpassClass.equals("medium"));
        Map<String, Object> lossy = new HashMap<>();
        lossy.put("status", suspectLowpass ? "suspected" : "not_checked");
        // Above 48 kHz a grid, if any, no longer falls on whole samples.
        if (rate > 48000) return lossy;
        List<float[]> left = channels[0].complete();
        if (left.isEmpty()) return lossy;
        List<float[]> right = channels.length > 1 ? channels[1].complete() : null;

        // Above a low-pass there is nothing but zeros, at every alignment alike.
        double high = Math.min(20000, rate / 2.0 - 500);
        if (lowpassDrop >= 25) high = Math.min(high, lowpassHz - 500);
        double low = high < 10000 ? high / 2 : 8000;
        int depth = usedBits > 0 ? usedBits : bits > 0 ? bits : 24;
        double lsb = Math.pow(2, 1 - Math.min(depth, 32));
        // What rounding noise alone puts into one coefficient, four times over.
        double noise = 4 * lsb / Math.sqrt(12) * Math.sqrt(FrameGrid.SIZE / 4.0);

        FrameGrid lapped = null;
        double lappedStrength = Double.NEGATIVE_INFINITY;
        for (double[][] signal : signals(left, right)) {
            FrameGrid grid = FrameGrid.scan(signal, rate, low, high, noise, stop);
            if (grid == null) continue;
            double strength = strength(grid.score, grid.ratio, GRID_SCORE, GRID_RATIO);
            if (strength > lappedStrength) {
                lapped = grid;
                lappedStrength = strength;
            }
        }
        float loudest = channels[0].loudest;
        if (channels.length > 1) loudest = Math.max(loudest, channels[1].loudest);
        Layer3Grid layer3 = Layer3Grid.scan(left, right, loudest, rate, stop);
        if (lapped == null && layer3 == null) return lossy;
        if (!suspectLowpass) lossy.put("status", "not_found");

        double layer3Strength =
                layer3 == null
                        ? Double.NEGATIVE_INFINITY
                        : strength(
                                layer3.score,
                                layer3.ratio,
                                Layer3Grid.FOUND_SCORE,
                                Layer3Grid.FOUND_RATIO);
        boolean lappedFound = lapped != null && lappedStrength >= 1;
        boolean layer3Found = layer3 != null && layer3.found;
        boolean mp3;
        if (lappedFound || layer3Found) {
            mp3 = layer3Found && (!lappedFound || layer3Strength >= lappedStrength);
            lossy.put("status", "found");
        } else if (layer3 != null && layer3.suspected) {
            mp3 = true;
            lossy.put("status", "suspected");
        } else {
            // Nothing found: show how close the nearest miss came.
            mp3 = lapped == null || layer3Strength > lappedStrength;
        }
        if (lappedFound || layer3 != null && (layer3.found || layer3.suspected)) {
            lossy.put("family", mp3 ? "mp3" : lapped.vorbis ? "vorbis" : "aac");
            lossy.put("frame_samples", mp3 ? Layer3Grid.GRANULE : FrameGrid.HOP);
        }
        lossy.put("score", Math.round((mp3 ? layer3.score : lapped.score) * 10) / 10.0);
        lossy.put("found_score", mp3 ? Layer3Grid.FOUND_SCORE : GRID_SCORE);
        return lossy;
    }

    /**
     * The signals a codec's grid shows in: the first channel and, for stereo, half the difference
     * of the first two, which joint stereo codes on its own. Only from the louder half.
     */
    private static List<double[][]> signals(List<float[]> left, List<float[]> right) {
        List<double[]> energy = new ArrayList<>();
        for (int e = 0; e < left.size(); e++) {
            float[] samples = left.get(e);
            double moved = 0;
            for (int t = 1; t < samples.length; t++) {
                double step = samples[t] - samples[t - 1];
                moved += step * step;
            }
            energy.add(new double[] {moved, e});
        }
        energy.sort((a, b) -> Double.compare(b[0], a[0]));
        int[] louder = new int[(energy.size() + 1) / 2];
        for (int i = 0; i < louder.length; i++) louder[i] = (int) energy.get(i)[1];
        Arrays.sort(louder);
        int count = Math.min(EXCERPTS_SCANNED, louder.length);
        double[][] first = new double[count][Layer3Grid.EXCERPT];
        double[][] side = new double[count][Layer3Grid.EXCERPT];
        for (int i = 0; i < count; i++) {
            int from = louder[i * (louder.length - 1) / Math.max(count - 1, 1)];
            for (int t = 0; t < Layer3Grid.EXCERPT; t++) {
                first[i][t] = left.get(from)[t];
                if (right != null) {
                    side[i][t] = ((double) left.get(from)[t] - right.get(from)[t]) / 2;
                }
            }
        }
        List<double[][]> signals = new ArrayList<>();
        signals.add(first);
        if (right != null) signals.add(side);
        return signals;
    }

    /** The one-word outcome; the sections say why. */
    private String grade(
            Map<String, Object> integrity, Map<String, Object> depth, Map<String, Object> lossy) {
        Object whole = integrity.get("status");
        if (!whole.equals("verified") && !whole.equals("unverified")) return "corrupt";
        if (lossy.get("status").equals("found")) return "lossy";
        if (verdict.equals("fake_hires")) return "upscaled";
        boolean reduced =
                depth.get("status").equals("near_16bit")
                        || depth.get("status").equals("coarse")
                                && (double) depth.get("resolution_bits") <= 17;
        if (lossy.get("status").equals("suspected") || reduced) return "suspect";
        if (verdict.equals("inconclusive")) return "inconclusive";
        return verdict.equals("band_limited") ? "limited" : "clean";
    }
}
