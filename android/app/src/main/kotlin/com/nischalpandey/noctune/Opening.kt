// From Mornye (android/app/src/main/kotlin/com/zarz/mornye/OpeningTheme.kt),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye.

package com.nischalpandey.noctune

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ObjectAnimator
import android.app.Activity
import android.os.Build
import android.view.View
import androidx.annotation.RequiresApi

/**
 * The splash screen in the launcher icon's colours (values/opening.xml). Android remembers the
 * theme for the next start from version 12; older versions always show the brand one.
 */
internal object OpeningTheme {
    val themes: Map<String, Int> = mapOf(
        "orange" to R.style.LaunchTheme_Orange,
        "green" to R.style.LaunchTheme_Green,
        "teal" to R.style.LaunchTheme_Teal,
        "blue" to R.style.LaunchTheme_Blue,
        "purple" to R.style.LaunchTheme_Purple,
        "pink" to R.style.LaunchTheme_Pink,
        "ink" to R.style.LaunchTheme_Ink,
        "white" to R.style.LaunchTheme_White,
    )

    fun themeOf(icon: String): Int = themes[icon] ?: R.style.LaunchTheme

    /** The icon whose colours the next start shows, for the Flutter side to go on in. */
    fun iconShown(icon: String): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && icon in themes) icon else AppIcons.BRAND
}

internal fun Activity.setOpeningTheme(icon: String) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
    splashScreen.setSplashScreenTheme(OpeningTheme.themeOf(icon))
}
/**
 * Takes the splash screen (values/opening.xml) away: from the page of an app that still [runs],
 * else from Flutter's first frame, which looks the same. [shown] is told once nothing of the
 * system covers the app any longer.
 */
internal fun Activity.handOverOpening(runs: Boolean, shown: () -> Unit) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) fadeSplashScreen(runs, shown) else shown()
}

@RequiresApi(Build.VERSION_CODES.S)
private fun Activity.fadeSplashScreen(runs: Boolean, shown: () -> Unit) {
    val length = if (runs) 220L else 90L
    splashScreen.setOnExitAnimationListener { view ->
        // On Flutter's own field only the mark fades: a second field over it dims both marks.
        if (!runs) view.background = null
        shown()
        var gone = false
        val remove = Runnable {
            if (!gone) {
                gone = true
                view.remove()
            }
        }
        ObjectAnimator.ofFloat(view, View.ALPHA, 1f, 0f).apply {
            duration = length
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) = remove.run()
            })
            start()
        }
        // Should the animation never end, as with the window hidden.
        view.postDelayed(remove, length + 400)
    }
}
