package app.watchto.watchto

import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import android.widget.FrameLayout
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlaybackException
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.dash.DashMediaSource
import androidx.media3.exoplayer.dash.manifest.DashManifestParser
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MergingMediaSource
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.view.TextureRegistry

@androidx.annotation.OptIn(UnstableApi::class)
class Media3ViewFactory(private val messenger: BinaryMessenger) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    private val textures = mutableMapOf<Long, Media3View>()

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        Media3View(context, viewId.toString(), messenger)

    fun createTexture(context: Context, registry: TextureRegistry): Long? {
        if (Build.VERSION.SDK_INT < 29) return null
        var output: TextureRegistry.SurfaceProducer? = null
        return try {
            output = registry.createSurfaceProducer()
            val id = output.id()
            check(output.surface.isValid)
            textures[id] = Media3View(context, "texture-$id", messenger, output) { textures.remove(id) }
            id
        } catch (error: Exception) {
            output?.release()
            Log.w("WatchtoMedia3", "Texture unavailable; using PlayerView", error)
            null
        }
    }

    fun closeTextures() = textures.values.toList().forEach { it.dispose() }
}

@androidx.annotation.OptIn(UnstableApi::class)
private class Media3View(
    context: Context, viewId: String, messenger: BinaryMessenger,
    private val output: TextureRegistry.SurfaceProducer? = null,
    private val onRelease: () -> Unit = {}
) : PlatformView, TextureRegistry.SurfaceProducer.Callback,
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, Player.Listener, AnalyticsListener {
    private val root = if (output == null) FrameLayout(context) else null
    private val playerView = if (output == null) PlayerView(context) else null
    private val channel = MethodChannel(messenger, "watchto/media3/$viewId")
    private val events = EventChannel(messenger, "watchto/media3/$viewId/events")
    private val handler = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var droppedFrames = 0L
    private var closed = false
    private var waitingForSurface = false
    private val player: ExoPlayer
    private val directSource: DefaultDataSource.Factory
    private val cachedSource: DefaultDataSource.Factory
    private val selector = DefaultTrackSelector(context)
    private var revision = -1
    private var pending: MethodChannel.Result? = null
    private var requireAudio = false
    private var manualDash = false
    private val highRateBuffer = HighRateBuffer()
    private var decoderFallback: TrackSelectionOverride? = null
    private val timeout = Runnable { failLoad("MEDIA_TIMEOUT") }
    private val tick = Runnable { emit() }

    init {
        playerView?.useController = false
        playerView?.resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        root?.addView(playerView, FrameLayout.LayoutParams(-1, -1))
        val http = DefaultHttpDataSource.Factory()
            .setUserAgent(WatchtoDownloader.BROWSER_UA)
            .setConnectTimeoutMs(12_000)
            .setReadTimeoutMs(20_000)
            .setAllowCrossProtocolRedirects(true)
            .setDefaultRequestProperties(mapOf("Referer" to "https://www.youtube.com/", "Origin" to "https://www.youtube.com"))
        directSource = DefaultDataSource.Factory(context, http)
        cachedSource = DefaultDataSource.Factory(context, VodCache.factory(context, http))
        val renderers = DefaultRenderersFactory(context).setEnableDecoderFallback(true)
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(15_000, 50_000, 1_000, 2_000)
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()
        player = ExoPlayer.Builder(context)
            .setLoadControl(loadControl)
            .setRenderersFactory(renderers)
            .setTrackSelector(selector)
            .setMediaSourceFactory(DefaultMediaSourceFactory(directSource))
            .build()
        try {
            if (output != null) {
                output.setCallback(this)
                player.setVideoSurface(output.surface)
            } else {
                playerView?.player = player
            }
        } catch (error: Exception) {
            output?.setCallback(null)
            player.release()
            throw error
        }
        player.addListener(this)
        player.addAnalyticsListener(this)
        channel.setMethodCallHandler(this)
        events.setStreamHandler(this)
    }

    override fun getView(): View = checkNotNull(root)

    override fun onSurfaceCleanup() {
        if (closed || waitingForSurface) return
        waitingForSurface = true
        player.clearVideoSurface()
    }

    override fun onSurfaceAvailable() {
        if (closed || !waitingForSurface || output == null) return
        player.setVideoSurface(output.surface)
        waitingForSurface = false
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "load" -> {
                    val args = call.arguments as Map<*, *>
                    revision = (args["revision"] as Number).toInt()
                    pending = result
                    droppedFrames = 0
                    val dash = args["dash"] as? String
                    val url = args["url"] as? String
                    val audio = args["audio"] as? String
                    requireAudio = audio != null || dash != null
                    val maxHeight = (args["maxHeight"] as? Number)?.toInt() ?: 0
                    manualDash = maxHeight > 0 && !dash.isNullOrBlank()
                    highRateBuffer.pin(0, 0f)
                    decoderFallback = null
                    val limit = if (maxHeight > 0 && dash == null && audio == null) maxHeight else Int.MAX_VALUE
                    selector.parameters = selector.buildUponParameters()
                        .clearOverridesOfType(C.TRACK_TYPE_VIDEO)
                        .clearViewportSizeConstraints()
                        .setMaxVideoSize(Int.MAX_VALUE, limit)
                        .setExceedVideoConstraintsIfNecessary(false)
                        .setExceedRendererCapabilitiesIfNecessary(false)
                        .build()
                    val dataSource = if (args["live"] == false) cachedSource else directSource
                    val source = if (!dash.isNullOrBlank()) {
                        val manifest = dash.byteInputStream().use { DashManifestParser().parse(Uri.EMPTY, it) }
                        DashMediaSource.Factory(dataSource).createMediaSource(manifest)
                    } else {
                        val factory = DefaultMediaSourceFactory(dataSource)
                        val video = factory.createMediaSource(MediaItem.fromUri(requireNotNull(url)))
                        if (audio == null) video else MergingMediaSource(
                            video, factory.createMediaSource(MediaItem.fromUri(audio)))
                    }
                    val startMs = (args["startMs"] as? Number)?.toLong()
                    if (startMs == null) player.setMediaSource(source) else player.setMediaSource(source, startMs)
                    handler.postDelayed(timeout, 30_000)
                    player.prepare()
                }
                "cover" -> {
                    playerView?.resizeMode = if (call.arguments == true) AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                        else AspectRatioFrameLayout.RESIZE_MODE_FIT
                    result.success(null)
                }
                "stop" -> { reset(); result.success(null) }
                "play" -> { player.play(); result.success(null) }
                "pause" -> { player.pause(); result.success(null) }
                "seek" -> { player.seekTo((call.arguments as Number).toLong()); result.success(null) }
                "rate" -> { player.setPlaybackSpeed((call.arguments as Number).toFloat()); result.success(null) }
                "volume" -> { player.volume = (call.arguments as Number).toFloat().coerceIn(0f, 1f); result.success(null) }
                "repeat" -> { player.repeatMode = if (call.arguments == true) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF; result.success(null) }
                "dispose" -> { result.success(null); dispose() }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            if (pending === result) failLoad("SOURCE_${error.javaClass.simpleName}")
            else result.error("media3", error.javaClass.simpleName, null)
        }
    }

    private fun reset() {
        handler.removeCallbacks(tick)
        handler.removeCallbacks(timeout)
        pending?.error("cancelled", "Load replaced", null)
        pending = null
        revision = -1
        decoderFallback = null
        player.pause()
        player.stop()
        player.clearMediaItems()
    }

    private fun failLoad(reason: String, httpStatus: Int? = null) {
        handler.removeCallbacks(timeout)
        val result = pending
        pending = null
        Log.w("WatchtoMedia3", "revision=$revision $reason dropped=$droppedFrames")
        if (result != null) result.error("media3", reason, null) else emit(reason, httpStatus)
        player.stop()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events; emit() }
    override fun onCancel(arguments: Any?) { sink = null; handler.removeCallbacks(tick) }
    override fun onTracksChanged(tracks: Tracks) {
        if (pending == null || !manualDash || tracks.groups.isEmpty()) return
        var best: TrackSelectionOverride? = null
        var bestEdge = 0
        var fallbackEdge = 0
        for (group in tracks.groups) {
            if (group.type != C.TRACK_TYPE_VIDEO) continue
            for (index in 0 until group.length) {
                val format = group.getTrackFormat(index)
                val edge = minOf(format.width, format.height)
                if (!group.isTrackSupported(index)) {
                    Log.d("WatchtoMedia3", "${edge}p ${format.codecs} support=${group.getTrackSupport(index)}")
                    continue
                }
                if (edge > bestEdge || (edge == bestEdge && group.isTrackSelected(index))) {
                    best = TrackSelectionOverride(group.mediaTrackGroup, index)
                    bestEdge = edge
                }
                if (edge > fallbackEdge && edge <= 1080) {
                    decoderFallback = TrackSelectionOverride(group.mediaTrackGroup, index)
                    fallbackEdge = edge
                }
            }
        }
        manualDash = false
        if (bestEdge <= 1080) decoderFallback = null
        if (best != null) {
            val selected = best.mediaTrackGroup.getFormat(best.trackIndices.first())
            highRateBuffer.pin(bestEdge, selected.frameRate)
            selector.parameters = selector.buildUponParameters().setOverrideForType(best).build()
        }
    }

    override fun onEvents(player: Player, events: Player.Events) {
        if (events.contains(Player.EVENT_POSITION_DISCONTINUITY)) highRateBuffer.discontinuity()
        if (events.contains(Player.EVENT_PLAYBACK_STATE_CHANGED)) {
            Log.d("WatchtoMedia3", "revision=$revision state=${player.playbackState} aheadMs=${player.totalBufferedDuration} dropped=$droppedFrames")
        }
        if (events.containsAny(Player.EVENT_PLAYBACK_STATE_CHANGED, Player.EVENT_IS_PLAYING_CHANGED,
                Player.EVENT_POSITION_DISCONTINUITY, Player.EVENT_TRACKS_CHANGED,
                Player.EVENT_VIDEO_SIZE_CHANGED, Player.EVENT_TIMELINE_CHANGED)) emit()
    }
    override fun onPlayerError(error: PlaybackException) {
        val fallback = decoderFallback
        val format = (error as? ExoPlaybackException)?.rendererFormat
        if (fallback != null && format != null && minOf(format.width, format.height) > 1080 &&
            (error.errorCode == PlaybackException.ERROR_CODE_DECODER_INIT_FAILED ||
                error.errorCode == PlaybackException.ERROR_CODE_DECODING_FAILED)) {
            decoderFallback = null
            highRateBuffer.pin(0, 0f)
            Log.w("WatchtoMedia3", "revision=$revision ${error.errorCodeName}; retrying supported video")
            selector.parameters = selector.buildUponParameters().setOverrideForType(fallback).build()
            player.prepare()
            return
        }
        val chain = generateSequence(error.cause) { it.cause }.take(5).toList()
        val response = chain.filterIsInstance<HttpDataSource.InvalidResponseCodeException>().firstOrNull()
        val causes = chain.joinToString(" <- ") {
            if (it is HttpDataSource.InvalidResponseCodeException) "HTTP ${it.responseCode}" else it.javaClass.simpleName
        }
        val status = when {
            response == null -> if (error.errorCode == PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS) 0 else null
            response.headerFields.keys.any { it.equals("Retry-After", ignoreCase = true) } -> null
            else -> response.responseCode
        }
        failLoad("${error.errorCodeName}: $causes", status)
    }

    override fun onDroppedVideoFrames(eventTime: AnalyticsListener.EventTime, droppedVideoFrames: Int, elapsedMs: Long) {
        droppedFrames += droppedVideoFrames
        Log.d("WatchtoMedia3", "revision=$revision dropped=$droppedFrames")
    }

    private fun emit(error: String? = null, httpStatus: Int? = null) {
        if (closed || revision < 0) return
        handler.removeCallbacks(tick)
        val video = player.videoFormat
        val result = pending
        if (result != null && player.playbackState == Player.STATE_READY) {
            val tracks = player.currentTracks
            if (!tracks.isTypeSelected(C.TRACK_TYPE_VIDEO)) {
                failLoad("No supported video track")
                return
            }
            if (requireAudio && !tracks.isTypeSelected(C.TRACK_TYPE_AUDIO)) {
                failLoad("No supported audio track")
                return
            }
            handler.removeCallbacks(timeout)
            pending = null
            result.success(null)
            Log.d("WatchtoMedia3", "revision=$revision video=${video?.width}x${video?.height} ${video?.codecs} fps=${video?.frameRate} audio=${player.audioFormat?.codecs}")
        }
        if (sink == null || pending != null) return
        if (error == null && player.playWhenReady &&
            (player.isPlaying || player.playbackState == Player.STATE_BUFFERING) &&
            player.duration - player.currentPosition > 3000 &&
            highRateBuffer.depleted(player.currentPosition, player.totalBufferedDuration)) {
            Log.d("WatchtoMedia3", "revision=$revision 60fps buffer low; adapting within DASH cap")
            selector.parameters = selector.buildUponParameters().clearOverridesOfType(C.TRACK_TYPE_VIDEO).build()
        }
        if (error == null && (player.isPlaying || player.playbackState == Player.STATE_BUFFERING)) {
            handler.postDelayed(tick, if (player.playbackParameters.speed > 1f) 500L else 1000L)
        }
        val size = player.videoSize
        sink?.success(mapOf(
            "revision" to revision,
            "positionMs" to player.currentPosition,
            "durationMs" to player.duration.coerceAtLeast(0),
            "bufferedMs" to player.bufferedPosition,
            "buffering" to (player.playbackState == Player.STATE_BUFFERING),
            "playing" to player.isPlaying,
            "completed" to (player.playbackState == Player.STATE_ENDED),
            "width" to video?.width,
            "height" to video?.height,
            "aspect" to if (output != null && size.width > 0 && size.height > 0)
                size.width * size.pixelWidthHeightRatio.toDouble() / size.height else null,
            "rotation" to if (output?.handlesCropAndRotation() == false) video?.rotationDegrees else 0,
            "fps" to video?.frameRate,
            "codec" to video?.codecs,
            "droppedFrames" to droppedFrames,
            "httpStatus" to httpStatus,
            "error" to error
        ))
    }

    override fun dispose() {
        if (closed) return
        closed = true
        reset()
        channel.setMethodCallHandler(null)
        events.setStreamHandler(null)
        playerView?.player = null
        output?.setCallback(null)
        player.release()
        output?.release()
        root?.removeAllViews()
        onRelease()
    }
}
