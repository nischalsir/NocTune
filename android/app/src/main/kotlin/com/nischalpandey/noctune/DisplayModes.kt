// From Mornye (android/app/src/main/kotlin/com/zarz/mornye/DisplayModes.kt),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE and COPYING. Changed for NocTune:
// only its package.

package com.nischalpandey.noctune

/** A display mode, apart from the framework's class so that unit tests can make one. */
internal data class DisplayModeOption(
    val id: Int,
    val width: Int,
    val height: Int,
    val refreshRate: Float,
)

/**
 * The [modes] at the resolution of [current]. Asking for one of these changes only the refresh
 * rate, so the display change it causes leads to the same choice again.
 */
internal fun modesAtResolutionOf(
    current: DisplayModeOption,
    modes: List<DisplayModeOption>,
): List<DisplayModeOption> =
    modes.filter { it.width == current.width && it.height == current.height }

/** The fastest mode at the resolution in use, or null where the display lists none. */
internal fun fastestMode(current: DisplayModeOption, modes: List<DisplayModeOption>): DisplayModeOption? =
    modesAtResolutionOf(current, modes).maxByOrNull { it.refreshRate }
