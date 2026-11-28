package com.jkpadarthi.sravanam

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * One aggregate "Downloading…" notification, driven from Dart over
 * `sravanam/downloads`. Downloads run in the Dart isolate, so this only draws
 * what it is told; it owns no state worth keeping.
 *
 * Deliberately separate from playback: its own channel at IMPORTANCE_LOW, so a
 * twelve-chapter sweep never pings, and it never touches Media3's provider.
 * Not a foreground service — when the engine dies, the downloads die with it.
 */
class DownloadNotifier(private val context: Context) : MethodChannel.MethodCallHandler {

    private val manager = context.getSystemService(NotificationManager::class.java)
    private var channelReady = false

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "update" -> {
                update(
                    title = call.argument<String>("title") ?: "",
                    text = call.argument<String>("text") ?: "",
                    progress = call.argument<Int>("progress") ?: -1,
                    ongoing = call.argument<Boolean>("ongoing") ?: true,
                )
                result.success(null)
            }
            "clear" -> {
                clear()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun update(title: String, text: String, progress: Int, ongoing: Boolean) {
        val nm = manager ?: return
        ensureChannel(nm)
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(openApp())
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setShowWhen(false)
            .setOngoing(ongoing)
            // A posted notification outlives the process that posted it, and an
            // ongoing one cannot be swiped away. If the app is killed without
            // reaching clear(), the system drops it once updates stop arriving.
            .setTimeoutAfter(STALE_AFTER_MS)
            .setProgress(100, progress.coerceIn(0, 100), progress < 0)
            .build()
        // Dropped silently by the system on 13+ without POST_NOTIFICATIONS,
        // which MainActivity asks for; a download must work either way.
        runCatching { nm.notify(NOTIFICATION_ID, notification) }
    }

    fun clear() {
        manager?.cancel(NOTIFICATION_ID)
    }

    private fun ensureChannel(nm: NotificationManager) {
        if (channelReady || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (nm.getNotificationChannel(CHANNEL_ID) == null) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    context.getString(R.string.downloads_channel_name),
                    NotificationManager.IMPORTANCE_LOW,
                ).apply { setShowBadge(false) },
            )
        }
        channelReady = true
    }

    /** Same shape as the playback session activity: bring the existing task forward. */
    private fun openApp(): PendingIntent = PendingIntent.getActivity(
        context,
        REQUEST_OPEN_APP,
        Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        },
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private companion object {
        const val CHANNEL_ID = "sravanam_downloads"

        /** Clear of Media3's playback notification id (1001). */
        const val NOTIFICATION_ID = 2001

        /** Distinct from PlaybackService's request code 0. */
        const val REQUEST_OPEN_APP = 1

        /**
         * Updates arrive about once a second while bytes flow, so two minutes of
         * silence means a dead process or a stalled network; the next update
         * after a stall simply posts it again.
         */
        const val STALE_AFTER_MS = 120_000L
    }
}
