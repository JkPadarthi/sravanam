package com.jkpadarthi.sravanam

import com.ryanheise.audioservice.AudioServiceActivity

/**
 * Must extend AudioServiceActivity, not FlutterActivity.
 *
 * audio_service runs the media session in a second Flutter engine hosted by
 * com.ryanheise.audioservice.AudioService. AudioServiceActivity is what hands
 * this activity that shared engine; with a plain FlutterActivity the service
 * never connects and JustAudioBackground.init() never completes.
 */
class MainActivity : AudioServiceActivity()
