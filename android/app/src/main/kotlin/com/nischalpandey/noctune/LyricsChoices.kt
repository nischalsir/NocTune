package com.nischalpandey.noctune

import android.content.Context

/**
 * What the Lyrics settings say about fetching and saving lyrics, read from
 * where the app keeps its settings (`LyricsSettings` on the Dart side has the
 * same names and first values).
 */
class LyricsChoices(context: Context) {
    private val settings =
        context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

    /** Whether downloads keep their lyrics, in the song and in a file beside it. */
    val save = settings.getBoolean("flutter.lyrics_save_downloads", true)
    private val mode = settings.getString("flutter.lyrics_save_mode", null) ?: "both"
    val inside = mode != "external"
    val beside = mode != "embed"

    /** Whether to look for the closest timing rather than the first lyrics. */
    val bestTiming = settings.getBoolean("flutter.lyrics_best_timing", false)

    /**
     * The providers to ask, from first to last: [LRCLIB] and the [extensions]
     * that have lyrics. One the saved order doesn't know comes first, and one
     * with a dash is passed over.
     */
    fun providers(extensions: List<String>): List<String> {
        val saved = settings.getString("flutter.lyrics_providers", null).orEmpty().split(',')
        val all = extensions + LRCLIB
        val known = saved.map { it.removePrefix("-") }.toSet()
        return all.filter { it !in known } + saved.filter { it in all }
    }

    companion object {
        const val LRCLIB = "lrclib"

        private val word = Regex("<\\d+:\\d{2}([.:]\\d+)?>")
        private val line = Regex("\\[\\d+:\\d{2}([.:]\\d+)?]")

        /** How closely [lyrics] are timed: 2 by word, 1 by line, 0 not at all. */
        fun timing(lyrics: String): Int = when {
            word.containsMatchIn(lyrics) -> 2
            line.containsMatchIn(lyrics) -> 1
            else -> 0
        }
    }
}
