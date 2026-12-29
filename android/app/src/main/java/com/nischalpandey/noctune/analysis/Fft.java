package com.nischalpandey.noctune.analysis;

/** An in-place FFT for sizes that are a power of two. */
final class Fft {
    private final int size;
    private final double[] cos;
    private final double[] sin;
    private final int[] reversed;

    Fft(int size) {
        this.size = size;
        cos = new double[size / 2];
        sin = new double[size / 2];
        for (int k = 0; k < size / 2; k++) {
            double angle = -2 * Math.PI * k / size;
            cos[k] = Math.cos(angle);
            sin[k] = Math.sin(angle);
        }
        reversed = new int[size];
        int bits = Integer.numberOfTrailingZeros(size);
        for (int i = 0; i < size; i++) {
            reversed[i] = bits == 0 ? 0 : Integer.reverse(i) >>> (32 - bits);
        }
    }

    void transform(double[] re, double[] im) {
        for (int i = 0; i < size; i++) {
            int j = reversed[i];
            if (i < j) {
                double t = re[i];
                re[i] = re[j];
                re[j] = t;
                t = im[i];
                im[i] = im[j];
                im[j] = t;
            }
        }
        for (int span = 2; span <= size; span <<= 1) {
            int half = span / 2;
            int step = size / span;
            for (int start = 0; start < size; start += span) {
                for (int k = 0, w = 0; k < half; k++, w += step) {
                    int a = start + k;
                    int b = a + half;
                    double tr = cos[w] * re[b] - sin[w] * im[b];
                    double ti = cos[w] * im[b] + sin[w] * re[b];
                    re[b] = re[a] - tr;
                    im[b] = im[a] - ti;
                    re[a] += tr;
                    im[a] += ti;
                }
            }
        }
    }

    /**
     * The power of bins 0 to size/2 of two real signals at once: {@code re} and {@code im} hold
     * them going in and are overwritten.
     */
    void powers(double[] re, double[] im, double[] first, double[] second) {
        transform(re, im);
        for (int k = 0; k <= size / 2; k++) {
            int m = (size - k) & (size - 1);
            double ar = (re[k] + re[m]) / 2;
            double ai = (im[k] - im[m]) / 2;
            double br = (im[k] + im[m]) / 2;
            double bi = (re[m] - re[k]) / 2;
            first[k] = ar * ar + ai * ai;
            second[k] = br * br + bi * bi;
        }
    }
}
