package app.watchto.watchto

import org.schabi.newpipe.extractor.Image
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.search.SearchInfo
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import org.schabi.newpipe.extractor.stream.StreamType
import org.schabi.newpipe.extractor.stream.VideoStream
import java.util.Locale

/**
 * Native YouTube resolution built on NewPipeExtractor — the same extractor the
 * RustTube Android app uses. Produces separate adaptive video + audio URLs that
 * libmpv plays together, which keeps 1440p/2160p seeking in sync.
 */
object YtStreams {
    private val yt get() = ServiceList.YouTube

    private data class Entry(val at: Long, val data: Map<String, Any?>)
    private val cache = LinkedHashMap<String, Entry>()
    private data class SearchEntry(val at: Long, val data: List<Map<String, Any?>>)
    private val searchCache = LinkedHashMap<String, SearchEntry>()
    private const val TTL = 4 * 3600_000L
    private const val SEARCH_TTL = 45_000L

    private fun best(list: List<Image>?): String? =
        list?.maxByOrNull { it.height }?.url

    private val VideoStream.qualityEdge: Int get() = minOf(width, height)

    private fun qualityLabel(edge: Int): String = "${edge}p"

    @Synchronized
    private fun recall(key: String): Map<String, Any?>? {
        val e = cache[key] ?: return null
        if (System.currentTimeMillis() - e.at > TTL) { cache.remove(key); return null }
        return e.data
    }

    @Synchronized
    private fun remember(key: String, data: Map<String, Any?>) {
        cache[key] = Entry(System.currentTimeMillis(), data)
        if (cache.size > 24) cache.remove(cache.keys.first())
    }

    fun invalidate(id: String) { synchronized(cache) { cache.keys.removeAll { it.startsWith("$id@") } } }

    /** Resolve playable URLs for [id], capped at [maxHeight] (0 = best available). */
    fun resolve(id: String, maxHeight: Int): Map<String, Any?> {
        val key = "$id@$maxHeight"
        recall(key)?.let { return it }
        val info = StreamInfo.getInfo(yt, "https://www.youtube.com/watch?v=$id")
        val live = info.streamType == StreamType.LIVE_STREAM ||
            info.streamType == StreamType.AUDIO_LIVE_STREAM
        val video = info.videoOnlyStreams.progressiveVideo().filter(::usableVideo).sortedWith(
            compareByDescending<VideoStream> { it.qualityEdge }
                .thenBy { codecRank(it.codec) }
                .thenByDescending { it.fps }
                .thenByDescending { it.bitrate })
        val muxed = info.videoStreams.progressiveVideo().filter(::usableVideo).sortedByDescending { it.qualityEdge }
        val audio = info.audioStreams.progressiveAudio().sortedWith(
            compareByDescending<AudioStream> { a -> if (isOriginal(a)) 1 else 0 }
                .thenByDescending { it.averageBitrate }
                .thenBy { if (it.format?.mimeType?.contains("mp4") == true) 0 else 1 })
        val liveUrl = info.hlsUrl?.takeIf { it.isNotBlank() }
            ?: info.dashMpdUrl?.takeIf { it.isNotBlank() }
        val chosenAudio = audio.firstOrNull()
        val adaptive = if (live || chosenAudio == null) emptyList() else
            video.filter { it.qualityEdge <= 1080 || hasIndexedRanges(it) }
        val heights = (adaptive + muxed).map { it.qualityEdge }.distinct().sortedDescending()
        val target = heights.firstOrNull { maxHeight == 0 || it <= maxHeight }
            ?: heights.lastOrNull()
        val chosen = adaptive.firstOrNull { it.qualityEdge == target }
        val mux = muxed.firstOrNull { it.qualityEdge == target }
        val available = linkedSetOf("Auto")
        if (!live || liveUrl == null) available.addAll(heights.map(::qualityLabel))
        val base = linkedMapOf<String, Any?>(
            "id" to id,
            "title" to info.name,
            "channel" to (info.uploaderName ?: "YouTube"),
            "durationSec" to info.duration,
            "thumbnail" to (best(info.thumbnails) ?: "https://i.ytimg.com/vi/$id/hqdefault.jpg"),
            "isLive" to live,
            "fromYoutube" to true,
            "source" to "newpipe",
            "qualities" to available.toList(),
        )
        // For adaptive 1440p/2160p we build an indexed DASH manifest so libmpv
        // demuxes audio+video in one source (matches RustTube, keeps A/V in sync).
        // 1080p and below keep the existing separate-track fast path.
        val dashVideos = if (maxHeight > 0) adaptive.filter { it.qualityEdge == target } else adaptive
        val dash = if (!live && chosen != null && chosenAudio != null && chosen.qualityEdge > 1080 &&
            dashVideos.isNotEmpty()) buildDash(info.duration, dashVideos, listOf(chosenAudio)) else null
        if (live) {
            if (liveUrl != null) {
                base["streamUrl"] = liveUrl
                base["audioUrl"] = null
                base["quality"] = "live"
            } else if (mux != null) {
                base["streamUrl"] = mux.content
                base["audioUrl"] = null
                base["quality"] = qualityLabel(mux.qualityEdge)
            } else {
                throw IllegalStateException("No playable stream for this live video")
            }
        } else if (chosen != null && chosenAudio != null) {
            base["streamUrl"] = chosen.content
            base["audioUrl"] = chosenAudio.content
            base["dashUrl"] = dash
            base["quality"] = qualityLabel(chosen.qualityEdge)
            base["resolution"] = "${chosen.width}x${chosen.height}"
            base["codec"] = chosen.codec
        } else if (mux != null) {
            base["streamUrl"] = mux.content
            base["audioUrl"] = null
            base["quality"] = qualityLabel(mux.qualityEdge)
            base["resolution"] = "${mux.width}x${mux.height}"
            base["codec"] = mux.codec
        } else {
            throw IllegalStateException("No playable streams were found for this video")
        }
        if (!live) remember(key, base)
        return base
    }

    private fun codecRank(codec: String?): Int = when {
        codec == null -> 9
        codec.startsWith("avc1") -> 0
        codec.startsWith("vp9") || codec.startsWith("vp09") -> 1
        codec.startsWith("av01") -> 2
        else -> 5
    }

    private fun isOriginal(a: AudioStream): Boolean =
        a.audioTrackType == null ||
            a.audioTrackType == org.schabi.newpipe.extractor.stream.AudioTrackType.ORIGINAL

    private fun List<VideoStream>.progressiveVideo() =
        filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP && !it.content.isNullOrEmpty() }

    private fun usableVideo(stream: VideoStream): Boolean =
        stream.height > 0 && stream.width > 0 && !stream.codec.isNullOrBlank() &&
            !stream.format?.mimeType.isNullOrBlank()

    private fun hasIndexedRanges(stream: VideoStream): Boolean =
        stream.initStart >= 0 && stream.initEnd >= stream.initStart &&
            stream.indexStart >= 0 && stream.indexEnd > stream.indexStart

    private fun List<AudioStream>.progressiveAudio() =
        filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP && it.content?.startsWith("https://") == true }

    private fun buildDash(duration: Long, video: List<VideoStream>, audio: List<AudioStream>): String? {
        fun esc(value: String) = value.replace("&", "&amp;").replace("\"", "&quot;").replace("<", "&lt;").replace(">", "&gt;").replace("'", "&apos;")
        fun segment(url: String?, initStart: Int, initEnd: Int, indexStart: Int, indexEnd: Int): String? {
            if (url.isNullOrBlank() || initStart < 0 || initEnd < initStart || indexStart < 0 || indexEnd <= indexStart) return null
            return "<BaseURL>${esc(url)}</BaseURL><SegmentBase indexRange=\"$indexStart-$indexEnd\"><Initialization range=\"$initStart-$initEnd\"/></SegmentBase>"
        }
        fun videoRep(stream: VideoStream): String? {
            val seg = segment(stream.content, stream.initStart, stream.initEnd, stream.indexStart, stream.indexEnd) ?: return null
            val codec = stream.codec ?: return null
            return "<Representation id=\"v${stream.itag}\" codecs=\"${esc(codec)}\" bandwidth=\"${stream.bitrate.coerceAtLeast(1)}\" width=\"${stream.width}\" height=\"${stream.height}\" frameRate=\"${stream.fps}\">$seg</Representation>"
        }
        fun audioRep(stream: AudioStream): String? {
            val seg = segment(stream.content, stream.initStart, stream.initEnd, stream.indexStart, stream.indexEnd) ?: return null
            val codec = stream.codec ?: return null
            return "<Representation id=\"a${stream.itag}\" codecs=\"${esc(codec)}\" bandwidth=\"${(stream.averageBitrate * 1000).coerceAtLeast(1)}\">$seg</Representation>"
        }
        val videoSets = StringBuilder()
        video.filter { it.format?.mimeType != null && videoRep(it) != null }
            .groupBy { it.format!!.mimeType to codecFamily(it.codec) }
            .forEach { (key, streams) ->
                videoSets.append("<AdaptationSet contentType=\"video\" mimeType=\"${esc(key.first)}\">")
                streams.forEach { stream -> videoRep(stream)?.let { videoSets.append(it) } }
                videoSets.append("</AdaptationSet>")
            }
        val audioSets = StringBuilder()
        audio.filter { it.format?.mimeType != null && audioRep(it) != null }
            .groupBy { it.audioTrackId to it.format!!.mimeType }
            .forEach { (key, streams) ->
                audioSets.append("<AdaptationSet contentType=\"audio\" mimeType=\"${esc(key.second)}\">")
                streams.forEach { stream -> audioRep(stream)?.let { audioSets.append(it) } }
                audioSets.append("</AdaptationSet>")
            }
        if (videoSets.isEmpty() || audioSets.isEmpty()) return null
        val durationText = if (duration > 0) "PT${duration}S" else "PT0S"
        return "<?xml version=\"1.0\"?><MPD xmlns=\"urn:mpeg:dash:schema:mpd:2011\" profiles=\"urn:mpeg:dash:profile:full:2011\" type=\"static\" minBufferTime=\"PT1.5S\" mediaPresentationDuration=\"$durationText\"><Period>$videoSets$audioSets</Period></MPD>"
    }

    private fun codecFamily(codec: String?): String = when {
        codec == null -> "unknown"
        codec.startsWith("avc1") -> "h264"
        codec.startsWith("vp9") || codec.startsWith("vp09") -> "vp9"
        codec.startsWith("av01") -> "av1"
        else -> codec
    }

    fun search(query: String, trending: Boolean): List<Map<String, Any?>> {
        val q = if (trending || query.isBlank()) "trending videos" else query.trim()
        val key = q.lowercase(Locale.ROOT)
        synchronized(searchCache) {
            val entry = searchCache[key]
            if (entry != null && System.currentTimeMillis() - entry.at < SEARCH_TTL) {
                return entry.data
            }
            if (entry != null) searchCache.remove(key)
        }
        val handler = yt.searchQHFactory.fromQuery(q, listOf("videos"), "")
        val info = SearchInfo.getInfo(yt, handler)
        val results = info.relatedItems.mapNotNull { item ->
            if (item !is StreamInfoItem) return@mapNotNull null
            linkedMapOf<String, Any?>(
                "id" to item.url.substringAfter("v=").substringBefore("&"),
                "title" to item.name,
                "channel" to (item.uploaderName ?: "YouTube"),
                "durationSec" to item.duration,
                "thumbnail" to (best(item.thumbnails) ?: ""),
                "isLive" to (item.streamType == StreamType.LIVE_STREAM),
                "fromYoutube" to true,
            )
        }
        synchronized(searchCache) {
            searchCache[key] = SearchEntry(System.currentTimeMillis(), results)
            while (searchCache.size > 32) searchCache.remove(searchCache.keys.first())
        }
        return results
    }
}
