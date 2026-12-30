package com.nischalpandey.noctune.widget

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.nischalpandey.noctune.NocTuneActivity
import com.nischalpandey.noctune.UpdateChannel
import io.flutter.plugin.common.MethodChannel

/** Hands what was tapped in a notice or a widget to Dart. */
internal object NoticeBridge {
    private const val ACTION = "com.nischalpandey.noctune.action.NOTICE"
    const val EXTRA_LINK = "notice_link"
    const val EXTRA_BUTTON = "notice_button"
    const val EXTRA_ID = "notice_id"
    var channel: MethodChannel? = null
    /** Whether the app runs that the downloads run in. */
    val running: Boolean get() = channel != null
    private var pending: Map<String, String>? = null

    fun intent(context: Context, link: String, button: String): Intent =
        Intent(ACTION).setClass(context, NocTuneActivity::class.java)
            .putExtra(EXTRA_LINK, link).putExtra(EXTRA_BUTTON, button).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    fun handleIntent(intent: Intent?) {
        if (intent?.action != ACTION) return
        // Coming back to the app must not do it again.
        intent.action = Intent.ACTION_MAIN
        pending = mapOf(
            "link" to intent.getStringExtra(EXTRA_LINK).orEmpty(), "button" to intent.getStringExtra(EXTRA_BUTTON).orEmpty(),
        )
        channel?.invokeMethod("opened", null)
    }

    /** What was tapped and not yet dealt with. */
    fun take(): Map<String, String>? = pending.also { pending = null }
}

/** Opens the app where [link] leads, or for what [button] of its notice does there. */
internal fun Context.noticeIntent(link: String, button: String = ""): PendingIntent = PendingIntent.getActivity(
    this, "$link $button".hashCode(), NoticeBridge.intent(this, link, button),
    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
)

/** Opens the list of downloads. */
internal fun Context.downloadsContentIntent(): PendingIntent = noticeIntent(DownloadNotices.link(0))

/** Settles the notice [id] with [button] and leaves the app closed. */
internal fun Context.noticeButtonIntent(id: Int, link: String, button: String): PendingIntent = PendingIntent.getBroadcast(
    this, "$link $button".hashCode(),
    Intent(this, NoticeButtonReceiver::class.java).putExtra(NoticeBridge.EXTRA_ID, id)
        .putExtra(NoticeBridge.EXTRA_LINK, link).putExtra(NoticeBridge.EXTRA_BUTTON, button),
    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
)

/** A button that needs no page: never tell of this version again, or stop its download. */
class NoticeButtonReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.getStringExtra(NoticeBridge.EXTRA_BUTTON) == VersionNotice.BUTTON_SKIP) {
            VersionNotice.skip(context, intent.getStringExtra(NoticeBridge.EXTRA_LINK).orEmpty())
        }
        if (intent.getStringExtra(NoticeBridge.EXTRA_BUTTON) == UpdateChannel.BUTTON_STOP) UpdateChannel.stop()
        context.getSystemService(NotificationManager::class.java).cancel(intent.getIntExtra(NoticeBridge.EXTRA_ID, 0))
    }
}
