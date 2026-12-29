package app.watchto.watchto

import org.junit.Assert.*
import org.junit.Test

class VoiceFramesTest {
    @Test fun partialCaptureKeepsEverySampleInOrder() {
        val frame = ShortArray(960)
        val lengths = ArrayDeque(listOf(137, 300, 523))
        val offsets = mutableListOf<Int>()
        assertTrue(transferVoiceFrame(frame, { true }) { buffer, offset, remaining ->
            offsets.add(offset)
            val count = lengths.removeFirst()
            assertTrue(count <= remaining)
            repeat(count) { index -> buffer[offset + index] = (offset + index).toShort() }
            count
        })
        assertEquals(listOf(0, 137, 437), offsets)
        assertArrayEquals(ShortArray(960) { it.toShort() }, frame)
    }

    @Test fun partialOutputDoesNotDropOrRepeatSamples() {
        val frame = ShortArray(960) { (it - 480).toShort() }
        val output = mutableListOf<Short>()
        assertTrue(transferVoiceFrame(frame, { true }) { buffer, offset, remaining ->
            val count = minOf(111, remaining)
            output.addAll(buffer.slice(offset until offset + count))
            count
        })
        assertArrayEquals(frame, output.toShortArray())
    }

    @Test fun errorsZeroAndInvalidCountsTerminateWithoutSpinning() {
        for (result in listOf(-6, -3, -1, 0, 961)) {
            var calls = 0
            assertFalse(transferVoiceFrame(ShortArray(960), { true }) { _, _, _ ->
                calls++
                result
            })
            assertEquals(1, calls)
        }
    }

    @Test fun cancellationNeverPublishesPartialCapture() {
        var running = true
        var calls = 0
        assertFalse(transferVoiceFrame(ShortArray(960), { running }) { _, _, _ ->
            calls++
            running = false
            100
        })
        assertEquals(1, calls)
    }
}
