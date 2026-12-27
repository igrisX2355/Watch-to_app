package app.watchto.watchto

import org.junit.Assert.*
import org.junit.Test

class HighRateBufferTest {
    @Test fun allowsAdaptationOnDepletionOncePerManualHighRateStream() {
        for (edge in listOf(1440, 2160)) {
            val buffer = HighRateBuffer()
            buffer.pin(edge, 59.94f)
            assertFalse(buffer.depleted(12000, 20000))
            assertFalse(buffer.depleted(13000, 5000))
            assertTrue(buffer.depleted(14000, 1200))
            assertFalse(buffer.depleted(15000, 0))
        }
    }

    @Test fun protectsStartupSeeksAndOtherFormats() {
        val buffer = HighRateBuffer()
        buffer.pin(2160, 60f)
        assertFalse(buffer.depleted(0, 0))
        assertFalse(buffer.depleted(1000, 1300))
        buffer.discontinuity()
        assertFalse(buffer.depleted(60000, 0))
        assertTrue(buffer.depleted(61200, 0))
        for ((edge, fps) in listOf(1080 to 60f, 2160 to 30f, 1440 to 24f)) {
            buffer.pin(edge, fps)
            assertFalse(buffer.depleted(0, 10000))
            assertFalse(buffer.depleted(2000, 0))
        }
    }
}
