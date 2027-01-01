package app.watchto.watchto

import android.app.*
import android.content.Intent
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.*
import android.view.Surface

/** Hardware surface capture; no RGBA bitmaps or UI frame timers. */
class ShareService : Service() {
    companion object {
        var event: ((List<Int>?) -> Unit)? = null
        @Volatile var running = false
            private set
    }
    private val worker = HandlerThread("watchto-screen", android.os.Process.THREAD_PRIORITY_DISPLAY)
    private lateinit var handler: Handler
    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var encoder: MediaCodec? = null
    private var surface: Surface? = null
    private var wake: PowerManager.WakeLock? = null
    private var dimensions = Pair(0, 0)
    private var sequence = 0
    private var closed = false
    private val callback = object : MediaProjection.Callback() {
        override fun onStop() { stopSelf() }
        override fun onCapturedContentResize(width: Int, height: Int) { handler.post { resize(width, height) } }
    }
    override fun onBind(intent: Intent?) = null
    override fun onCreate() {
        super.onCreate()
        worker.start(); handler = Handler(worker.looper)
        if (Build.VERSION.SDK_INT >= 26) getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("screen", "Screen sharing", NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = androidx.core.app.NotificationCompat.Builder(this, "screen")
            .setSmallIcon(android.R.drawable.ic_menu_share).setContentTitle("Soul Watch is sharing your screen")
            .setContentIntent(open).setOngoing(true).build()
        startForeground(817, notification)
        running = true
        wake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "watchto:screen").apply { acquire() }
    }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val data = intent?.getParcelableExtra<Intent>("grant")
        if (data == null) { stopSelf(); return START_NOT_STICKY }
        if (projection != null) return START_NOT_STICKY
        runCatching {
            System.loadLibrary("watchto_media")
            projection = getSystemService(MediaProjectionManager::class.java).getMediaProjection(Activity.RESULT_OK, data)
            projection!!.registerCallback(callback, Handler(Looper.getMainLooper()))
            handler.post { resize(resources.displayMetrics.widthPixels, resources.displayMetrics.heightPixels) }
            handler.post(object : Runnable {
                override fun run() {
                    if (closed) return
                    if (!PartyMedia.screenEnabled()) stopSelf() else handler.postDelayed(this, 1000)
                }
            })
        }.onFailure { stopSelf() }
        return START_NOT_STICKY
    }
    override fun onConfigurationChanged(config: android.content.res.Configuration) {
        super.onConfigurationChanged(config)
        if (Build.VERSION.SDK_INT < 34) handler.post { resize(resources.displayMetrics.widthPixels, resources.displayMetrics.heightPixels) }
    }
    private fun resize(width: Int, height: Int) {
        if (closed || width < 1 || height < 1 || projection == null) return
        runCatching {
            val scale = minOf(1f, 1920f / maxOf(width, height), 1080f / minOf(width, height))
            val columns = maxOf(2, (width * scale).toInt() / 2 * 2)
            val rows = maxOf(2, (height * scale).toInt() / 2 * 2)
            if (dimensions == Pair(columns, rows)) return
            val fps = 60
            val codec = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.firstOrNull { info ->
                info.isEncoder && (Build.VERSION.SDK_INT < 29 || info.isHardwareAccelerated) &&
                    info.supportedTypes.any { it.equals(MediaFormat.MIMETYPE_VIDEO_AVC, true) } &&
                    runCatching { info.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC).videoCapabilities.areSizeAndRateSupported(columns, rows, fps.toDouble()) }.getOrDefault(false)
            } ?: error("A hardware AVC encoder supporting 60 fps is required")
            val capabilities = codec.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC)
            val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, columns, rows).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                // All-intra: packet loss and late joins never need an older frame.
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 0)
                setInteger(MediaFormat.KEY_BIT_RATE, capabilities.videoCapabilities.bitrateRange.clamp(maxOf(16_000_000, columns * rows * fps / 2)))
                setInteger(MediaFormat.KEY_PRIORITY, 0)
                setInteger(MediaFormat.KEY_OPERATING_RATE, fps)
                if (Build.VERSION.SDK_INT >= 26) setInteger(MediaFormat.KEY_LATENCY, 0)
                if (Build.VERSION.SDK_INT >= 29) setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
            }
            val next = MediaCodec.createByCodecName(codec.name)
            var config = byteArrayOf()
            next.setCallback(object : MediaCodec.Callback() {
                override fun onInputBufferAvailable(codec: MediaCodec, index: Int) {}
                override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) {
                    config = listOfNotNull(format.getByteBuffer("csd-0"), format.getByteBuffer("csd-1")).flatMap { buffer ->
                        val data = buffer.duplicate(); ByteArray(data.remaining()).also { data.get(it) }.asIterable()
                    }.toByteArray()
                }
                override fun onError(codec: MediaCodec, error: MediaCodec.CodecException) { stopSelf() }
                override fun onOutputBufferAvailable(codec: MediaCodec, index: Int, info: MediaCodec.BufferInfo) {
                    try {
                        if (codec !== encoder || info.size == 0 || info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) return
                        check(info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0) { "Encoder did not honor independent frames" }
                        val buffer = codec.getOutputBuffer(index) ?: return
                        buffer.position(info.offset); buffer.limit(info.offset + info.size)
                        PartyMedia.picture(ScreenPacket.encode(columns, rows, System.currentTimeMillis(), sequence++, config, buffer))
                    } catch (_: Exception) { stopSelf() }
                    finally { runCatching { codec.releaseOutputBuffer(index, false) } }
                }
            }, handler)
            try {
                next.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                val nextSurface = next.createInputSurface()
                next.start()
                val old = encoder; val oldSurface = surface
                encoder = next; surface = nextSurface; dimensions = Pair(columns, rows)
                val density = resources.displayMetrics.densityDpi
                if (display == null) display = projection!!.createVirtualDisplay("Soul Watch", columns, rows, density, DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, nextSurface, null, handler)
                else { display?.surface = null; display?.resize(columns, rows, density); display?.surface = nextSurface }
                runCatching { old?.stop() }; old?.release(); oldSurface?.release()
                event?.invoke(listOf(columns, rows))
            } catch (error: Exception) {
                runCatching { next.release() }; throw error
            }
        }.onFailure { stopSelf() }
    }
    override fun onDestroy() {
        running = false
        projection?.unregisterCallback(callback)
        projection?.stop(); projection = null
        handler.post {
            closed = true
            display?.release(); display = null
            runCatching { encoder?.stop() }; encoder?.release(); encoder = null
            surface?.release(); surface = null
            worker.quitSafely()
        }
        wake?.let { if (it.isHeld) it.release() }; wake = null
        event?.invoke(null)
        super.onDestroy()
    }
}
