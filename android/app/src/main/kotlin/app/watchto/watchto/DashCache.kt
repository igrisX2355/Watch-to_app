package app.watchto.watchto

import android.content.Context
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

@androidx.annotation.OptIn(UnstableApi::class)
internal object DashCache {
    private val worker = Executors.newSingleThreadExecutor()
    private var users = 0
    private var database: StandaloneDatabaseProvider? = null
    private var directory: File? = null
    @Volatile private var cache: SimpleCache? = null

    fun acquire(context: Context) {
        val app = context.applicationContext
        worker.execute {
            if (++users != 1) return@execute
            var opening: SimpleCache? = null
            try {
                val folder = File(app.cacheDir, "watchto-vod")
                val provider = StandaloneDatabaseProvider(app)
                database = provider
                directory = folder
                SimpleCache.delete(folder, provider)
                val limit = PlaybackBuffer.diskLimit(app.cacheDir.usableSpace)
                if (limit == 0L) return@execute
                opening = SimpleCache(folder, LeastRecentlyUsedCacheEvictor(limit), provider)
                opening.checkInitialization()
                cache = opening
            } catch (_: Exception) {
                runCatching { opening?.release() }
                cleanup()
            }
        }
    }

    fun vodFactory(upstream: DataSource.Factory): DataSource.Factory {
        val current = cache ?: return upstream
        return CacheDataSource.Factory()
            .setCache(current)
            .setUpstreamDataSourceFactory(upstream)
            .setCacheKeyFactory { request ->
                val digest = MessageDigest.getInstance("SHA-256")
                digest.digest(request.uri.toString().toByteArray()).toHexString()
            }
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
    }

    fun release() {
        worker.execute {
            if (--users == 0) cleanup()
        }
    }

    private fun cleanup() {
        val previous = cache
        cache = null
        runCatching { previous?.release() }
        val provider = database
        val folder = directory
        if (provider != null && folder != null) {
            runCatching { SimpleCache.delete(folder, provider) }
        }
        runCatching { provider?.close() }
        database = null
        directory = null
    }
}
