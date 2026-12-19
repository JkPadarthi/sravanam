package com.jkpadarthi.sravanam

import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.ResolvingDataSource

/**
 * The Authorization header for media requests, read at the moment each request
 * is OPENED — not once per queue.
 *
 * Access tokens live 15 minutes, but ExoPlayer keeps opening connections for a
 * long chapter (a Range request after every seek, buffer refill or dropped
 * connection) for an hour or more. A header copied into the data source at
 * setQueue time would make every request after minute 15 a 401. Flutter pushes
 * each rotated token here (`setAuth`), and [resolver] stamps the current one
 * on every request as it opens, so playback and seeking keep working without
 * reloading the queue.
 *
 * Signed links (`?…&sig=…` from GET /media/{id}/url) are sent WITHOUT the
 * header: the server checks a bearer first, and an expired bearer would fail a
 * request whose signature is still good. The app gives the current chapter and
 * the next few signed links (valid for hours), so they keep playing even when
 * the Flutter engine is gone (app swiped away) and nothing can refresh tokens.
 */
@androidx.media3.common.util.UnstableApi
object AuthHeader {
    @Volatile
    var value: String? = null

    val resolver = ResolvingDataSource.Resolver { spec -> apply(spec) }

    fun apply(spec: DataSpec): DataSpec {
        val v = value ?: return spec
        val scheme = spec.uri.scheme ?: return spec
        if (scheme != "https" && scheme != "http") return spec
        if (spec.uri.getQueryParameter("sig") != null) return spec
        return spec.withAdditionalHeaders(mapOf("Authorization" to v))
    }
}
