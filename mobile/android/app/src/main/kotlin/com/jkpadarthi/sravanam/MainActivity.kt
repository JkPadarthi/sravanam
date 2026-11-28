package com.jkpadarthi.sravanam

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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val b = MediaBridge(applicationContext)
        b.start(
            MethodChannel(messenger, "sravanam/media"),
            EventChannel(messenger, "sravanam/media/events"),
        )
        bridge = b
    }

    override fun onDestroy() {
        bridge?.release()
        bridge = null
        super.onDestroy()
    }
}
