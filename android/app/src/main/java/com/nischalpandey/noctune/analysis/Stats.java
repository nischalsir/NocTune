package com.nischalpandey.noctune.analysis;

import java.util.Arrays;

final class Stats {
    private Stats() {}

    /** The median, NaN of nothing. Reorders {@code values}. */
    static double median(double[] values) {
        return median(values, values.length);
    }

    /** The median of the first {@code count} values, which it reorders. */
    static double median(double[] values, int count) {
        if (count == 0) return Double.NaN;
        Arrays.sort(values, 0, count);
        int middle = count / 2;
        return count % 2 == 1 ? values[middle] : (values[middle - 1] + values[middle]) / 2;
    }

    /** The value {@code share} of the way through sorted values, between the two nearest. */
    static double percentile(double[] sorted, double share) {
        double at = share * (sorted.length - 1);
        int low = (int) Math.floor(at);
        int high = Math.min(low + 1, sorted.length - 1);
        return sorted[low] + (sorted[high] - sorted[low]) * (at - low);
    }
}
