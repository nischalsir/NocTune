// The notice is as in Mornye
// (android/app/src/main/kotlin/com/zarz/mornye/BackgroundWorkService.kt),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE and COPYING. Changed for NocTune: only
// the download of a new version, which DownloadKeeper keeps going.

package com.nischalpandey.noctune

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import com.nischalpandey.noctune.widget.DownloadNotices
import com.nischalpandey.noctune.widget.NoticePictures
import com.nischalpandey.noctune.widget.OutsideArt
import com.nischalpandey.noctune.widget.OutsideLook
import com.nischalpandey.noctune.widget.OutsideNotices
import com.nischalpandey.noctune.widget.RunBar
import com.nischalpandey.noctune.widget.RunProgress
import com.nischalpandey.noctune.widget.liveChipText
import com.nischalpandey.noctune.widget.noticeButtonIntent
import com.nischalpandey.noctune.widget.noticeIntent
import com.nischalpandey.noctune.widget.showInIsland
import com.nischalpandey.noctune.widget.showRun
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** The files of new versions, which Android's installer may read. */
class UpdateFiles : FileProvider(R.xml.update_files)

/** The download of a new version outside the app, and its way to Android's installer. */
internal object UpdateChannel {
    const val BUTTON_STOP = "stop"
    private const val RUN_ID = 7105
    private const val HOLDER = "update"
    private var channel: MethodChannel? = null

    fun attach(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "noctune/update").apply {
            setMethodCallHandler { call, result ->
                val values = call.arguments as? Map<*, *>
                try {
                    when (call.method) {
                        "run" -> run(app, values.orEmpty())
                        "end" -> end(app)
                        "install" -> install(app, call.arguments.toString())
                        else -> return@setMethodCallHandler result.notImplemented()
                    }
                    result.success(null)
                } catch (error: Exception) {
                    result.error("update", error.message, null)
                }
            }
        }
    }

    /** Asks Dart to stop, for the button of the notice. */
    fun stop() {
        channel?.invokeMethod("stop", null)
    }

    private fun run(context: Context, values: Map<*, *>) {
        DownloadKeeper.hold(context, HOLDER, true)
        val title = values["title"].toString()
        val text = values["text"].toString()
        val link = values["link"].toString()
        val percent = (values["percent"] as? Number)?.toInt() ?: -1
        OutsideNotices.ensureChannel(context, DownloadNotices.CHANNEL_ID)
        OutsideNotices.post(context, RUN_ID) { app, _ ->
            val look = OutsideLook.read(app)
            val run = RunProgress(0, 1, percent)
            fun badge(side: Float) = NoticePictures.mark(app, R.drawable.ic_stat_noctune, look.shape, side)
            OutsideNotices.builder(app, DownloadNotices.CHANNEL_ID)
                .setContentIntent(app.noticeIntent(link))
                .showRun(
                    app, title, text, badge(NoticePictures.BADGE),
                    RunBar(part = percent / 100f, color = OutsideArt.BRAND, tracker = badge(32f)),
                    live = true, chip = liveChipText(run, look.count),
                )
                .addAction(0, values["stop"].toString(), app.noticeButtonIntent(RUN_ID, link, BUTTON_STOP))
                .setShowWhen(false)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setCategory(NotificationCompat.CATEGORY_PROGRESS)
                .showInIsland(
                    app, "update", "NocTune", title, text, liveChipText(run), badge(NoticePictures.BADGE), percent,
                    OutsideArt.lively(OutsideArt.BRAND, dark = true),
                )
        }
    }

    private fun end(context: Context) {
        DownloadKeeper.hold(context, HOLDER, false)
        context.getSystemService(NotificationManager::class.java).cancel(RUN_ID)
    }

    /** Android asks the person before it installs [path], and first whether this app may. */
    private fun install(context: Context, path: String) {
        val file = FileProvider.getUriForFile(context, "${context.packageName}.updates", File(path))
        context.startActivity(
            Intent(Intent.ACTION_VIEW).setDataAndType(file, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION),
        )
    }
}
