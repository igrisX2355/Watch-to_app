package app.watchto.watchto

import com.google.gson.Gson
import com.google.gson.JsonParser
import org.schabi.newpipe.extractor.NewPipe
import java.io.PrintWriter

fun main() {
    NewPipe.init(WatchtoDownloader())
    val gson = Gson()
    val output = PrintWriter(System.out.writer(Charsets.UTF_8), true)
    System.`in`.bufferedReader(Charsets.UTF_8).forEachLine { line ->
        val args = JsonParser.parseString(line).asJsonObject
        val request = args["request"].asInt
        val result = runCatching {
            when (args["method"].asString) {
                "search" -> YtStreams.search(args["query"].asString, false)
                "trending" -> YtStreams.search("", true)
                "resolve" -> {
                    val id = args["id"].asString
                    require(id.matches(Regex("[a-zA-Z0-9_-]{11}")))
                    YtStreams.resolve(id, args["maxHeight"].asInt, includeDash = false)
                }
                "invalidate" -> { YtStreams.invalidate(args["id"].asString); null }
                else -> error("Unknown request")
            }
        }
        output.println("WATCHTO:" + gson.toJson(mapOf(
            "request" to request, "ok" to result.isSuccess, "data" to result.getOrNull()
        )))
    }
}
