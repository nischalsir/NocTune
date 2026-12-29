package com.nischalpandey.noctune.analysis;

/** Asked now and then while audio is read: true once the answer is no longer wanted. */
public interface Cancelled {
    boolean get();

    /** Thrown to leave a computation nobody waits for any more. */
    final class Stop extends RuntimeException {
        public Stop() {
            super("cancelled", null, false, false);
        }
    }

    default void check() {
        if (get()) throw new Stop();
    }
}
