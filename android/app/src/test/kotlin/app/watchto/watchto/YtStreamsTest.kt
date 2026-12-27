package app.watchto.watchto

import java.util.Locale
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.*
import org.junit.Test
import org.schabi.newpipe.extractor.MediaFormat
import org.schabi.newpipe.extractor.services.youtube.ItagItem
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.StreamType
import org.schabi.newpipe.extractor.stream.VideoStream

class YtStreamsTest {
    private val signed = "https://edge.googlevideo.com/videoplayback?sig=A%2FB&itag=313"

    private fun item(id: Int) = ItagItem.getItag(id).apply {
        initStart = 0
        initEnd = 120
        indexStart = 121
        indexEnd = 499
    }

    @Test fun rejectsMissingReversedOrOverlappingRanges() {
        assertTrue(YtStreams.validRanges(0, 120, 121, 499))
        assertFalse(YtStreams.validRanges(0, 0, 0, 0))
        assertFalse(YtStreams.validRanges(-1, 120, 121, 499))
        assertFalse(YtStreams.validRanges(0, 120, 120, 499))
        assertFalse(YtStreams.validRanges(0, 120, 121, 121))
        assertFalse(YtStreams.validRanges(0, 120, 499, 121))
    }

    @Test fun manualDashKeepsIndexedFallbacksButNeverExceedsShortEdgeCap() {
        fun track(id: Int, edge: Int) = VideoStream.Builder().setId("$id").setContent(signed, true)
            .setMediaFormat(MediaFormat.WEBM).setIsVideoOnly(true).setResolution("${edge}p")
            .setItagItem(item(id).apply {
                width = edge
                height = edge * 16 / 9
                codec = "vp9"
            }).build()
        val tracks = listOf(track(313, 2160), track(271, 1440), track(248, 1080))
        assertEquals(tracks, YtStreams.dashLadder(tracks, 2160))
        assertEquals(tracks.drop(1), YtStreams.dashLadder(tracks, 1440))
        assertEquals(tracks.takeLast(1), YtStreams.dashLadder(tracks, 720))
        assertEquals(tracks, YtStreams.dashLadder(tracks, 0))
    }

    @Test fun changingQualityReusesVodMetadataUntilInvalidated() {
        val id = "cachedvideo"
        var requests = 0
        fun load(height: Int, live: Boolean = false) = YtStreams.resolve(id, height, false) {
            requests++
            val type = if (live) StreamType.LIVE_STREAM else StreamType.VIDEO_STREAM
            StreamInfo(0, signed, signed, type, id, "test", 0).apply {
                hlsUrl = "https://example.org/live.m3u8"
                audioStreams = emptyList()
                videoOnlyStreams = emptyList()
                videoStreams = listOf(720, 360).map { edge ->
                    VideoStream.Builder().setId("$edge").setContent(signed, true)
                        .setMediaFormat(MediaFormat.MPEG_4).setIsVideoOnly(false).setResolution("${edge}p")
                        .setItagItem(item(if (edge == 720) 22 else 18).apply {
                            width = edge * 16 / 9
                            this.height = edge
                            codec = "avc1"
                        }).build()
                }
            }
        }
        assertEquals("720p", load(720)["quality"])
        assertEquals("360p", load(360)["quality"])
        assertEquals(1, requests)
        YtStreams.invalidate(id)
        assertEquals("live", load(0, true)["quality"])
        assertEquals("live", load(0, true)["quality"])
        assertEquals(3, requests)
    }

    @Test fun includesBothIndexedTracksWithExactUrlsAndMetadata() {
        val video = VideoStream.Builder().setId("313").setContent(signed, true)
            .setMediaFormat(MediaFormat.WEBM).setIsVideoOnly(true).setResolution("2160p")
            .setItagItem(item(313).apply {
                width = 3840
                height = 2160
                fps = 30
                codec = "vp9"
                bitrate = 12000000
            }).build()
        val audio = AudioStream.Builder().setId("140").setContent("https://example.org/a", true)
            .setMediaFormat(MediaFormat.M4A).setAudioLocale(Locale.ENGLISH)
            .setItagItem(item(140).apply {
                codec = "mp4a.40.2"
                bitrate = 129000
                audioChannels = 2
                sampleRate = 44100
                audioLocale = Locale.ENGLISH
            }).build()
        assertNull(YtStreams.buildDash(60, listOf(video), emptyList()))
        val xml = requireNotNull(YtStreams.buildDash(60, listOf(video), listOf(audio)))
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(xml.byteInputStream())
        fun attribute(tag: String, name: String, index: Int = 0) =
            doc.getElementsByTagName(tag).item(index).attributes.getNamedItem(name).nodeValue
        assertEquals(signed, doc.getElementsByTagName("BaseURL").item(0).textContent)
        assertEquals("121-499", attribute("SegmentBase", "indexRange"))
        assertEquals("0-120", attribute("Initialization", "range", 1))
        assertEquals("v313", attribute("Representation", "id"))
        assertEquals("2160", attribute("Representation", "height"))
        assertEquals("30", attribute("Representation", "frameRate"))
        assertEquals("129000", attribute("Representation", "bandwidth", 1))
        assertEquals("en", attribute("AdaptationSet", "lang", 1))
        assertEquals("main", attribute("Role", "value"))
        assertEquals("2", attribute("AudioChannelConfiguration", "value"))
    }
}
