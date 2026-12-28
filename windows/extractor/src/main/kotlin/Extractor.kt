package app.watchto.watchto

import com.google.gson.Gson
import com.google.gson.JsonParser
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.exceptions.SignInConfirmNotBotException
import java.io.IOException
import java.net.SocketTimeoutException
import java.io.PrintWriter
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

internal fun extractionError(error: Throwable): String {
    for (cause in generateSequence(error) { it.cause }) {
        when (cause) {
            is ReCaptchaException, is SignInConfirmNotBotException -> return "VERIFICATION_REQUIRED"
            is SecurityException -> return if (cause.message == "RATE_LIMITED") "RATE_LIMITED" else "LOGIN_REQUIRED"
            is ContentNotAvailableException -> return "UNAVAILABLE"
            is SocketTimeoutException -> return "TIMEOUT"
            is IOException -> return "NETWORK"
            is LinkageError -> return "RUNTIME"
        }
    }
    return "UNPLAYABLE"
}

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
                        "warm" -> true
                        "check" -> {
                            Class.forName("jdk.dynalink.DynamicLinker")
                            val engine = checkNotNull(javax.script.ScriptEngineManager().getEngineByName("rhino"))
                            check((engine.eval("1 + 1") as Number).toInt() == 2)
                        }
                        "search", "trending" -> if (current) YtStreams.search(
                            args["query"]?.asString.orEmpty(), method == "trending", args["cursor"]?.asString
                        ) else mapOf("items" to emptyList<Any>())
                        "resolve", "resolveHls", "resolveTracks" -> {
                            val id = args["id"].asString
                            require(id.matches(Regex("[a-zA-Z0-9_-]{11}")))
                            WindowsHls.resolve(id, args["maxHeight"].asInt, method)
                        }
                        "invalidate" -> { WindowsHls.invalidate(args["id"].asString); null }
                        else -> error("Unknown request")
                    }
                }
                val response = gson.toJson(mapOf(
                    "request" to request, "ok" to result.isSuccess, "data" to result.getOrNull(),
                    "error" to result.exceptionOrNull()?.let(::extractionError)
                ))
                synchronized(output) { output.println("WATCHTO:$response") }
            }
        }
    }
}
