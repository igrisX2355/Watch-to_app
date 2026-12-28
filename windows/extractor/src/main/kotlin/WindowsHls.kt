package app.watchto.watchto

import java.net.HttpURLConnection
import java.net.URI
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.StreamType

internal object WindowsHls {
    private data class CachedMaster(val id: String, val at: Long, val text: String, val metadata: Map<String, Any?>)
    private var cached: CachedMaster? = null

    fun invalidate(id: String) {
        if (cached?.id == id) cached = null
        YtStreams.invalidate(id)
    }

    private val attribute = Regex("""(?:^|,)([A-Z0-9-]+)=(?:"([^"]*)"|([^,]*))""")

    private fun attributes(line: String) = attribute.findAll(line.substringAfter(':')).associate {
        it.groupValues[1] to (it.groups[2]?.value ?: it.groupValues[3])
    }

    private fun valid(url: String): Boolean {
        val uri = runCatching { URI(url) }.getOrNull() ?: return false
        return uri.scheme == "https" && uri.host?.endsWith(".googlevideo.com") == true &&
            uri.userInfo == null && uri.port in listOf(-1, 443) && uri.path.endsWith(".m3u8")
    }

    private data class Variant(
        val width: Int, val height: Int, val fps: Double, val bandwidth: Long,
        val url: String, val audio: String?
    ) {
        val edge = minOf(width, height)
    }

    fun select(text: String, maxHeight: Int): Map<String, Any>? {
        val lines = text.lineSequence().map { it.trim() }.filter { it.isNotEmpty() }.toList()
        if (lines.firstOrNull() != "#EXTM3U") return null
        val audio = lines.filter { it.startsWith("#EXT-X-MEDIA:") }.map(::attributes)
            .filter { it["TYPE"] == "AUDIO" && valid(it["URI"].orEmpty()) }
            .groupBy { it["GROUP-ID"] }
        val variants = lines.mapIndexedNotNull { index, line ->
            if (!line.startsWith("#EXT-X-STREAM-INF:")) return@mapIndexedNotNull null
            val url = lines.getOrNull(index + 1)?.takeIf(::valid) ?: return@mapIndexedNotNull null
            val fields = attributes(line)
            val size = fields["RESOLUTION"]?.split('x') ?: return@mapIndexedNotNull null
            val width = size.first().toIntOrNull() ?: return@mapIndexedNotNull null
            val height = size.last().toIntOrNull() ?: return@mapIndexedNotNull null
            val bandwidth = fields["BANDWIDTH"]?.toLongOrNull() ?: return@mapIndexedNotNull null
            val fps = fields["FRAME-RATE"]?.toDoubleOrNull() ?: 0.0
            if (size.size != 2 || minOf(width, height) <= 0 || bandwidth <= 0 || fps !in 0.0..240.0) {
                return@mapIndexedNotNull null
            }
            val group = fields["AUDIO"]
            val tracks = audio[group].orEmpty()
            val paired = tracks.firstOrNull { it["NAME"]?.contains("Original", true) == true }
                ?: tracks.firstOrNull { it["DEFAULT"] == "YES" } ?: tracks.firstOrNull()
            if (group != null && paired == null) return@mapIndexedNotNull null
            Variant(width, height, fps, bandwidth, url, paired?.get("URI"))
        }
        val heights = variants.map { it.edge }.distinct().sortedDescending()
        val best = variants.filter { maxHeight == 0 || it.edge <= maxHeight }.maxWithOrNull(
            compareBy<Variant> { it.edge }.thenBy { it.fps }.thenBy { it.bandwidth }
        ) ?: return null
        val master = buildString {
            appendLine("#EXTM3U")
            if (best.audio != null) {
                appendLine("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"audio\",NAME=\"Default\",DEFAULT=YES,AUTOSELECT=YES,URI=\"${best.audio}\"")
            }
            append("#EXT-X-STREAM-INF:BANDWIDTH=${best.bandwidth},RESOLUTION=${best.width}x${best.height}")
            if (best.fps > 0) append(",FRAME-RATE=${best.fps}")
            if (best.audio != null) append(",AUDIO=\"audio\"")
            appendLine()
            appendLine(best.url)
        }
        return mapOf(
            "streamUrl" to best.url, "hlsMaster" to master, "hlsAudio" to best.audio.orEmpty(), "fps" to best.fps,
            "bitrate" to best.bandwidth,
            "quality" to "${best.edge}p", "qualities" to listOf("Auto") + heights.map { "${it}p" }
        )
    }

    private fun playlist(url: String): String {
        require(valid(url))
        val connection = URI(url).toURL().openConnection() as HttpURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 4000
            connection.readTimeout = 6000
            connection.setRequestProperty("User-Agent", WatchtoDownloader.BROWSER_UA)
            when (connection.responseCode) {
                401, 403 -> throw SecurityException("DENIED")
                429 -> throw SecurityException("RATE_LIMITED")
                200 -> Unit
                else -> error("Playlist unavailable")
            }
            val bytes = connection.inputStream.use { it.readNBytes(2_000_001) }
            check(bytes.size <= 2_000_000)
            return bytes.toString(Charsets.UTF_8)
        } finally {
            connection.disconnect()
        }
    }

    fun resolve(id: String, maxHeight: Int, method: String): Map<String, Any?> {
        if (method == "resolveTracks") return YtStreams.resolve(id, maxHeight, includeDash = false)
        val now = System.currentTimeMillis()
        cached?.takeIf { it.id == id && now - it.at in 0..600_000L }?.let { entry ->
            select(entry.text, maxHeight)?.let { return it + entry.metadata }
        }
        val extractor = ServiceList.YouTube.getStreamExtractor("https://www.youtube.com/watch?v=$id")
        extractor.fetchPage()
        try {
            val text = playlist(extractor.hlsUrl)
            val selection = select(text, maxHeight) ?: error("No HLS variant")
            val live = extractor.streamType == StreamType.LIVE_STREAM
            val metadata = mapOf(
                "id" to id, "title" to extractor.name, "channel" to extractor.uploaderName,
                "durationSec" to extractor.length, "isLive" to live,
                "thumbnail" to "https://i.ytimg.com/vi/$id/hqdefault.jpg", "fromYoutube" to true,
                "source" to "windows-hls"
            )
            if (!live) cached = CachedMaster(id, now, text, metadata)
            return selection + metadata
        } catch (failure: Exception) {
            if (failure is SecurityException || method == "resolveHls" || extractionError(failure) in listOf("UNAVAILABLE", "LOGIN_REQUIRED")) throw failure
        }
        return YtStreams.resolve(id, maxHeight, includeDash = false) { StreamInfo.getInfo(extractor) }
    }
}
