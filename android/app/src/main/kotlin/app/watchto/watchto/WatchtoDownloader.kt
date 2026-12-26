package app.watchto.watchto

import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.downloader.Request as NpRequest
import java.net.HttpURLConnection
import java.net.URL

/** Bridges NewPipeExtractor's network layer to HttpURLConnection (no OkHttp dependency). */
class WatchtoDownloader : Downloader() {
    companion object {
        const val BROWSER_UA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
    }

    override fun execute(request: NpRequest): Response {
        val conn = URL(request.url()).openConnection() as HttpURLConnection
        conn.instanceFollowRedirects = true
        conn.connectTimeout = 15000
        conn.readTimeout = 20000
        conn.requestMethod = request.httpMethod()
        conn.setRequestProperty("User-Agent", BROWSER_UA)
        for ((name, values) in request.headers()) {
            for (v in values) conn.addRequestProperty(name, v)
        }
        val data = request.dataToSend()
        if (data != null) {
            conn.doOutput = true
            conn.outputStream.use { it.write(data) }
        } else if (request.httpMethod() == "POST" || request.httpMethod() == "PUT") {
            conn.doOutput = true
            conn.outputStream.use { it.write(ByteArray(0)) }
        }
        val code = conn.responseCode
        val body = (if (code in 200..299) conn.inputStream else conn.errorStream)
            ?.bufferedReader()?.use { it.readText() } ?: ""
        if (code == 429) throw ReCaptchaException("reCaptcha challenge requested", request.url())
        val headers = HashMap<String, List<String>>()
        for ((k, v) in conn.headerFields) {
            if (k != null) headers[k] = v
        }
        return Response(code, conn.responseMessage ?: "", headers, body, conn.url.toString())
    }
}
