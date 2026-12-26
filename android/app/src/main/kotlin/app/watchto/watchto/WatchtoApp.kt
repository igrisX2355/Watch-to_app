package app.watchto.watchto

import android.app.Application
import org.schabi.newpipe.extractor.NewPipe

class WatchtoApp : Application() {
    override fun onCreate() {
        super.onCreate()
        NewPipe.init(WatchtoDownloader())
    }
}
