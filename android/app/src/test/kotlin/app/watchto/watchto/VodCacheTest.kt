package app.watchto.watchto

import org.junit.Assert.*
import org.junit.Test

class VodCacheTest {
    private val media = "https://edge.googlevideo.com/videoplayback?itag=399&clen=100000&expire=123"

    @Test fun onlyCacheKnownLengthMedia() {
        assertTrue(VodCache.accepts(media))
        assertTrue(VodCache.accepts(media.replace("itag=399&", "")))
        for (url in listOf(
            "file:///cache/fixture.mp4", "http://localhost/index.m3u8", "not a URL",
            media.replace("https:", "http:"), media.replace(".com/", ".com.evil/"),
            media.replace(".com/", ".com:9090/"), media.replace("edge.", "name@edge."),
            media.replace("videoplayback", "index.m3u8"), media.replace("videoplayback", "live.mpd"),
            media.replace("clen=100000", "live=1"), media.replace("clen=100000", "clen=0"),
            media.replace("clen=", "otherclen=")
        )) assertFalse(url, VodCache.accepts(url))
    }

    @Test fun sameUrlReusesRangesButNeverMixTracksOrRefreshedLinks() {
        val key = VodCache.key(media)
        assertEquals(key, VodCache.key(media))
        assertNotEquals(key, VodCache.key(media.replace("399", "140")))
        assertNotEquals(key, VodCache.key(media.replace("123", "456")))
        assertFalse(key.contains("googlevideo"))
    }
}
