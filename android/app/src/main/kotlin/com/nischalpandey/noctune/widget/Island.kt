// The island of Xiaomi's HyperOS shows a notification that says so in its
// extras. What they are called and hold follows HyperIsland-ToolKit,
// https://github.com/D4vidDf/HyperIsland-ToolKit
// Copyright 2025 D4vidDf
// SPDX-License-Identifier: Apache-2.0

package com.nischalpandey.noctune.widget

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import org.json.JSONObject

/** What is on its way, around the camera of a phone with an island. */
internal object Island {
    const val CHANNEL_ID = "download_island"
    private const val PICTURE = "miui.focus.pic_noctune"

    /** The first version of these notifications that comes with an island. */
    private const val PROTOCOL = 3

    /** Whether the phone has one. */
    val exists: Boolean by lazy { Build.MANUFACTURER.equals("Xiaomi", ignoreCase = true) && feature() }

    @SuppressLint("PrivateApi")
    private fun feature(): Boolean = runCatching {
        Class.forName("android.os.SystemProperties").getMethod("getBoolean", String::class.java, Boolean::class.java)
            .invoke(null, "persist.sys.feature.island", false) as Boolean
    }.getOrDefault(false)

    /** Whether the system lets this app into it, which the person can turn off. */
    fun allowed(context: Context): Boolean = exists &&
        Settings.System.getInt(context.contentResolver, "notification_focus_protocol", 0) >= PROTOCOL &&
        runCatching {
            context.contentResolver.call(
                Uri.parse("content://miui.statusbar.notification.public"), "canShowFocus", null,
                Bundle().apply { putString("package", context.packageName) },
            )?.getBoolean("canShowFocus", false) == true
        }.onFailure { Log.w("Island", "Could not ask for the island: ${it.message}") }.getOrDefault(false)

    /**
     * What makes the island show [picture] with [name] and [percent] of the
     * way as a ring, or [short] instead while nobody knows (less than 0).
     */
    fun extras(
        kind: String, name: String, title: String, text: String, short: String, picture: Bitmap, percent: Int, color: Int,
    ): Bundle {
        val ink = String.format("#%06X", color and 0xffffff)
        fun json(vararg values: Pair<String, Any?>) = JSONObject().apply { values.forEach { (key, value) -> putOpt(key, value) } }
        val face = json("type" to 1, "pic" to PICTURE)
        val ring = if (percent < 0) null else json("progress" to percent, "colorReach" to ink, "isCCW" to true)
        val wide = json(
            "imageTextInfoLeft" to json("type" to 1, "picInfo" to face, "textInfo" to json("title" to name)),
            "progressTextInfo" to ring?.let { json("progressInfo" to it) },
            "textInfo" to if (ring == null) json("title" to short) else null,
        )
        val small = if (ring == null) json("picInfo" to face)
        else json("combinePicInfo" to json("picInfo" to face, "progressInfo" to ring))
        val content = json(
            "protocol" to PROTOCOL,
            "business" to kind,
            "updatable" to true,
            "isShowNotification" to true,
            // It opens by itself for nothing, a step forward least of all.
            "enableFloat" to false,
            "islandFirstFloat" to false,
            "ticker" to title,
            "param_island" to json(
                "islandProperty" to 1, "islandPriority" to 2, "islandOrder" to false, "dismissIsland" to false,
                "maxSize" to false, "needCloseAnimation" to true, "bigIslandArea" to wide, "smallIslandArea" to small,
            ),
            "chatInfo" to json("type" to 1, "title" to title, "content" to text, "picProfile" to PICTURE),
            "progressInfo" to if (percent < 0) null else json("progress" to percent, "colorProgress" to ink),
        )
        return Bundle().apply {
            putString("miui.focus.param", json("param_v2" to content).toString())
            putBundle("miui.focus.pics", Bundle().apply { putParcelable(PICTURE, Icon.createWithBitmap(picture)) })
        }
    }
}

/**
 * Turns this into a notice for the island, where there is one for the app.
 * Has to come last, as it takes parts away.
 */
internal fun NotificationCompat.Builder.showInIsland(
    context: Context, kind: String, name: String, title: String, text: String, short: String?, picture: Bitmap,
    percent: Int, color: Int,
): NotificationCompat.Builder {
    if (Island.allowed(context)) {
        // It stayed empty for the full notice of a run, on its quiet channel.
        // HyperOS draws the line and the picture from the extras instead.
        OutsideNotices.ensureChannel(context, Island.CHANNEL_ID)
        setChannelId(Island.CHANNEL_ID)
        setPriority(NotificationCompat.PRIORITY_DEFAULT)
        setStyle(null)
        setCategory(null)
        clearActions()
        addExtras(Island.extras(kind, name, title, text, short.orEmpty(), picture, percent, color))
    }
    return this
}
