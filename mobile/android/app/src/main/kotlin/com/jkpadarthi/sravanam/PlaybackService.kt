package com.jkpadarthi.sravanam

import android.content.Intent
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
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

    /** Kept so the Authorization header can be refreshed before each queue load. */
    lateinit var httpFactory: DefaultHttpDataSource.Factory
        private set

    lateinit var player: ExoPlayer
        private set

    override fun onCreate() {
        super.onCreate()
        httpFactory = DefaultHttpDataSource.Factory()

        player = ExoPlayer.Builder(this)
            .setMediaSourceFactory(
                DefaultMediaSourceFactory(DefaultDataSource.Factory(this, httpFactory))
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

        session = MediaSession.Builder(this, player).build()
        instance = this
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

    companion object {
        /** Same-process access for the Flutter bridge; the session itself is standard. */
        @Volatile
        var instance: PlaybackService? = null
            private set
    }
}
