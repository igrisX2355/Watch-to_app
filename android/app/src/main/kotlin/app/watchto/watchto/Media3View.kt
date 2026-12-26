package app.watchto.watchto

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.FrameLayout
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionParameters
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import io.flutter.plugin.common.StandardMessageCodec
import java.io.File

class Media3ViewFactory(private val messenger: BinaryMessenger) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        Media3View(context, viewId, messenger)
}

@OptIn(UnstableApi::class)
private class Media3View(private val context: Context, private val viewId: Int, messenger: BinaryMessenger) : PlatformView,
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, Player.Listener, AnalyticsListener {
    private val root = FrameLayout(context)
    private val playerView = PlayerView(context)
    private val channel = MethodChannel(messenger, "watchto/media3/$viewId")
    private val events = EventChannel(messenger, "watchto/media3/$viewId/events")
    private val handler = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var droppedFrames = 0L
    private var closed = false
    private val player: ExoPlayer
    private val tick = object : Runnable {
        override fun run() {
            if (closed) return
            emit()
            handler.postDelayed(this, 500)
        }
    }

    init {
        playerView.useController = false
        playerView.resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        root.addView(playerView, FrameLayout.LayoutParams(-1, -1))
        val http = DefaultHttpDataSource.Factory()
            .setUserAgent(WatchtoDownloader.BROWSER_UA)
            .setConnectTimeoutMs(12_000)
            .setReadTimeoutMs(20_000)
            .setAllowCrossProtocolRedirects(true)
            .setDefaultRequestProperties(mapOf("Referer" to "https://www.youtube.com/", "Origin" to "https://www.youtube.com"))
        val sourceFactory = DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http))
        player = ExoPlayer.Builder(context).setMediaSourceFactory(sourceFactory).build()
        playerView.player = player
        player.addListener(this)
        player.addAnalyticsListener(this)
        channel.setMethodCallHandler(this)
        events.setStreamHandler(this)
        handler.post(tick)
    }

    override fun getView(): View = root

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "load" -> {
                    val args = call.arguments as Map<*, *>
                    val dash = args["dash"] as? String
                    val url = args["url"] as? String
                    val maxHeight = (args["maxHeight"] as? Number)?.toInt() ?: 0
                    player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
                        .setMaxVideoSize(if (maxHeight > 0) maxHeight * 2 else Int.MAX_VALUE,
                            if (maxHeight > 0) maxHeight else Int.MAX_VALUE)
                        .build()
                    val item = if (!dash.isNullOrBlank()) {
                        val file = File(context.cacheDir, "watchto-${viewId}.mpd")
                        file.writeText(dash)
                        MediaItem.fromUri(Uri.fromFile(file))
                    } else MediaItem.fromUri(url ?: error("Missing stream URL"))
                    player.setMediaItem(item)
                    player.prepare()
                    result.success(null)
                }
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
            result.error("media3", error.message ?: "Media3 operation failed", null)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events; emit() }
    override fun onCancel(arguments: Any?) { sink = null }
    override fun onIsPlayingChanged(isPlaying: Boolean) = emit()
    override fun onPlaybackStateChanged(playbackState: Int) = emit()
    override fun onPlayerError(error: PlaybackException) { emit(error.message ?: "Playback failed") }

    override fun onDroppedVideoFrames(eventTime: AnalyticsListener.EventTime, droppedVideoFrames: Int, elapsedMs: Long) {
        droppedFrames += droppedVideoFrames
        emit()
    }

    private fun emit(error: String? = null) {
        val tracks = player.currentTracks
        var width = 0
        var height = 0
        var fps = 0f
        var codec: String? = null
        for (group in tracks.groups) {
            if (group.type != C.TRACK_TYPE_VIDEO) continue
            for (index in 0 until group.length) {
                if (!group.isTrackSelected(index)) continue
                val format = group.getTrackFormat(index)
                width = format.width
                height = format.height
                fps = format.frameRate
                codec = format.codecs
            }
        }
        sink?.success(mapOf(
            "positionMs" to player.currentPosition,
            "durationMs" to player.duration.coerceAtLeast(0),
            "bufferedMs" to player.bufferedPosition,
            "buffering" to (player.playbackState == Player.STATE_BUFFERING),
            "playing" to player.isPlaying,
            "completed" to (player.playbackState == Player.STATE_ENDED),
            "width" to width,
            "height" to height,
            "fps" to fps,
            "codec" to codec,
            "droppedFrames" to droppedFrames,
            "error" to error
        ))
    }

    override fun dispose() {
        if (closed) return
        closed = true
        handler.removeCallbacks(tick)
        channel.setMethodCallHandler(null)
        events.setStreamHandler(null)
        playerView.player = null
        player.release()
        File(context.cacheDir, "watchto-${viewId}.mpd").delete()
        root.removeAllViews()
    }
}
