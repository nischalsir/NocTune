package com.nischalpandey.noctune

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * Runs while songs or a new version are downloading, and does nothing itself: without it Android may stop the app,
 * and the download with it, once another one is open.
 */
class DownloadKeeper : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL, words(R.string.word_download_service), NotificationManager.IMPORTANCE_MIN,
                ).apply { setShowBadge(false) },
            )
        }
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }
        val notification = NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(words(R.string.download_widget_downloading))
            .setContentIntent(open)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .build()
        try {
            ServiceCompat.startForeground(
                this,
                NOTIFICATION,
                notification,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                } else {
                    0
                },
            )
        } catch (e: Exception) {
            // Refused, as for an app that was already behind another one. The download goes on
            // for as long as Android lets it.
            Log.w("NocTune", "The download service was refused: ${e.message}")
            stopSelf()
        }
        shown = true
        if (!wanted) stopSelf()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        shown = false
        super.onDestroy()
    }

    /** Android ends this kind of service after some hours. */
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    companion object {
        private const val CHANNEL = "noctune_download_service"
        private const val NOTIFICATION = 7301

        @Volatile
        private var wanted = false

        /** Whether it has shown its notification. Android ends an app that stops one before that. */
        @Volatile
        private var shown = false

        private val holders = mutableSetOf<String>()

        /** Runs as long as anything that downloads, by its name in [what], wants it to. */
        fun hold(context: Context, what: String, hold: Boolean) {
            if (hold) holders += what else holders -= what
            if (wanted == holders.isNotEmpty()) return
            wanted = holders.isNotEmpty()
            val service = Intent(context, DownloadKeeper::class.java)
            try {
                if (!wanted) {
                    if (shown) context.stopService(service)
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(service)
                } else {
                    context.startService(service)
                }
            } catch (e: IllegalStateException) {
                Log.w("NocTune", "The download service can't start: ${e.message}")
            }
        }
    }
}
