package app.watchto.watchto

import com.google.gson.Gson
import com.google.gson.JsonParser
import org.schabi.newpipe.extractor.NewPipe
import java.io.PrintWriter
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

internal class ExtractorWorkers : AutoCloseable {
    private val discovery = Executors.newFixedThreadPool(2)
    private val playback = Executors.newSingleThreadExecutor()
    private val latestSearch = AtomicInteger()

    fun submit(method: String, request: Int, work: (Boolean) -> Unit) {
        if (method == "search") latestSearch.set(request)
        val executor = if (method == "search" || method == "trending") discovery else playback
        executor.execute { work(method != "search" || latestSearch.get() == request) }
    }

    override fun close() {
        discovery.shutdown()
        playback.shutdown()
    }
}

fun main() {
    NewPipe.init(WatchtoDownloader())
    val gson = Gson()
    val output = PrintWriter(System.out.writer(Charsets.UTF_8), true)
    ExtractorWorkers().use { workers ->
        System.`in`.bufferedReader(Charsets.UTF_8).forEachLine { line ->
            val args = JsonParser.parseString(line).asJsonObject
            val request = args["request"].asInt
            val method = args["method"].asString
            workers.submit(method, request) { current ->
                val result = runCatching {
                    when (method) {
                        "search", "trending" -> if (current) YtStreams.search(
                            args["query"]?.asString.orEmpty(), method == "trending", args["cursor"]?.asString
                        ) else mapOf("items" to emptyList<Any>())
                        "resolve" -> {
                            val id = args["id"].asString
                            require(id.matches(Regex("[a-zA-Z0-9_-]{11}")))
                            YtStreams.resolve(id, args["maxHeight"].asInt, includeDash = false)
                        }
                        "invalidate" -> { YtStreams.invalidate(args["id"].asString); null }
                        else -> error("Unknown request")
                    }
                }
                val response = gson.toJson(mapOf(
                    "request" to request, "ok" to result.isSuccess, "data" to result.getOrNull()
                ))
                synchronized(output) { output.println("WATCHTO:$response") }
            }
        }
    }
}
