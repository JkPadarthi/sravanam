package com.jkpadarthi.sravanam

import io.flutter.embedding.android.FlutterActivity

/**
 * Plain FlutterActivity. Do NOT switch this to audio_service's
 * AudioServiceActivity unless audio_service is actually initialised: that base
 * class hands Flutter the SERVICE's cached engine, so without a handler the
 * plugins never register on the engine the app runs on and playback comes up
 * silent with duration 0.
 */
class MainActivity : FlutterActivity()
