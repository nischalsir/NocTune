// From Mornye (android/app/src/main/kotlin/com/zarz/mornye/AppIcons.kt),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye. Changed for NocTune: its own icons.

package com.nischalpandey.noctune

/**
 * The launcher icon choice. Each icon is an activity alias of NocTuneActivity with a launcher
 * entry; exactly one is enabled. The ids match lib/third_party/mornye/app_icon.
 */
internal object AppIcons {
    const val BRAND = "brand"

    /** Icon id to alias class name. The brand alias keeps the old activity name. */
    val aliases: Map<String, String> = linkedMapOf(
        BRAND to "com.nischalpandey.noctune.MainActivity",
        "orange" to "com.nischalpandey.noctune.AppIconOrange",
        "green" to "com.nischalpandey.noctune.AppIconGreen",
        "teal" to "com.nischalpandey.noctune.AppIconTeal",
        "blue" to "com.nischalpandey.noctune.AppIconBlue",
        "purple" to "com.nischalpandey.noctune.AppIconPurple",
        "pink" to "com.nischalpandey.noctune.AppIconPink",
        "ink" to "com.nischalpandey.noctune.AppIconInk",
        "white" to "com.nischalpandey.noctune.AppIconWhite",
    )

    /** Only the brand alias is enabled in the manifest. */
    fun enabledByDefault(alias: String): Boolean = alias == aliases.getValue(BRAND)

    fun normalize(id: String?): String = if (id != null && id in aliases) id else BRAND

    fun aliasOf(id: String?): String = aliases.getValue(normalize(id))

    data class Plan(val enable: Set<String>, val disable: Set<String>) {
        val isEmpty: Boolean get() = enable.isEmpty() && disable.isEmpty()
    }

    /**
     * Query Android's tasks only when a launcher entry might be disabled.
     * While the app is open every task is protected. On leaving, the caller
     * supplies a callback to announce an impending task removal.
     */
    fun planForTasks(
        enabled: Set<String>,
        desired: String?,
        taskBases: () -> Set<String>,
        beforeTaskRemoval: (() -> Unit)? = null,
    ): Plan {
        val changes = plan(enabled, desired)
        if (changes.disable.isEmpty()) return changes
        val held = taskBases()
        if (beforeTaskRemoval == null) return plan(enabled, desired, held)
        if (changes.disable.any { it in held }) beforeTaskRemoval()
        return changes
    }

    /**
     * The changes that make [desired] the only launcher entry. Aliases in [held] would close
     * their task, so they and the new entry wait; with none enabled, the chosen one comes back.
     */
    fun plan(enabled: Set<String>, desired: String?, held: Set<String> = emptySet()): Plan {
        val target = aliasOf(desired)
        if (enabled.isEmpty()) return Plan(setOf(target), emptySet())
        val disable = enabled - target
        val blocked = disable intersect held
        if (blocked.isNotEmpty()) return Plan(emptySet(), disable - blocked)
        return Plan(if (target in enabled) emptySet() else setOf(target), disable)
    }
}
