package app.watchto.watchto

import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.assertNull
import org.junit.Test

class ExtractorTest {
    private val master = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="other",NAME="Other",URI="https://example.googlevideo.com/other.m3u8"
        #EXT-X-MEDIA:URI="https://example.googlevideo.com/dub.m3u8",TYPE=AUDIO,GROUP-ID="234",NAME="Dub"
        #EXT-X-MEDIA:URI="https://example.googlevideo.com/audio.m3u8",TYPE=AUDIO,GROUP-ID="234",NAME="Original",DEFAULT=YES
        #EXT-X-STREAM-INF:BANDWIDTH=12000000,RESOLUTION=2560x1440,FRAME-RATE=59.94,AUDIO="234"
        https://example.googlevideo.com/1440.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=32000000,RESOLUTION=3840x2160,FRAME-RATE=30,AUDIO="234"
        https://example.googlevideo.com/slow.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=26000000,RESOLUTION=3840x2160,FRAME-RATE=60,AUDIO="234"
        https://example.googlevideo.com/fast.m3u8?sig=a%2Fb
    """.trimIndent()

    @Test fun hlsHonorsQualityAndFrameRateAndIncludesOnlyPairedAudio() {
        val best = requireNotNull(WindowsHls.select(master, 0))
        assertEquals(60.0, best["fps"])
        assertEquals(listOf("Auto", "2160p", "1440p"), best["qualities"])
        val text = best["hlsMaster"] as String
        assertTrue(text.contains("fast.m3u8?sig=a%2Fb"))
        assertTrue(text.contains("audio.m3u8"))
        assertEquals(2, Regex("https://").findAll(text).count())
        val capped = requireNotNull(WindowsHls.select(master, 1440))
        assertEquals(59.94, capped["fps"])
        assertEquals("1440p", capped["quality"])
        assertTrue((capped["hlsMaster"] as String).contains("1440.m3u8"))
    }

    @Test fun hlsRejectsMissingAudioAndUntrustedUris() {
        assertNull(WindowsHls.select(master.replace("AUDIO=\"234\"", "AUDIO=\"missing\""), 0))
        assertNull(WindowsHls.select(master.replace("https://example.googlevideo.com", "file:///tmp"), 0))
        assertNull(WindowsHls.select(master.replace("example.googlevideo.com", "example.googlevideo.com.invalid"), 0))
    }

    @Test fun explicitDenialsAreNotDecoderFailures() {
        assertEquals("LOGIN_REQUIRED", extractionError(SecurityException("DENIED")))
        assertEquals("RATE_LIMITED", extractionError(SecurityException("RATE_LIMITED")))
        assertEquals("TIMEOUT", extractionError(java.net.SocketTimeoutException()))
    }

    @Test fun playbackBypassesBusySearchWorkersAndObsoleteSearchIsSkipped() {
        val entered = CountDownLatch(2)
        val release = CountDownLatch(1)
        val playback = CountDownLatch(1)
        val finished = CountDownLatch(2)
        val results = mutableListOf<Boolean>()
        val workers = ExtractorWorkers()
        try {
            repeat(2) {
                workers.submit("trending", it) {
                    entered.countDown()
                    release.await(5, TimeUnit.SECONDS)
                }
            }
            assertTrue(entered.await(2, TimeUnit.SECONDS))
            for (request in 3..4) {
                workers.submit("search", request) { current ->
                    synchronized(results) { results.add(current) }
                    finished.countDown()
                }
            }
            workers.submit("resolve", 5) { playback.countDown() }
            assertTrue(playback.await(2, TimeUnit.SECONDS))
        } finally {
            workers.close()
            release.countDown()
        }
        assertTrue(finished.await(2, TimeUnit.SECONDS))
        assertEquals(listOf(false, true), results.sorted())
    }
}
