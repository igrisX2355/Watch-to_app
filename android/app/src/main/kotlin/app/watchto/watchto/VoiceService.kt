package app.watchto.watchto

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.PowerManager
import android.os.Handler
import android.os.Looper

/** Keeps an explicitly joined call alive when the activity is covered. */
class VoiceService : Service() {
    companion object {
        @Volatile private var microphone = false
        private var routing: VoiceRouting? = null
        fun mute(context: Context) {
            microphone = false; routing?.close(); routing = null
        }
        fun start(context: Context, capture: Boolean) {
            if (capture) {
                microphone = true
                if(routing==null)routing=VoiceRouting(context.applicationContext) else routing?.refresh()
            }
            androidx.core.content.ContextCompat.startForegroundService(context, Intent(context, VoiceService::class.java))
        }
    }
    private var wake: PowerManager.WakeLock? = null
    private val handler = Handler(Looper.getMainLooper())
    private var closed = false
    private var inactiveChecks = 0
    private val recover = object : Runnable {
        override fun run() {
            if (closed) return
            val state = runCatching { PartyMedia.voiceState() }.getOrDefault(0)
            if (state and 1 == 0) {
                if (++inactiveChecks >= 2) stopSelf() else handler.postDelayed(this, 500)
                return
            }
            inactiveChecks = 0
            val health = PartyMedia.voiceStatus()
            // Restart dead audio endpoints after a headset route change even
            // while Flutter timers and the activity are suspended.
            if (health["output"] != true) runCatching { PartyMedia.listen() }
            if (state and 2 != 0) {
                if (routing == null) routing = runCatching { VoiceRouting(applicationContext) }.getOrNull()
                if (health["capture"] != true) runCatching { routing?.refresh(); PartyMedia.talk() }
            } else {
                PartyMedia.mute()
                routing?.close(); routing = null
            }
            handler.postDelayed(this, 500)
        }
    }
    override fun onBind(intent: Intent?) = null
    override fun onCreate() {
        super.onCreate()
        PartyMedia.recovering = true
        handler.postDelayed(recover, 500)
        if (Build.VERSION.SDK_INT >= 26) getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("voice", "Room voice", NotificationManager.IMPORTANCE_LOW))
        wake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "watchto:voice").apply { acquire() }
    }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = androidx.core.app.NotificationCompat.Builder(this, "voice")
            .setSmallIcon(android.R.drawable.ic_btn_speak_now).setContentTitle("Soul Watch room voice")
            .setContentIntent(open).setOngoing(true).build()
        var type = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        if (microphone && Build.VERSION.SDK_INT >= 30) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
        if (Build.VERSION.SDK_INT >= 29) startForeground(818, notification, type) else startForeground(818, notification)
        return START_NOT_STICKY
    }
    override fun onDestroy() {
        closed = true
        handler.removeCallbacks(recover)
        PartyMedia.recovering = false
        microphone = false
        routing?.close(); routing = null
        PartyMedia.stop()
        wake?.let { if (it.isHeld) it.release() }; wake = null
        super.onDestroy()
    }
}
