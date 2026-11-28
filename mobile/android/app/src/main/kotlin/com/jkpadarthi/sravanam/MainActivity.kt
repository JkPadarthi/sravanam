package com.jkpadarthi.sravanam

import com.ryanheise.audioservice.AudioServiceActivity

/**
 * AudioServiceActivity, not FlutterActivity: audio_service needs the host
 * activity to cooperate with its media service, otherwise the service never
 * comes up and the first setAudioSources() fails.
 */
class MainActivity : AudioServiceActivity()
