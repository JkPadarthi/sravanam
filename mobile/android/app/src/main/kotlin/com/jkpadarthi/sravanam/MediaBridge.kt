package com.jkpadarthi.sravanam

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter <-> Media3 bridge. Every command is a call on the service's Player, so
 * there is exactly one command path (Media3's rule); every piece of state comes
 * back on an EventChannel fed by Player.Listener plus a position tick.
 */
@androidx.media3.common.util.UnstableApi
class MediaBridge(private val context: Context) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, Player.Listener {

    private var player: ExoPlayer? = null
    private var sink: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())
    private var ticking = false
    private lateinit var channel: MethodChannel

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            val service = PlaybackService.instance ?: return
            attach(service.player)
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            player = null
        }
    }

    fun start(messenger: MethodChannel, events: EventChannel) {
        channel = messenger
        messenger.setMethodCallHandler(this)
        events.setStreamHandler(this)
        context.bindService(
            Intent(context, PlaybackService::class.java),
            connection,
            Context.BIND_AUTO_CREATE,
        )
    }

    private fun attach(p: ExoPlayer) {
        if (player === p) return
        player?.removeListener(this)
        player = p
        p.addListener(this)
        startTicking()
        emit()
    }

    private fun startTicking() {
        if (ticking) return
        ticking = true
        main.post(object : Runnable {
            override fun run() {
                if (player == null) {
                    ticking = false
                    return
                }
                emit()
                main.postDelayed(this, 500)
            }
        })
    }

    // ---------------------------------------------------------------- commands

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val p = player
        if (p == null) {
            // The service binds asynchronously; a command that arrives first is
            // simply refused instead of silently dropped.
            result.error("not_ready", "player not bound yet", null)
            return
        }
        when (call.method) {
            "setQueue" -> {
                val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                val index = call.argument<Int>("index") ?: 0
                val positionMs = (call.argument<Number>("positionMs") ?: 0).toLong()
                val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                setQueue(p, items, index, positionMs, headers)
                result.success(true)
            }
            "play" -> { p.play(); result.success(true) }
            "pause" -> { p.pause(); result.success(true) }
            "seek" -> {
                p.seekTo((call.argument<Number>("positionMs") ?: 0).toLong())
                result.success(true)
            }
            "seekToIndex" -> {
                val i = call.argument<Int>("index") ?: 0
                p.seekTo(i, 0L)
                p.play()
                result.success(true)
            }
            "next" -> {
                if (p.hasNextMediaItem()) { p.seekToNextMediaItem(); p.play() }
                result.success(true)
            }
            "previous" -> {
                if (p.currentPosition > 4000L) p.seekTo(0L)
                else if (p.hasPreviousMediaItem()) { p.seekToPreviousMediaItem(); p.play() }
                else p.seekTo(0L)
                result.success(true)
            }
            "speed" -> {
                p.setPlaybackSpeed((call.argument<Number>("value") ?: 1.0).toFloat())
                result.success(true)
            }
            "stop" -> { p.stop(); result.success(true) }
            "state" -> { result.success(snapshot(p)) }
            else -> result.notImplemented()
        }
    }

    private fun setQueue(
        p: ExoPlayer,
        raw: List<Map<String, Any?>>,
        index: Int,
        positionMs: Long,
        headers: Map<String, String>,
    ) {
        PlaybackService.instance?.httpFactory?.setDefaultRequestProperties(headers)
        val items = raw.map { m ->
            val id = m["id"]?.toString() ?: ""
            MediaItem.Builder()
                .setMediaId(id)
                .setUri(m["url"]?.toString() ?: "")
                .setMediaMetadata(
                    MediaMetadata.Builder()
                        .setTitle(m["title"]?.toString() ?: "")
                        .setArtist(m["artist"]?.toString() ?: "")
                        .setAlbumTitle(m["album"]?.toString() ?: "")
                        .apply {
                            (m["artUri"] as? String)?.let { setArtworkUri(android.net.Uri.parse(it)) }
                        }
                        .build()
                )
                .build()
        }
        p.setMediaItems(items, index.coerceIn(0, (items.size - 1).coerceAtLeast(0)), positionMs)
        p.prepare()
        p.play()
    }

    // ---------------------------------------------------------------- state out

    private fun snapshot(p: Player): Map<String, Any?> = mapOf(
        "positionMs" to p.currentPosition,
        "durationMs" to (p.duration.takeIf { it > 0 } ?: 0L),
        "bufferedMs" to p.bufferedPosition,
        "index" to p.currentMediaItemIndex,
        "itemId" to p.currentMediaItem?.mediaId,
        "playing" to p.isPlaying,
        "state" to when (p.playbackState) {
            Player.STATE_IDLE -> "idle"
            Player.STATE_BUFFERING -> "buffering"
            Player.STATE_READY -> if (p.playWhenReady) "playing" else "ready"
            Player.STATE_ENDED -> "completed"
            else -> "unknown"
        },
    )

    private fun emit() {
        val p = player ?: return
        sink?.success(snapshot(p))
    }

    override fun onEvents(player: Player, events: Player.Events) = emit()
    override fun onIsPlayingChanged(isPlaying: Boolean) = emit()
    override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) = emit()
    override fun onPlayerError(error: PlaybackException) {
        sink?.success(mapOf("state" to "error", "error" to "${error.errorCodeName}: ${error.message}"))
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        emit()
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    fun release() {
        player?.removeListener(this)
        sink = null
        runCatching { context.unbindService(connection) }
    }
}
