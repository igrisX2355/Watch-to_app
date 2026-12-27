package app.watchto.watchto

import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ExtractorTest {
    @Test fun playbackBypassesBusySearchWorkersAndObsoleteSearchIsSkipped() {
        val entered = CountDownLatch(2)
        val release = CountDownLatch(1)
        val playback = CountDownLatch(1)
        val finished = CountDownLatch(2)
        val results = mutableListOf<Boolean>()
        val workers = ExtractorWorkers()
        try {
            repeat(2) {
                workers.submit("trending", it) {
                    entered.countDown()
                    release.await(5, TimeUnit.SECONDS)
                }
            }
            assertTrue(entered.await(2, TimeUnit.SECONDS))
            for (request in 3..4) {
                workers.submit("search", request) { current ->
                    synchronized(results) { results.add(current) }
                    finished.countDown()
                }
            }
            workers.submit("resolve", 5) { playback.countDown() }
            assertTrue(playback.await(2, TimeUnit.SECONDS))
        } finally {
            workers.close()
            release.countDown()
        }
        assertTrue(finished.await(2, TimeUnit.SECONDS))
        assertEquals(listOf(false, true), results.sorted())
    }
}
