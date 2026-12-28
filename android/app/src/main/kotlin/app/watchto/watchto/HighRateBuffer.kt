package app.watchto.watchto

internal object PlaybackBuffer {
    const val START_MS = 2_000
    const val REBUFFER_MS = 3_000
    const val LOW_MS = 5_000
    const val RESERVE_MS = 30_000
    const val MAX_MS = 45_000
    const val LIVE_MAX_MS = 8_000

    fun memoryLimit(heap: Long): Int = (heap / 4).coerceIn(16L shl 20, 192L shl 20).toInt()

    fun diskLimit(freeBytes: Long): Long {
        if (freeBytes < (1L shl 30)) return 0
        return (freeBytes / 8).coerceAtMost(384L shl 20)
    }
}

internal class HighRateBuffer {
    private var pinned = false
    private var startMs: Long? = null

    fun pin(edge: Int, fps: Float) {
        pinned = edge >= 1440 && fps >= 59f
        discontinuity()
    }

    fun discontinuity() {
        startMs = null
    }

    fun depleted(positionMs: Long, aheadMs: Long, speed: Float = 1f): Boolean {
        if (!pinned) return false
        if (aheadMs > PlaybackBuffer.LOW_MS * speed) {
            startMs = null
            return false
        }
        val start = startMs ?: positionMs.also { startMs = it }
        if (positionMs - start < 3000 * speed) return false
        pinned = false
        return true
    }
}
