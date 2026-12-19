package com.jkpadarthi.sravanam

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService

/**
 * The one owner of playback — the model Spotify, YouTube Music and
 * audiobookshelf use: a foreground [MediaSessionService] holds ExoPlayer and the
 * MediaSession; the UI only sends commands and observes.
 *
 * The notification, the lock screen, headset buttons, Bluetooth and Android Auto
 * all come from the MediaSession. Nothing here builds a notification by hand.
 */
@androidx.media3.common.util.UnstableApi
class PlaybackService : MediaSessionService() {

    private var session: MediaSession? = null

    /** Kept for the non-secret headers (User-Agent). Authorization is NOT set
     *  here: [AuthHeader] adds the current token per request. */
    lateinit var httpFactory: DefaultHttpDataSource.Factory
        private set

    lateinit var player: ExoPlayer
        private set

    override fun onCreate() {
        super.onCreate()
        try {
            initFailure = null
            // The media-style notification (play/pause/seek, lock screen, headset
            // and Bluetooth buttons) comes from Media3's own provider. On Android
            // 13+ the system drops it silently unless POST_NOTIFICATIONS is granted.
            setMediaNotificationProvider(
                DefaultMediaNotificationProvider.Builder(this)
                    .setChannelId(NOTIFICATION_CHANNEL_ID)
                    .setChannelName(R.string.playback_channel_name)
                    .build(),
            )
            build()
            // Media3 builds a notification only for a session the service tracks,
            // and it starts tracking when a MediaController connects. This app drives
            // the player through the bridge, so nothing ever connects: this call is
            // what gives the service a session to notify for.
            session?.let { addSession(it) }
            instance = this
        } catch (t: Throwable) {
            // A throw here means no session, no notification and a bridge that
            // can never bind — record it so the app can show the reason.
            initFailure = "${t.javaClass.simpleName}: ${t.message}"
        }
    }

    private fun build() {
        httpFactory = DefaultHttpDataSource.Factory()

        player = ExoPlayer.Builder(this)
            .setMediaSourceFactory(
                DefaultMediaSourceFactory(
                    ResolvingDataSource.Factory(
                        DefaultDataSource.Factory(this, httpFactory),
                        AuthHeader.resolver,
                    )
                )
            )
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(C.USAGE_MEDIA)
                    .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH)
                    .build(),
                /* handleAudioFocus = */ true,
            )
            .setHandleAudioBecomingNoisy(true)
            .build()

        // Without a session activity the notification and lock screen are inert:
        // tapping them must bring the listener back to the app.
        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        session = MediaSession.Builder(this, player)
            .setSessionActivity(openApp)
            .build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    /** Swiping the app away stops playback only when nothing is playing. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!player.isPlaying) stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        instance = null
        session?.let {
            it.player.release()
            it.release()
        }
        session = null
        super.onDestroy()
    }

    /** True once the service tracks the session - the precondition for a notification. */
    fun sessionTracked(): Boolean = session?.let { isSessionAdded(it) } ?: false

    /** Notification health in one line, for the diagnostics screen. */
    fun notificationState(): String {
        val nm = getSystemService(NotificationManager::class.java)
        val enabled = nm?.areNotificationsEnabled() ?: false
        val channel = nm?.getNotificationChannel(NOTIFICATION_CHANNEL_ID)
        return "notifications=${if (enabled) "on" else "off"} · " +
            "channel=${channel?.importance ?: "absent"}"
    }

    companion object {
        /** One channel for playback; its name is what Settings shows. */
        private const val NOTIFICATION_CHANNEL_ID = "sravanam_playback"

        /** Same-process access for the Flutter bridge; the session itself is standard. */
        @Volatile
        var instance: PlaybackService? = null
            private set

        /** Why the service could not build its player, if it could not. */
        @Volatile
        var initFailure: String? = null
            private set
    }
}
