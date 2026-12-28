package app.watchto.watchto

import android.content.pm.ActivityInfo
import android.os.Handler
import android.os.Looper
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var permission: MethodChannel.Result? = null
    private var share: MethodChannel.Result? = null
    private var shareRequest = 802
    private var session = 0L
    private lateinit var media: MethodChannel
    private val routes by lazy {
        VoiceRoutes(getSystemService(android.media.AudioManager::class.java)) { media.invokeMethod("routes", it) }
    }
    private val projection by lazy { getSystemService(android.media.projection.MediaProjectionManager::class.java) }
    private val main = Handler(Looper.getMainLooper())
    private var fullscreen = false

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && fullscreen) {
            WindowCompat.getInsetsController(window, window.decorView).hide(WindowInsetsCompat.Type.systemBars())
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "watchto/media3_view",
            Media3ViewFactory(messenger)
        )
        media = MethodChannel(messenger,"watchto/media")
        media.setMethodCallHandler { call,result ->
            try {
                when(call.method){
                    "speaker" -> { routes.start(); PartyMedia.listen(); result.success(null) }
                    "route" -> { routes.select(call.arguments as String); result.success(null) }
                    "mic" -> {
                        if(call.arguments != true){stopMic();result.success(true)}
                        else if(checkSelfPermission(android.Manifest.permission.RECORD_AUDIO)==android.content.pm.PackageManager.PERMISSION_GRANTED){VoiceService.start(this){result.success(it)}}
                        else if(permission!=null){result.success(false)}
                        else {permission=result;requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO),801)}
                    }
                    "stopVoice" -> { stopMic();PartyMedia.stop();routes.stop();result.success(null) }
                    "share" -> if(share!=null) result.success(false) else {
                        session = (call.arguments as Number).toLong()
                        shareRequest = if (shareRequest == 65534) 802 else shareRequest + 1
                        share=result
                        startActivityForResult(projection.createScreenCaptureIntent(),shareRequest)
                    }
                    "pauseScreen" -> {
                        ShareService.paused = call.arguments == true
                        result.success(null)
                    }
                    "stopScreen" -> {
                        share?.success(false);share=null
                        stopService(android.content.Intent(this,ShareService::class.java));result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch(error:Exception){
                if(call.method=="share")share=null
                result.error("device",error.message,null)
            }
        }
        VoiceService.event={action->media.invokeMethod("voiceControl",action)}
        PartyMedia.captureFailed={main.post{stopMic();media.invokeMethod("voiceControl","failed")}}
        ShareService.event={id,size->main.post{media.invokeMethod("projection",mapOf("session" to id,"size" to size))}}
        MethodChannel(messenger, "watchto/player").setMethodCallHandler { call, result ->
            if (call.method == "playback") {
                val service = android.content.Intent(this, PlaybackService::class.java)
                try {
                    if (call.arguments == true) androidx.core.content.ContextCompat.startForegroundService(this, service)
                    else stopService(service)
                    result.success(null)
                } catch (error: IllegalStateException) {
                    result.error("playback", error.message, null)
                }
                return@setMethodCallHandler
            }
            if (call.method != "fullscreen") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val controller = WindowCompat.getInsetsController(window, window.decorView)
            fullscreen = call.arguments == true
            if (fullscreen) {
                controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                controller.hide(WindowInsetsCompat.Type.systemBars())
                requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            } else {
                controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
                controller.show(WindowInsetsCompat.Type.systemBars())
                requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            }
            result.success(null)
        }
        MethodChannel(messenger, "watchto/stream").setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *>
            when (call.method) {
                "resolve" -> {
                    val id = args?.get("id") as? String
                    val maxHeight = (args?.get("maxHeight") as? Number)?.toInt() ?: 0
                    if (id == null || id.length != 11) {
                        result.error("bad_id", "Invalid video id", null)
                        return@setMethodCallHandler
                    }
                    background(result) { YtStreams.resolve(id, maxHeight) }
                }
                "search", "trending" -> {
                    val query = args?.get("query") as? String ?: ""
                    val cursor = args?.get("cursor") as? String
                    background(result) { YtStreams.search(query, call.method == "trending", cursor) }
                }
                "invalidate" -> {
                    (args?.get("id") as? String)?.let { YtStreams.invalidate(it) }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun stopMic(){
        permission?.success(false);permission=null
        VoiceService.stop(this)
    }

    override fun onRequestPermissionsResult(requestCode:Int, permissions:Array<out String>, grantResults:IntArray){
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if(requestCode==801){
            val allowed=grantResults.firstOrNull()==android.content.pm.PackageManager.PERMISSION_GRANTED
            val result=permission ?: return
            permission=null
            if(allowed)VoiceService.start(this){result.success(it)} else result.success(false)
        }
    }

    override fun onActivityResult(requestCode:Int,resultCode:Int,data:android.content.Intent?){
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode==shareRequest && share!=null){
            val started=resultCode==RESULT_OK && data!=null && runCatching {
                val service=android.content.Intent(this,ShareService::class.java).putExtra("grant",data).putExtra("session",session)
                androidx.core.content.ContextCompat.startForegroundService(this,service)
            }.isSuccess
            share?.success(started);share=null
        }
    }

    override fun onDestroy(){
        share?.success(false);share=null
        stopService(android.content.Intent(this, PlaybackService::class.java))
        ShareService.event=null
        VoiceService.event=null
        PartyMedia.captureFailed=null
        stopMic()
        routes.stop()
        stopService(android.content.Intent(this,ShareService::class.java))
        if(::media.isInitialized) media.setMethodCallHandler(null)
        PartyMedia.stop()
        super.onDestroy()
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        Thread {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Throwable) {
                main.post { result.error("stream_error", e.message ?: "stream resolution failed", e.toString()) }
            }
        }.start()
    }
}
