package app.watchto.watchto

import android.content.Context
import android.net.Uri
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.FileDataSource
import androidx.media3.datasource.TransferListener
import androidx.media3.datasource.cache.Cache
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import java.io.File
import java.io.IOException
import java.math.BigInteger
import java.net.URI
import java.net.URISyntaxException
import java.security.MessageDigest

@androidx.annotation.OptIn(UnstableApi::class)
internal object VodCache {
    private const val budget = 192L * 1024 * 1024
    private val knownLength = Regex("(?:^|&)clen=[1-9][0-9]*(?:&|$)")
    private var store: SimpleCache? = null
    private var unavailable = false

    fun accepts(url: String): Boolean {
        val uri = try { URI(url) } catch (_: URISyntaxException) { return false }
        return uri.scheme == "https" && uri.host?.endsWith(".googlevideo.com") == true &&
            uri.userInfo == null && (uri.port == -1 || uri.port == 443) &&
            uri.rawPath == "/videoplayback" && knownLength.containsMatchIn(uri.rawQuery.orEmpty())
    }

    fun key(url: String): String = BigInteger(1, MessageDigest.getInstance("SHA-256")
        .digest(url.toByteArray())).toString(16)

    fun factory(context: Context, http: DataSource.Factory): DataSource.Factory {
        val app = context.applicationContext
        return DataSource.Factory { Reader(http) { cache(app) } }
    }

    @Synchronized private fun cache(app: Context): SimpleCache? {
        if (unavailable) return null
        var pending: SimpleCache? = null
        return try {
            val directory = app.cacheDir
            if (directory.usableSpace < budget * 2) return null
            store?.let { return it }
            pending = SimpleCache(File(directory, "vod-ranges"), LeastRecentlyUsedCacheEvictor(budget),
                StandaloneDatabaseProvider(app))
            pending.checkInitialization()
            store = pending
            pending
        } catch (_: Exception) {
            unavailable = true
            runCatching { pending?.release() }
            null
        }
    }

    private class Reader(private val http: DataSource.Factory, private val cache: () -> Cache?) : DataSource {
        private val listeners = mutableListOf<TransferListener>()
        private var current: DataSource? = null
        private var request: DataSpec? = null
        private var delivered = 0L

        override fun addTransferListener(listener: TransferListener) {
            if (listener !in listeners) {
                listeners.add(listener)
                current?.addTransferListener(listener)
            }
        }

        override fun open(dataSpec: DataSpec): Long {
            delivered = 0
            val url = dataSpec.uri.toString()
            val disk = if (dataSpec.httpMethod == DataSpec.HTTP_METHOD_GET && accepts(url)) cache() else null
            if (disk == null) return start(http, dataSpec)
            request = dataSpec
            val cached = CacheDataSource.Factory().setCache(disk).setUpstreamDataSourceFactory(http)
                .setCacheKeyFactory { key(url) }
                .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
            return try {
                start(cached, dataSpec.buildUpon()
                    .setFlags(dataSpec.flags or DataSpec.FLAG_ALLOW_CACHE_FRAGMENTATION).build())
            } catch (error: IOException) {
                retryDirect(error)
            }
        }

        private fun start(factory: DataSource.Factory, spec: DataSpec): Long {
            val source = factory.createDataSource()
            current = source
            listeners.forEach(source::addTransferListener)
            return source.open(spec)
        }

        private fun retryDirect(error: IOException): Long {
            val original = request ?: throw error
            if (!diskFailure(error)) throw error
            close()
            return start(http, original.subrange(delivered))
        }

        override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            val bytes = try {
                checkNotNull(current).read(buffer, offset, length)
            } catch (error: IOException) {
                retryDirect(error)
                checkNotNull(current).read(buffer, offset, length)
            }
            if (bytes > 0) delivered += bytes
            return bytes
        }

        override fun getUri(): Uri? = current?.uri
        override fun getResponseHeaders(): Map<String, List<String>> = current?.responseHeaders.orEmpty()

        private fun diskFailure(error: IOException) =
            error is Cache.CacheException || error is FileDataSource.FileDataSourceException

        override fun close() {
            try {
                current?.close()
            } catch (error: IOException) {
                if (!diskFailure(error)) throw error
            } finally {
                request = null
                current = null
            }
        }
    }
}
