package app.watchto.watchto

import org.schabi.newpipe.extractor.Image
import org.schabi.newpipe.extractor.Page
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.search.SearchInfo
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import org.schabi.newpipe.extractor.stream.StreamType
import org.schabi.newpipe.extractor.stream.VideoStream
import java.util.Locale

object YtStreams {
    private val yt get() = ServiceList.YouTube

    private data class Entry(val at: Long, val info: StreamInfo)
    private val cache = LinkedHashMap<String, Entry>()
    private var generation = 0L
    private data class SearchEntry(val at: Long, val data: Map<String, Any?>)
    private val searchCache = LinkedHashMap<String, SearchEntry>()
    private val continuations = LinkedHashMap<String, Pair<String, Page>>()
    private var sequence = 0L
    private const val TTL = 4 * 3600_000L
    private const val SEARCH_TTL = 45_000L

    private fun best(list: List<Image>?): String? =
        list?.maxByOrNull { it.height }?.url

    private val VideoStream.qualityEdge: Int get() = minOf(width, height)

    private fun qualityLabel(edge: Int): String = "${edge}p"

    @Synchronized
    fun invalidate(id: String) {
        cache.remove(id)
        generation++
    }

    /** Resolve playable URLs for [id], capped at [maxHeight] (0 = best available). */
    fun resolve(
        id: String, maxHeight: Int, includeDash: Boolean = true, preferHighFps: Boolean = false,
        fetch: () -> StreamInfo = { StreamInfo.getInfo(yt, "https://www.youtube.com/watch?v=$id") }
    ): Map<String, Any?> {
        val (cached, version) = synchronized(this) {
            val entry = cache[id]?.takeIf { System.currentTimeMillis() - it.at < TTL }
            entry?.info to generation
        }
        val info = cached ?: fetch()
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
        val chosenAudio = if (includeDash) audio.firstOrNull(::indexedAudio) ?: audio.firstOrNull() else audio.firstOrNull()
        val canDash = includeDash && info.duration > 0 && chosenAudio != null && indexedAudio(chosenAudio)
        val adaptive = if (live || chosenAudio == null) emptyList() else
            video.filter { !includeDash || it.qualityEdge <= 1080 || (canDash && hasIndexedRanges(it)) }
        val heights = (adaptive + muxed).map { it.qualityEdge }.distinct().sortedDescending()
        val target = heights.firstOrNull { maxHeight == 0 || it <= maxHeight }
            ?: heights.lastOrNull()
        fun select(tracks: List<VideoStream>) = if (preferHighFps && !live)
            tracks.filter { it.qualityEdge == target }.maxByOrNull { it.fps }
        else tracks.firstOrNull { it.qualityEdge == target }
        val mux = select(muxed)
        val chosen = select(adaptive)?.takeUnless { preferHighFps && mux != null && mux.fps > it.fps }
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
            if (canDash && hasIndexedRanges(chosen)) {
                val ladder = dashLadder(adaptive, maxHeight)
                val compatibleAudio = audio.filter {
                    indexedAudio(it) && it.audioLocale == chosenAudio.audioLocale &&
                        it.audioTrackType == chosenAudio.audioTrackType
                }.distinctBy { Triple(it.format?.mimeType, it.codec, it.itagItem?.audioChannels) }
                base["dashUrl"] = checkNotNull(buildDash(info.duration, ladder, compatibleAudio))
            }
            base["videoItag"] = chosen.itag
            base["fps"] = chosen.fps
            base["bitrate"] = chosen.bitrate
            base["mime"] = chosen.format?.mimeType
            base["videoRanges"] = listOf(chosen.initStart, chosen.initEnd, chosen.indexStart, chosen.indexEnd)
            base["audioItag"] = chosenAudio.itag
            base["audioCodec"] = chosenAudio.codec
            base["audioRanges"] = listOf(chosenAudio.initStart, chosenAudio.initEnd, chosenAudio.indexStart, chosenAudio.indexEnd)
            base["quality"] = qualityLabel(chosen.qualityEdge)
            base["resolution"] = "${chosen.width}x${chosen.height}"
            base["codec"] = chosen.codec
        } else if (mux != null) {
            base["streamUrl"] = mux.content
            base["audioUrl"] = null
            base["quality"] = qualityLabel(mux.qualityEdge)
            base["resolution"] = "${mux.width}x${mux.height}"
            base["codec"] = mux.codec
            if (preferHighFps) base["fps"] = mux.fps
        } else {
            throw IllegalStateException("No playable streams were found for this video")
        }
        if (!live && cached == null) synchronized(this) {
            if (version == generation) {
                cache[id] = Entry(System.currentTimeMillis(), info)
                if (cache.size > 4) cache.remove(cache.keys.first())
            }
        }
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
        filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP && it.content.startsWith("https://") }

    private fun usableVideo(stream: VideoStream): Boolean =
        stream.height > 0 && stream.width > 0 && !stream.codec.isNullOrBlank() &&
            !stream.format?.mimeType.isNullOrBlank()

    internal fun validRanges(initStart: Int, initEnd: Int, indexStart: Int, indexEnd: Int) =
        initStart >= 0 && initEnd > initStart && indexStart > initEnd && indexEnd > indexStart

    private fun hasIndexedRanges(stream: VideoStream) =
        validRanges(stream.initStart, stream.initEnd, stream.indexStart, stream.indexEnd)

    internal fun dashLadder(streams: List<VideoStream>, maxHeight: Int): List<VideoStream> {
        val indexed = streams.filter(::hasIndexedRanges)
        if (maxHeight == 0) return indexed
        val cap = maxOf(maxHeight, indexed.minOfOrNull { it.qualityEdge } ?: 0)
        return indexed.filter { it.qualityEdge <= cap }
    }

    private fun indexedAudio(stream: AudioStream) = !stream.codec.isNullOrBlank() &&
        !stream.format?.mimeType.isNullOrBlank() &&
        validRanges(stream.initStart, stream.initEnd, stream.indexStart, stream.indexEnd)

    private fun List<AudioStream>.progressiveAudio() =
        filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP && it.content.startsWith("https://") }

    internal fun buildDash(duration: Long, video: List<VideoStream>, audio: List<AudioStream>): String? {
        if (duration <= 0) return null
        fun esc(value: String) = value.replace("&", "&amp;").replace("\"", "&quot;").replace("<", "&lt;").replace(">", "&gt;").replace("'", "&apos;")
        fun segment(url: String?, initStart: Int, initEnd: Int, indexStart: Int, indexEnd: Int): String? {
            if (url == null || !url.startsWith("https://") || !validRanges(initStart, initEnd, indexStart, indexEnd)) return null
            return "<BaseURL>${esc(url)}</BaseURL><SegmentBase indexRange=\"$indexStart-$indexEnd\"><Initialization range=\"$initStart-$initEnd\"/></SegmentBase>"
        }
        fun videoRep(stream: VideoStream): String? {
            val seg = segment(stream.content, stream.initStart, stream.initEnd, stream.indexStart, stream.indexEnd) ?: return null
            val codec = stream.codec ?: return null
            val frameRate = if (stream.fps > 0) " frameRate=\"${stream.fps}\"" else ""
            return "<Representation id=\"v${stream.itag}\" codecs=\"${esc(codec)}\" bandwidth=\"${stream.bitrate.coerceAtLeast(1)}\" width=\"${stream.width}\" height=\"${stream.height}\"$frameRate>$seg</Representation>"
        }
        fun audioRep(stream: AudioStream): String? {
            val seg = segment(stream.content, stream.initStart, stream.initEnd, stream.indexStart, stream.indexEnd) ?: return null
            val codec = stream.codec ?: return null
            val bitrate = stream.bitrate.takeIf { it > 0 } ?: (stream.averageBitrate * 1000).coerceAtLeast(1)
            val channels = stream.itagItem?.audioChannels ?: 0
            val config = if (channels > 0) "<AudioChannelConfiguration schemeIdUri=\"urn:mpeg:dash:23003:3:audio_channel_configuration:2011\" value=\"$channels\"/>" else ""
            val sampleRate = stream.itagItem?.sampleRate?.takeIf { it > 0 }?.let { " audioSamplingRate=\"$it\"" }.orEmpty()
            return "<Representation id=\"a${stream.itag}\" codecs=\"${esc(codec)}\" bandwidth=\"$bitrate\"$sampleRate>$config$seg</Representation>"
        }
        var setId = 0
        val videoSets = StringBuilder()
        video.filter { usableVideo(it) && hasIndexedRanges(it) }.distinctBy { it.itag }
            .groupBy { it.format!!.mimeType to codecFamily(it.codec) }
            .forEach { (key, streams) ->
                videoSets.append("<AdaptationSet id=\"${setId++}\" contentType=\"video\" mimeType=\"${esc(key.first)}\" segmentAlignment=\"true\" subsegmentAlignment=\"true\" startWithSAP=\"1\">")
                streams.forEach { stream -> videoRep(stream)?.let { videoSets.append(it) } }
                videoSets.append("</AdaptationSet>")
            }
        val audioSets = StringBuilder()
        audio.filter(::indexedAudio)
            .groupBy { Triple(it.audioLocale?.toLanguageTag().orEmpty(), it.audioTrackType?.name.orEmpty(), it.format!!.mimeType) }
            .forEach { (key, streams) ->
                val language = key.first.takeIf { it.isNotBlank() }?.let { " lang=\"${esc(it)}\"" } ?: ""
                val role = when (key.second) {
                    "ORIGINAL" -> "main"
                    "DUBBED" -> "dub"
                    "DESCRIPTIVE" -> "description"
                    "SECONDARY" -> "alternate"
                    else -> "main"
                }
                audioSets.append("<AdaptationSet id=\"${setId++}\" contentType=\"audio\" mimeType=\"${esc(key.third)}\"$language segmentAlignment=\"true\" subsegmentAlignment=\"true\" startWithSAP=\"1\">")
                audioSets.append("<Role schemeIdUri=\"urn:mpeg:dash:role:2011\" value=\"$role\"/>")
                streams.forEach { stream -> audioRep(stream)?.let { audioSets.append(it) } }
                audioSets.append("</AdaptationSet>")
            }
        if (videoSets.isEmpty() || audioSets.isEmpty()) return null
        val durationText = "PT${duration}S"
        return "<?xml version=\"1.0\"?><MPD xmlns=\"urn:mpeg:dash:schema:mpd:2011\" profiles=\"urn:mpeg:dash:profile:full:2011\" type=\"static\" minBufferTime=\"PT1.5S\" mediaPresentationDuration=\"$durationText\"><Period>$videoSets$audioSets</Period></MPD>"
    }

    private fun codecFamily(codec: String?): String = when {
        codec == null -> "unknown"
        codec.startsWith("avc1") -> "h264"
        codec.startsWith("vp9") || codec.startsWith("vp09") -> "vp9"
        codec.startsWith("av01") -> "av1"
        else -> codec
    }

    fun search(query: String, trending: Boolean, cursor: String? = null): Map<String, Any?> {
        val q = if (trending || query.isBlank()) "trending videos" else query.trim()
        val key = q.lowercase(Locale.ROOT)
        val page = synchronized(searchCache) {
            if (cursor != null) {
                return@synchronized continuations[cursor]?.takeIf { it.first == key }?.second
            }
            val entry = searchCache[key]
            if (entry != null && System.currentTimeMillis() - entry.at < SEARCH_TTL &&
                (entry.data["next"] == null || entry.data["next"] in continuations.keys)) {
                return entry.data
            }
            if (entry != null) searchCache.remove(key)
            null
        }
        val handler = yt.searchQHFactory.fromQuery(q, listOf("videos"), "")
        val (items, next) = if (page == null) {
            val info = SearchInfo.getInfo(yt, handler)
            info.relatedItems to info.nextPage
        } else {
            val info = SearchInfo.getMoreItems(yt, handler, page)
            info.items to info.nextPage
        }
        val results = items.mapNotNull { item ->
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
        return synchronized(searchCache) {
            val token = if (Page.isValid(next)) {
                val id = (++sequence).toString()
                continuations[id] = key to requireNotNull(next)
                while (continuations.size > 128) continuations.remove(continuations.keys.first())
                id
            } else null
            val result = mapOf("items" to results, "next" to token)
            if (page == null) {
                searchCache[key] = SearchEntry(System.currentTimeMillis(), result)
                while (searchCache.size > 32) searchCache.remove(searchCache.keys.first())
            }
            result
        }
    }
}
