package app.watchto.watchto

import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Rect
import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import io.flutter.view.TextureRegistry
import java.util.concurrent.atomic.AtomicBoolean

/** Compressed frames go from Rust directly to the native decoder surface. */
class ScreenTexture(registry: TextureRegistry, private val resized: (Int, Int) -> Unit) {
    private val output = registry.createSurfaceProducer()
    val id: Long get() = output.id()
    private val worker = HandlerThread("watchto-screen-output", android.os.Process.THREAD_PRIORITY_DISPLAY)
    private val handler: Handler
    private val available = AtomicBoolean(true)
    private val closed = AtomicBoolean(false)
    private var decoder: MediaCodec? = null
    private var size = Pair(0, 0)
    private val info = MediaCodec.BufferInfo()
    private val tick = object : Runnable {
        override fun run() {
            if (closed.get()) return
            try {
                if (available.get()) {
                    drain()
                    val packet = PartyMedia.takePicture()
                    if (packet != null) render(packet)
                }
            } catch (_: Exception) { releaseDecoder() }
            handler.postDelayed(this, 4)
        }
    }
    init {
        worker.start(); handler = Handler(worker.looper)
        output.setSize(1920, 1080)
        output.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() { available.set(true) }
            override fun onSurfaceCleanup() { available.set(false); handler.post { releaseDecoder() } }
        })
        handler.post(tick)
    }
    private fun dimensions(width: Int, height: Int) {
        if (size == Pair(width, height)) return
        size = Pair(width, height); output.setSize(width, height); resized(width, height)
    }
    private fun render(packet: ByteArray) {
        val header = ScreenPacket.header(packet)
        if (header == null) {
            if (packet.size < 2 || packet[0] != 0xff.toByte() || packet[1] != 0xd8.toByte()) return
            releaseDecoder()
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(packet, 0, packet.size, bounds)
            if (bounds.outWidth !in 1..4096 || bounds.outHeight !in 1..4096) return
            val bitmap = BitmapFactory.decodeByteArray(packet, 0, packet.size) ?: return
            try {
                dimensions(bitmap.width, bitmap.height)
                val surface = output.surface
                val canvas = if (Build.VERSION.SDK_INT >= 26) surface.lockHardwareCanvas() else surface.lockCanvas(null)
                try { canvas.drawColor(Color.BLACK); canvas.drawBitmap(bitmap, null, Rect(0, 0, canvas.width, canvas.height), null) }
                finally { surface.unlockCanvasAndPost(canvas) }
            } finally { bitmap.recycle() }
            return
        }
        if (decoder == null || size != Pair(header.width, header.height)) {
            releaseDecoder(); dimensions(header.width, header.height)
            val codec = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            try {
                val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, header.width, header.height).apply {
                    setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, ScreenPacket.MAX_BYTES)
                    setInteger(MediaFormat.KEY_PRIORITY, 0)
                    if (Build.VERSION.SDK_INT >= 30) setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
                }
                codec.configure(format, output.surface, null, 0); codec.start(); decoder = codec
            } catch (error: Exception) { codec.release(); throw error }
        }
        val codec = decoder ?: return
        val index = codec.dequeueInputBuffer(0)
        if (index < 0) return // Keep the live edge; independent frames need no recovery chain.
        val buffer = codec.getInputBuffer(index)!!
        val length = packet.size - ScreenPacket.HEADER
        if (length > buffer.remaining()) { codec.queueInputBuffer(index, 0, 0, 0, 0); return }
        buffer.put(packet, ScreenPacket.HEADER, length)
        codec.queueInputBuffer(index, 0, length, header.sentMs * 1000, 0)
        drain()
    }
    private fun drain() {
        val codec = decoder ?: return
        var pending = -1
        while (true) {
            val next = codec.dequeueOutputBuffer(info, 0)
            if (next >= 0) {
                if (pending >= 0) codec.releaseOutputBuffer(pending, false)
                pending = next
            } else if (next != MediaCodec.INFO_OUTPUT_FORMAT_CHANGED && next != MediaCodec.INFO_OUTPUT_BUFFERS_CHANGED) break
        }
        if (pending >= 0) codec.releaseOutputBuffer(pending, true)
    }
    private fun releaseDecoder() {
        runCatching { decoder?.stop() }; runCatching { decoder?.release() }; decoder = null
    }
    fun close() {
        if (!closed.compareAndSet(false, true)) return
        available.set(false)
        handler.removeCallbacks(tick)
        handler.post { releaseDecoder(); output.release(); worker.quitSafely() }
    }
}
