package app.watchto.watchto

import org.junit.Assert.*
import org.junit.Test

class HighRateBufferTest {
    @Test fun skipsLowStorageAndBoundsTheSharedDiskCache() {
        assertEquals(0L, PlaybackBuffer.diskLimit(0))
        assertEquals(0L, PlaybackBuffer.diskLimit((1L shl 30) - 1))
        assertEquals(128L shl 20, PlaybackBuffer.diskLimit(1L shl 30))
        assertEquals(256L shl 20, PlaybackBuffer.diskLimit(2L shl 30))
        assertEquals(384L shl 20, PlaybackBuffer.diskLimit(Long.MAX_VALUE))
    }

    @Test fun suggestsAutoOnceOnlyAfterSustainedLowReserve() {
        for (edge in listOf(1440, 2160)) {
            val buffer = HighRateBuffer()
            buffer.pin(edge, 59.94f)
            assertFalse(buffer.depleted(12000, 20000))
            assertFalse(buffer.depleted(13000, 5000))
            assertFalse(buffer.depleted(14000, 1200))
            assertTrue(buffer.depleted(16000, 900))
            assertFalse(buffer.depleted(17000, 0))
        }
    }

    @Test fun protectsStartupSeeksAndOtherFormats() {
        val buffer = HighRateBuffer()
        buffer.pin(2160, 60f)
        assertFalse(buffer.depleted(0, 0))
        assertFalse(buffer.depleted(1000, 1300))
        buffer.discontinuity()
        assertFalse(buffer.depleted(60000, 0))
        assertFalse(buffer.depleted(61200, 0))
        assertTrue(buffer.depleted(63000, 0))
        for ((edge, fps) in listOf(1080 to 60f, 2160 to 30f, 1440 to 24f)) {
            buffer.pin(edge, fps)
            assertFalse(buffer.depleted(0, 10000))
            assertFalse(buffer.depleted(2000, 0))
        }
    }

    @Test fun accountsForSpeedAndCapsMemory() {
        val buffer = HighRateBuffer()
        buffer.pin(2160, 60f)
        assertFalse(buffer.depleted(0, 9000, 2f))
        assertFalse(buffer.depleted(3000, 7000, 2f))
        assertTrue(buffer.depleted(6000, 6000, 2f))
        assertEquals(32 shl 20, PlaybackBuffer.memoryLimit(128L shl 20))
        assertEquals(192 shl 20, PlaybackBuffer.memoryLimit(2048L shl 20))
        assertEquals(2000, PlaybackBuffer.START_MS)
        assertEquals(3000, PlaybackBuffer.REBUFFER_MS)
        assertEquals(30000, PlaybackBuffer.RESERVE_MS)
        assertEquals(45000, PlaybackBuffer.MAX_MS)
    }
}
