package app.watchto.watchto

import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.assertNull
import org.junit.Test
import org.schabi.newpipe.extractor.MediaFormat
import org.schabi.newpipe.extractor.services.youtube.ItagItem
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.StreamType
import org.schabi.newpipe.extractor.stream.VideoStream

class ExtractorTest {
    @Test fun manualProgressiveSelectionPrefersHighestFpsWithoutChangingDefault() {
        val id = "fpsfallback"
        val url = "https://example.googlevideo.com/track"
        val info = StreamInfo(0, url, url, StreamType.VIDEO_STREAM, id, "test", 0).apply {
            audioStreams = emptyList()
            videoOnlyStreams = emptyList()
            videoStreams = listOf(30, 60).map { rate ->
                VideoStream.Builder().setId("$rate").setContent("$url/$rate", true)
                    .setMediaFormat(MediaFormat.MPEG_4).setIsVideoOnly(false).setResolution("720p")
                    .setItagItem(ItagItem.getItag(22).apply {
                        width = 1280
                        height = 720
                        codec = "avc1"
                        fps = rate
                    }).build()
            }
        }
        try {
            assertEquals("$url/30", YtStreams.resolve(id, 720) { info }["streamUrl"])
            val manual = WindowsHls.resolve(id, 720, "resolveTracks")
            assertEquals("$url/60", manual["streamUrl"])
            assertEquals(60, manual["fps"])
        } finally {
            WindowsHls.invalidate(id)
        }
    }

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
        val best = requireNotNull(WindowsHls.select(master, 2160))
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

    @Test fun manualHlsKeepsOnlyEquivalentProfilesForAdapterSelection() {
        val mixed = master.replace("FRAME-RATE=60,", "FRAME-RATE=60,CODECS=\"vp09.00.51.08\",") + """

            #EXT-X-STREAM-INF:BANDWIDTH=33000000,RESOLUTION=3840x2160,FRAME-RATE=60,CODECS="vp09.02.51.10",AUDIO="234"
            https://example.googlevideo.com/ten.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=25000000,RESOLUTION=3840x2160,FRAME-RATE=60,CODECS="av01.0.12M.08",AUDIO="other"
            https://example.googlevideo.com/other-video.m3u8
        """.trimIndent()
        val choice = requireNotNull(WindowsHls.select(mixed, 2160))
        assertTrue((choice["hlsMaster"] as String).contains("ten.m3u8"))
        val alternative = (choice["alternatives"] as List<*>).single() as Map<*, *>
        assertEquals("vp09.00.51.08", alternative["codec"])
        val playlist = alternative["hlsMaster"] as String
        assertTrue(playlist.contains("fast.m3u8?sig=a%2Fb"))
        assertTrue(playlist.contains("audio.m3u8"))
        assertEquals(1, Regex("#EXT-X-STREAM-INF:").findAll(playlist).count())
        assertTrue((WindowsHls.select(mixed, 0)?.get("alternatives") as List<*>).isEmpty())
    }

    @Test fun manualHlsNeverSubstitutesAMissingResolution() {
        assertNull(WindowsHls.select(master, 1080))
        assertNull(WindowsHls.select(master, 4320))
    }

    @Test fun autoKeepsLadderAndPairedAudioButStartsLight() {
        val mixed = master + """

            #EXT-X-STREAM-INF:BANDWIDTH=1900000,RESOLUTION=1280x720,CODECS="avc1.4d401f,mp4a.40.2",AUDIO="other"
            https://example.googlevideo.com/720.m3u8
        """.trimIndent()
        val result = requireNotNull(WindowsHls.select(mixed, 0))
        val text = result["hlsMaster"] as String
        assertEquals("720p", result["quality"])
        assertEquals(4, Regex("#EXT-X-STREAM-INF:").findAll(text).count())
        assertEquals(2, Regex("#EXT-X-MEDIA:").findAll(text).count())
        assertTrue(text.contains("avc1.4d401f,mp4a.40.2"))
        assertTrue(text.contains("fast.m3u8?sig=a%2Fb"))
        assertTrue(!text.contains("dub.m3u8"))
    }

    @Test fun autoDoesNotStartOnHigherResolutionOrAnotherCodecWithTheSameBitrate() {
        val mixed = master + """

            #EXT-X-STREAM-INF:BANDWIDTH=1900000,RESOLUTION=1280x720,CODECS="avc1.4d401f,mp4a.40.2",AUDIO="234"
            https://example.googlevideo.com/720-avc.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=1900000,RESOLUTION=1280x720,CODECS="av01.0.05M.08,mp4a.40.2",AUDIO="234"
            https://example.googlevideo.com/720-av1.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=1800000,RESOLUTION=1920x1080,CODECS="av01.0.05M.08,mp4a.40.2",AUDIO="234"
            https://example.googlevideo.com/1080-av1.m3u8
        """.trimIndent()
        val auto = requireNotNull(WindowsHls.select(mixed, 0))["hlsMaster"] as String
        assertTrue(auto.contains("720-avc"))
        assertTrue(!auto.contains("-av1"))
        val manual = requireNotNull(WindowsHls.select(mixed, 1080))["hlsMaster"] as String
        assertTrue(manual.contains("1080-av1"))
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
