package com.nischalpandey.noctune.convert;

import java.io.Closeable;
import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;

/** Writes samples of up to 24 bits to a FLAC file, exactly as they are (RFC 9639). */
public final class FlacEncoder implements Closeable {
    private static final int BLOCK = 4096;
    private static final int MAX_ORDER = 8;
    private static final int MAX_PARTITIONS = 6;
    private static final int[] CRC8 = table(0x07, 8);
    private static final int[] CRC16 = table(0x8005, 16);

    private final RandomAccessFile file;
    private final int rate;
    private final int channels;
    private final int bits;
    private final int[][] block;
    private final MessageDigest md5;
    private final byte[] raw;
    private final double[] window = new double[BLOCK];

    private boolean closed;
    private int filled;
    private long frames;
    private int number;
    private int smallest = Integer.MAX_VALUE;
    private int largest;

    // The frame being written, bit by bit.
    private byte[] out = new byte[1 << 17];
    private int length;
    private long held;
    private int heldBits;

    public FlacEncoder(File target, int rate, int channels, int bits) throws IOException {
        this.rate = rate;
        this.channels = channels;
        this.bits = bits;
        block = new int[channels][BLOCK];
        raw = new byte[BLOCK * channels * ((bits + 7) / 8)];
        try {
            md5 = MessageDigest.getInstance("MD5");
        } catch (NoSuchAlgorithmException e) {
            throw new IOException(e);
        }
        file = new RandomAccessFile(target, "rw");
        file.setLength(0);
        file.write(new byte[42]);
    }

    /** Takes interleaved samples between -1 and 1. */
    public void push(float[] samples, int count) throws IOException {
        int scale = 1 << (bits - 1);
        for (int frame = 0; frame < count; frame++) {
            for (int c = 0; c < channels; c++) {
                int value = Math.round(samples[frame * channels + c] * scale);
                block[c][filled] = Math.max(-scale, Math.min(scale - 1, value));
            }
            if (++filled == BLOCK) writeBlock();
        }
    }

    /** Writes what is left, and what is only known at the end. */
    @Override
    public void close() throws IOException {
        if (closed) return;
        closed = true;
        try {
            if (filled > 0) writeBlock();
            length = 0;
            put(0x664C6143, 32);
            put(0x80000022L, 32);
            put(BLOCK, 16);
            put(BLOCK, 16);
            put(smallest == Integer.MAX_VALUE ? 0 : smallest, 24);
            put(largest, 24);
            put(rate, 20);
            put(channels - 1, 3);
            put(bits - 1, 5);
            put(frames, 36);
            for (byte b : md5.digest()) put(b & 0xFF, 8);
            file.seek(0);
            file.write(out, 0, length);
        } finally {
            file.close();
        }
    }

    private void writeBlock() throws IOException {
        int size = filled;
        filled = 0;
        digest(size);
        length = 0;
        put(0xFFF8, 16);
        put(size == BLOCK ? 12 : 7, 4);
        put(rateCode(rate), 4);

        int[][] send = block;
        int assignment = channels - 1;
        int[] side = null;
        if (channels == 2) {
            // Whichever two of left, right, their middle and their difference are smallest.
            int[] left = block[0];
            int[] right = block[1];
            int[] mid = new int[size];
            side = new int[size];
            for (int i = 0; i < size; i++) {
                side[i] = left[i] - right[i];
                mid[i] = (left[i] + right[i]) >> 1;
            }
            long l = roughness(left, size);
            long r = roughness(right, size);
            long m = roughness(mid, size);
            long s = roughness(side, size);
            long best = Math.min(Math.min(l + r, l + s), Math.min(r + s, m + s));
            if (best == l + r) {
                side = null;
            } else if (best == m + s) {
                assignment = 10;
                send = new int[][] {mid, side};
            } else if (best == l + s) {
                assignment = 8;
                send = new int[][] {left, side};
            } else {
                assignment = 9;
                send = new int[][] {side, right};
            }
        }
        put(assignment, 4);
        put(bits == 16 ? 8 : bits == 24 ? 12 : 0, 4);
        putNumber(number++);
        if (size != BLOCK) put(size - 1, 16);
        put(crc(CRC8, 8), 8);
        for (int[] channel : send) subframe(channel, size, channel == side ? bits + 1 : bits);
        if (heldBits > 0) put(0, 8 - heldBits);
        put(crc(CRC16, 16), 16);
        file.write(out, 0, length);
        frames += size;
        smallest = Math.min(smallest, length);
        largest = Math.max(largest, length);
    }

    /** How a frame names the sample rate; 0 leaves it to the start of the file. */
    private static int rateCode(int rate) {
        switch (rate) {
            case 88200: return 1;
            case 176400: return 2;
            case 192000: return 3;
            case 8000: return 4;
            case 16000: return 5;
            case 22050: return 6;
            case 24000: return 7;
            case 32000: return 8;
            case 44100: return 9;
            case 48000: return 10;
            case 96000: return 11;
            default: return 0;
        }
    }

    private void digest(int size) {
        int at = 0;
        for (int i = 0; i < size; i++) {
            for (int c = 0; c < channels; c++) {
                for (int shift = 0; shift < bits; shift += 8) raw[at++] = (byte) (block[c][i] >> shift);
            }
        }
        md5.update(raw, 0, at);
    }

    private static long roughness(int[] x, int size) {
        long sum = 0;
        for (int i = 2; i < size; i++) sum += Math.abs(x[i] - 2L * x[i - 1] + x[i - 2]);
        return sum;
    }

    // ---- One channel ----

    private void subframe(int[] x, int size, int bits) {
        boolean constant = true;
        for (int i = 1; i < size && constant; i++) constant = x[i] == x[0];
        if (constant) {
            put(0, 8);
            putSigned(x[0], bits);
            return;
        }
        // The plain predictors first, then one made for this block.
        long[] best = null;
        int order = 0;
        long cost = Long.MAX_VALUE;
        for (int o = 0; o <= 4 && o < size; o++) {
            long[] residual = fixed(x, size, o);
            long c = o * (long) bits + estimate(residual, o, size);
            if (c < cost) {
                cost = c;
                best = residual;
                order = o;
            }
        }
        int[] weights = null;
        int shift = 0;
        if (size > 4 * MAX_ORDER) {
            double[] model = predict(x, size);
            if (model != null) {
                double top = 0;
                for (double w : model) top = Math.max(top, Math.abs(w));
                int s = Math.max(0, Math.min(15, 13 - Math.getExponent(top)));
                int[] quantised = new int[MAX_ORDER];
                double error = 0;
                for (int i = 0; i < MAX_ORDER; i++) {
                    double w = model[i] * (1 << s) + error;
                    quantised[i] = (int) Math.max(-16384, Math.min(16383, Math.round(w)));
                    error = w - quantised[i];
                }
                long[] residual = new long[size];
                boolean fits = true;
                for (int i = MAX_ORDER; i < size && fits; i++) {
                    long sum = 0;
                    for (int k = 0; k < MAX_ORDER; k++) sum += (long) quantised[k] * x[i - 1 - k];
                    residual[i] = x[i] - (sum >> s);
                    fits = Math.abs(residual[i]) < 1L << 30;
                }
                long c = MAX_ORDER * (bits + 15L) + 9 + estimate(residual, MAX_ORDER, size);
                if (fits && c < cost) {
                    cost = c;
                    best = residual;
                    order = MAX_ORDER;
                    weights = quantised;
                    shift = s;
                }
            }
        }
        if (cost >= (long) size * bits) {
            put(1 << 1, 8);
            for (int i = 0; i < size; i++) putSigned(x[i], bits);
            return;
        }
        put(weights == null ? (8 | order) << 1 : (32 | (order - 1)) << 1, 8);
        for (int i = 0; i < order; i++) putSigned(x[i], bits);
        if (weights != null) {
            put(14, 4);
            putSigned(shift, 5);
            for (int weight : weights) putSigned(weight, 15);
        }
        residual(best, order, size);
    }

    private static long[] fixed(int[] x, int size, int order) {
        long[] r = new long[size];
        for (int i = order; i < size; i++) {
            switch (order) {
                case 0: r[i] = x[i]; break;
                case 1: r[i] = (long) x[i] - x[i - 1]; break;
                case 2: r[i] = x[i] - 2L * x[i - 1] + x[i - 2]; break;
                case 3: r[i] = x[i] - 3L * x[i - 1] + 3L * x[i - 2] - x[i - 3]; break;
                default: r[i] = x[i] - 4L * x[i - 1] + 6L * x[i - 2] - 4L * x[i - 3] + x[i - 4];
            }
        }
        return r;
    }

    /** The weights that best tell each sample from those before it (Levinson-Durbin). */
    private double[] predict(int[] x, int size) {
        for (int i = 0; i < size; i++) {
            double t = (i - (size - 1) / 2.0) / ((size + 1) / 2.0);
            window[i] = x[i] * (1 - t * t);
        }
        double[] r = new double[MAX_ORDER + 1];
        for (int lag = 0; lag <= MAX_ORDER; lag++) {
            for (int i = lag; i < size; i++) r[lag] += window[i] * window[i - lag];
        }
        if (r[0] <= 0) return null;
        double[] a = new double[MAX_ORDER];
        double error = r[0] * (1 + 1e-9);
        for (int i = 0; i < MAX_ORDER; i++) {
            double k = r[i + 1];
            for (int j = 0; j < i; j++) k -= a[j] * r[i - j];
            k /= error;
            double[] before = a.clone();
            a[i] = k;
            for (int j = 0; j < i; j++) a[j] = before[j] - k * before[i - 1 - j];
            error *= 1 - k * k;
            if (error <= 0) return null;
        }
        return a;
    }

    // ---- What the prediction missed ----

    private static long fold(long value) {
        return value << 1 ^ value >> 63;
    }

    private static int parameter(long sum, int count) {
        int k = 0;
        while (k < 30 && (long) count << (k + 1) <= sum) k++;
        return k;
    }

    private static long estimate(long[] r, int from, int size) {
        long sum = 0;
        for (int i = from; i < size; i++) sum += fold(r[i]);
        int k = parameter(sum, size - from);
        return (size - from) * (k + 1L) + (sum >> k);
    }

    private void residual(long[] r, int order, int size) {
        int best = 0;
        long cost = Long.MAX_VALUE;
        for (int p = 0; p <= MAX_PARTITIONS && size % (1 << p) == 0 && size >> p > order; p++) {
            int part = size >> p;
            long c = 0;
            for (int i = 0; i < 1 << p; i++) {
                c += 5 + estimate(r, i == 0 ? order : i * part, (i + 1) * part);
            }
            if (c < cost) {
                cost = c;
                best = p;
            }
        }
        put(1, 2);
        put(best, 4);
        int part = size >> best;
        for (int i = 0; i < 1 << best; i++) {
            int from = i == 0 ? order : i * part;
            int to = (i + 1) * part;
            long sum = 0;
            for (int j = from; j < to; j++) sum += fold(r[j]);
            int k = parameter(sum, to - from);
            put(k, 5);
            for (int j = from; j < to; j++) {
                long value = fold(r[j]);
                long zeros = value >> k;
                for (; zeros >= 32; zeros -= 32) put(0, 32);
                put(1, (int) zeros + 1);
                if (k > 0) put(value & (1L << k) - 1, k);
            }
        }
    }

    // ---- Bits ----

    private void putSigned(long value, int count) {
        put(value & (1L << count) - 1, count);
    }

    private void put(long value, int count) {
        held = held << count | value;
        heldBits += count;
        if (length + 8 > out.length) out = java.util.Arrays.copyOf(out, 2 * out.length);
        while (heldBits >= 8) {
            heldBits -= 8;
            out[length++] = (byte) (held >> heldBits);
        }
    }

    /** The number of the frame, as UTF-8 writes a character. */
    private void putNumber(int value) {
        if (value < 0x80) {
            put(value, 8);
            return;
        }
        int more = 1;
        while (value >> 6 * more + 6 - more != 0) more++;
        put((0xFF00 >> more + 1 & 0xFF) | value >> 6 * more, 8);
        while (more-- > 0) put(0x80 | value >> 6 * more & 0x3F, 8);
    }

    private static int[] table(int polynomial, int width) {
        int[] table = new int[256];
        for (int i = 0; i < 256; i++) {
            int crc = i << width - 8;
            for (int bit = 0; bit < 8; bit++) {
                crc = (crc & 1 << width - 1) != 0 ? crc << 1 ^ polynomial : crc << 1;
            }
            table[i] = crc & (1 << width) - 1;
        }
        return table;
    }

    private int crc(int[] table, int width) {
        int crc = 0;
        for (int i = 0; i < length; i++) {
            crc = (crc << 8 ^ table[(crc >> width - 8 ^ out[i]) & 0xFF]) & (1 << width) - 1;
        }
        return crc;
    }
}
