package com.jkpadarthi.sravanam

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaSessionService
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

    /** The queue is often requested before the service finishes binding. */
    private var pending: Map<String, Any?>? = null

    /** Why the service refused the binder, if it did (null binder = action mismatch). */
    private var bindError: String? = null

    /**
     * The last player error, kept until a new queue or a READY state. Sent only
     * once, it was overwritten by the very next onEvents snapshot.
     */
    private var lastError: String? = null

    /** A throwaway player for the Settings check; never the service's player. */
    private var probing: ExoPlayer? = null
    private val main = Handler(Looper.getMainLooper())
    private var ticking = false
    private lateinit var channel: MethodChannel

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            val service = PlaybackService.instance ?: return
            attach(service.player)
            // A queue asked for before the bind is applied now, not dropped.
            pending?.let { args ->
                pending = null
                @Suppress("UNCHECKED_CAST")
                runCatching {
                    val items = args["items"] as? List<Map<String, Any?>>
                    val index = (args["index"] as? Number)?.toInt() ?: 0
                    val positionMs = (args["positionMs"] as? Number)?.toLong() ?: 0L
                    @Suppress("UNCHECKED_CAST")
                    val headers = args["headers"] as? Map<String, String> ?: emptyMap()
                    if (items != null) setQueue(service.player, items, index, positionMs, headers)
                }
            }
        }

        /**
         * Called when Service.onBind() returns null — for a MediaSessionService that
         * means the Intent action did not match SERVICE_INTERFACE. Without this the
         * app sits on "connecting" forever with no audio and no log line.
         */
        override fun onNullBinding(name: ComponentName?) {
            bindError = "bind-null: PlaybackService refused the binder (Intent action mismatch)"
            emit()
        }

        override fun onBindingDied(name: ComponentName?) {
            bindError = "bind-died: the PlaybackService process went away"
            player = null
            emit()
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            player = null
        }
    }

    fun start(messenger: MethodChannel, events: EventChannel) {
        channel = messenger
        messenger.setMethodCallHandler(this)
        events.setStreamHandler(this)
        // MediaSessionService.onBind() returns null unless the action is
        // SERVICE_INTERFACE, and a null binder never reaches onServiceConnected.
        val intent = Intent(context, PlaybackService::class.java)
            .setAction(MediaSessionService.SERVICE_INTERFACE)
        // Create the service eagerly so the bind below usually lands before the
        // first tap; binding alone is asynchronous and was racing the UI.
        runCatching { context.startService(intent) }
        runCatching {
            context.bindService(intent, connection, Context.BIND_AUTO_CREATE)
        }
        emit()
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
        // The probe has its own player, so it answers even when the service never
        // bound — which is itself one of the failures it exists to separate.
        if (call.method == "probe") {
            probe(call, result)
            return
        }
        // Process-wide, so it lands even before the service binds.
        if (call.method == "setAuth") {
            AuthHeader.value = call.argument<String>("authorization")
            result.success(true)
            return
        }
        val p = player
        if (p == null) {
            // Not an error: remember the queue and apply it the moment the
            // service connects. Dropping it here is what left the UI on
            // "loading · 0:00 / 0:00".
            if (call.method == "setQueue") {
                pending = mapOf(
                    "items" to call.argument<List<Map<String, Any?>>>("items"),
                    "index" to (call.argument<Int>("index") ?: 0),
                    "positionMs" to ((call.argument<Number>("positionMs") ?: 0).toLong()),
                    "headers" to (call.argument<Map<String, String>>("headers") ?: emptyMap()),
                )
                emit()
                result.success(false)
            } else {
                result.success(false)
            }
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
        // The token goes to AuthHeader (re-read per request); the rest stays a
        // fixed default. Setting Authorization as a default property would
        // freeze a 15-minute token into an hour-long chapter.
        headers["Authorization"]?.let { AuthHeader.value = it }
        PlaybackService.instance?.httpFactory
            ?.setDefaultRequestProperties(headers.filterKeys { !it.equals("Authorization", true) })
        lastError = null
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

    /**
     * Prepares one URL on a separate, silent ExoPlayer and reports whether it
     * reached READY. Same Media3 stack and data sources as real playback, but it
     * never plays and never asks for audio focus, so the listener's queue, the
     * notification and saved progress are untouched. Playing a tone on the
     * service's player instead would replace the queue and feed its position and
     * completion into progress saving.
     */
    private fun probe(call: MethodCall, result: MethodChannel.Result) {
        if (probing != null) {
            result.success("already running")
            return
        }
        val url = call.argument<String>("url")
        if (url.isNullOrEmpty()) {
            result.success("no url")
            return
        }
        val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
        // Its own factory: changing headers on the service's would leak into playback.
        val http = DefaultHttpDataSource.Factory().setDefaultRequestProperties(headers)
        val probe = ExoPlayer.Builder(context)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http)))
            .build()
        probing = probe
        val started = SystemClock.elapsedRealtime()
        var done = false
        lateinit var timeout: Runnable
        fun finish(text: String) {
            if (done) return
            done = true
            main.removeCallbacks(timeout)
            // Released on the next loop turn, not from inside its own callback.
            main.post {
                probe.release()
                if (probing === probe) probing = null
            }
            result.success(text)
        }
        timeout = Runnable { finish("no READY after 15 s (state ${probe.playbackState})") }
        probe.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState != Player.STATE_READY) return
                val ms = SystemClock.elapsedRealtime() - started
                val d = probe.duration.takeIf { it > 0 }?.let { "${it / 1000} s" } ?: "unknown"
                finish("READY in $ms ms · duration $d")
            }

            override fun onPlayerError(error: PlaybackException) = finish("FAILED: ${describe(error)}")
        })
        probe.playWhenReady = false
        probe.setMediaItem(MediaItem.fromUri(url))
        probe.prepare()
        main.postDelayed(timeout, 15_000L)
    }

    // ---------------------------------------------------------------- state out

    private fun snapshot(p: Player): Map<String, Any?> = mapOf(
        "positionMs" to p.currentPosition,
        "durationMs" to (p.duration.takeIf { it > 0 } ?: 0L),
        "bufferedMs" to p.bufferedPosition,
        // An empty player still reports index 0; -1 keeps it from naming a chapter.
        "index" to (if (p.mediaItemCount > 0) p.currentMediaItemIndex else -1),
        "itemId" to p.currentMediaItem?.mediaId,
        "playing" to p.isPlaying,
        "sessionAdded" to (PlaybackService.instance?.sessionTracked() ?: false),
        "notifications" to (PlaybackService.instance?.notificationState() ?: "unavailable"),
        "state" to when (p.playbackState) {
            Player.STATE_IDLE -> if (lastError != null) "error" else "idle"
            Player.STATE_BUFFERING -> "buffering"
            Player.STATE_READY -> if (p.playWhenReady) "playing" else "ready"
            Player.STATE_ENDED -> "completed"
            else -> "unknown"
        },
        "error" to lastError,
    )

    /**
     * PlaybackException.message is usually just "Source error"; the HTTP status
     * and the network failure live further down the cause chain. Only class
     * names, messages and response codes are read — never the DataSpec, which
     * carries the request headers — and query values are masked because a
     * signed link's token sits in the URL.
     */
    private fun describe(error: PlaybackException): String {
        val out = StringBuilder("${error.errorCodeName}: ${error.message}")
        val seen = mutableSetOf<Throwable>(error)
        var c = error.cause
        var depth = 0
        while (c != null && depth < 5 && seen.add(c)) {
            out.append(" <- ").append(c.javaClass.simpleName)
            if (c is HttpDataSource.InvalidResponseCodeException) {
                out.append(" HTTP ").append(c.responseCode)
            }
            c.message?.let { out.append(": ").append(it) }
            c = c.cause
            depth++
        }
        return out.toString()
            .replace(Regex("(?i)(bearer\\s+|[?&][^=&\\s]*=)[^&\\s\"']+"), "$1…")
    }

    private fun emit() {
        val p = player
        if (p == null) {
            // Say *why* there is nothing yet, so the app can show "connecting"
            // or the service's own failure instead of an empty loading state.
            val why = PlaybackService.initFailure ?: bindError
            sink?.success(
                mapOf(
                    "state" to if (why != null) "error" else "connecting",
                    "bound" to false,
                    "positionMs" to 0,
                    "durationMs" to 0,
                    // Unknown, not 0: a 0 here moved the app to chapter one.
                    "index" to -1,
                    "playing" to false,
                    "itemId" to null,
                    "error" to why,
                )
            )
            return
        }
        sink?.success(snapshot(p).plus("bound" to true))
    }

    override fun onEvents(player: Player, events: Player.Events) = emit()
    override fun onIsPlayingChanged(isPlaying: Boolean) = emit()
    override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) = emit()
    override fun onPlayerError(error: PlaybackException) {
        lastError = describe(error)
        emit()
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        // Runs before onEvents, so the snapshot it emits is already clean.
        if (playbackState == Player.STATE_READY) lastError = null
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
        probing?.release()
        probing = null
        sink = null
        runCatching { context.unbindService(connection) }
    }
}
