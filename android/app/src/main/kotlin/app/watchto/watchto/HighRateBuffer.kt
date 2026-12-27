package app.watchto.watchto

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

    fun depleted(positionMs: Long, aheadMs: Long): Boolean {
        if (!pinned) return false
        val start = startMs ?: positionMs.also { startMs = it }
        if (positionMs - start < 1000 || aheadMs > 1250) return false
        pinned = false
        return true
    }
}
