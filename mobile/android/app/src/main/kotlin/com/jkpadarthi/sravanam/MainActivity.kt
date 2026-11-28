package com.jkpadarthi.sravanam

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Plain FlutterActivity plus one bridge to Media3.
 *
 * Playback lives in PlaybackService (a MediaSessionService), not here and not in
 * the Flutter engine: this activity only wires the channels, so the UI can be
 * killed and audio keeps going. Do NOT switch this to audio_service's
 * AudioServiceActivity — that base class hands Flutter the SERVICE's cached
 * engine, which silently unregisters the plugins the app runs on.
 */
class MainActivity : FlutterActivity() {

    private var bridge: MediaBridge? = null
    private var downloads: DownloadNotifier? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        askForNotifications()
    }

    /**
     * Android 13+ needs POST_NOTIFICATIONS at runtime — the manifest entry alone is
     * not a grant, and without it the playback notification is dropped silently,
     * which looks exactly like "the app has no media notification".
     */
    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        if (!granted) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIFICATIONS)
        }
    }

    private companion object {
        const val REQ_NOTIFICATIONS = 1001
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val b = MediaBridge(applicationContext)
        b.start(
            MethodChannel(messenger, "sravanam/media"),
            EventChannel(messenger, "sravanam/media/events"),
        )
        bridge = b

        val d = DownloadNotifier(applicationContext)
        // A fresh engine has no downloads running; anything still shown is a
        // leftover from a process that died before it could clear.
        d.clear()
        MethodChannel(messenger, "sravanam/downloads").setMethodCallHandler(d)
        downloads = d
    }

    override fun onDestroy() {
        bridge?.release()
        bridge = null
        // The engine, and every download in its isolate, goes with this activity
        // while the process may live on for playback: say so instead of leaving
        // "Downloading" frozen in the shade.
        downloads?.clear()
        downloads = null
        super.onDestroy()
    }
}
