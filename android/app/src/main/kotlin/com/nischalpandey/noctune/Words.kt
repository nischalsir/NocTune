package com.nischalpandey.noctune

import android.content.Context
import android.content.res.Configuration
import androidx.annotation.StringRes
import java.util.Locale

/** This context with its words in the language chosen in the app, or in the phone's. */
internal fun Context.inAppLanguage(): Context {
    val chosen = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        .getString("flutter.app_language", null)
    if (chosen.isNullOrEmpty() || chosen == "system") return this
    return createConfigurationContext(
        Configuration(resources.configuration).apply { setLocale(Locale(chosen)) },
    )
}

/** What NocTune writes outside its own pages: in notices and widgets. */
internal fun Context.words(@StringRes id: Int, vararg values: Any): String =
    inAppLanguage().getString(id, *values)
