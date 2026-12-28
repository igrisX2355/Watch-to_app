package app.watchto.watchto

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

class VoiceService : Service() {
    companion object {
        var event: ((String) -> Unit)? = null
        private var pending: ((Boolean) -> Unit)? = null
        private var generation = 0L

        fun start(context: Context, done: (Boolean) -> Unit) {
            if (pending != null) return done(false)
            pending = done
            val intent = Intent(context, VoiceService::class.java).putExtra("generation", ++generation)
            runCatching { ContextCompat.startForegroundService(context, intent) }.onFailure {
                pending = null
                done(false)
            }
        }

        fun stop(context: Context) {
            generation++
            pending?.invoke(false)
            pending = null
            PartyMedia.mute()
            context.stopService(Intent(context, VoiceService::class.java))
        }
    }

    private var session = -1L
    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val requested = intent?.getLongExtra("generation", -1L) ?: -1L
        if (requested != generation) {
            if (session != generation) stopSelf(startId)
            return START_NOT_STICKY
        }
        val action = intent?.action
        if (action == "mute" || action == "leave") {
            stop(this)
            event?.invoke(action)
            return START_NOT_STICKY
        }
        val done = pending ?: return START_NOT_STICKY
        pending = null
        session = requested
        val started = runCatching {
            if (Build.VERSION.SDK_INT >= 26) {
                getSystemService(NotificationManager::class.java).createNotificationChannel(
                    NotificationChannel("voice", "Group voice", NotificationManager.IMPORTANCE_LOW))
            }
            fun control(name: String) = PendingIntent.getService(this, 819,
                Intent(this, VoiceService::class.java).setAction(name).putExtra("generation", session),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val notification = NotificationCompat.Builder(this, "voice")
                .setSmallIcon(android.R.drawable.ic_btn_speak_now)
                .setContentTitle("Watchto microphone active")
                .addAction(android.R.drawable.ic_lock_silent_mode, "Mute", control("mute"))
                .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Leave voice", control("leave"))
                .setOngoing(true).build()
            startForeground(819, notification)
            PartyMedia.talk()
        }.isSuccess
        if (!started) stopSelf(startId)
        done(started)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (session == generation) {
            PartyMedia.mute()
            event?.invoke("mute")
        }
        super.onDestroy()
    }
}
