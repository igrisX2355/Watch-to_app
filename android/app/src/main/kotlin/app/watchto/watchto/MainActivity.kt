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
    private lateinit var media: MethodChannel
    private lateinit var video: Media3ViewFactory
    private var screenTexture: ScreenTexture? = null
    private var captureCallback: ((List<Int>?) -> Unit)? = null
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
        video = Media3ViewFactory(messenger)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "watchto/media3_view",
            video
        )
        media = MethodChannel(messenger,"watchto/media")
        media.setMethodCallHandler { call,result ->
            try {
                when(call.method){
                    "speaker" -> { VoiceService.start(this, false); PartyMedia.listen(); result.success(null) }
                    "screenTexture" -> {
                        screenTexture?.close()
                        System.loadLibrary("watchto_media")
                        val texture = ScreenTexture(flutterEngine.renderer) { width, height -> main.post { media.invokeMethod("screenSize", listOf(width, height)) } }
                        screenTexture = texture
                        result.success(texture.id)
                    }
                    "closeScreenTexture" -> { screenTexture?.close(); screenTexture = null; result.success(null) }
                    "voiceStatus" -> result.success(PartyMedia.voiceStatus())
                    "mic" -> {
                        if(call.arguments != true){PartyMedia.mute();VoiceService.mute(this);result.success(true)}
                        else if(microphonePermissions().isEmpty()){VoiceService.start(this, true);PartyMedia.talk();result.success(true)}
                        else if(permission!=null){result.success(false)}
                        else {permission=result;requestPermissions(microphonePermissions(),801)}
                    }
                    "stopVoice" -> { stopService(android.content.Intent(this,VoiceService::class.java));PartyMedia.stop();result.success(null) }
                    "share" -> if(ShareService.running) result.success(true) else if(share!=null) result.success(false) else {
                        share=result
                        startActivityForResult(projection.createScreenCaptureIntent(),802)
                    }
                    "stopScreen" -> {stopService(android.content.Intent(this,ShareService::class.java));result.success(null)}
                    else -> result.notImplemented()
                }
            } catch(error:Exception){result.error("device",error.message,null)}
        }
        captureCallback={size->main.post{media.invokeMethod("projection",size)}}
        ShareService.event=captureCallback
        MethodChannel(messenger, "watchto/player").setMethodCallHandler { call, result ->
            if (call.method == "createTexture") {
                result.success(video.createTexture(this, flutterEngine.renderer))
                return@setMethodCallHandler
            }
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

    private fun microphonePermissions(): Array<String> = buildList {
        add(android.Manifest.permission.RECORD_AUDIO)
        if(android.os.Build.VERSION.SDK_INT>=31)add(android.Manifest.permission.BLUETOOTH_CONNECT)
    }.filter { checkSelfPermission(it)!=android.content.pm.PackageManager.PERMISSION_GRANTED }.toTypedArray()

    override fun onRequestPermissionsResult(requestCode:Int, permissions:Array<out String>, grantResults:IntArray){
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if(requestCode==801){
            val allowed=checkSelfPermission(android.Manifest.permission.RECORD_AUDIO)==android.content.pm.PackageManager.PERMISSION_GRANTED
            permission?.success(allowed && runCatching { VoiceService.start(this, true);PartyMedia.talk() }.isSuccess)
            permission=null
        }
    }

    override fun onActivityResult(requestCode:Int,resultCode:Int,data:android.content.Intent?){
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode==802){
            val started=resultCode==RESULT_OK && data!=null && runCatching {
                val service=android.content.Intent(this,ShareService::class.java).putExtra("grant",data)
                androidx.core.content.ContextCompat.startForegroundService(this,service)
            }.isSuccess
            share?.success(started);share=null
        }
    }

    override fun onDestroy(){
        if (::video.isInitialized) video.closeTextures()
        screenTexture?.close(); screenTexture = null
        stopService(android.content.Intent(this, PlaybackService::class.java))
        if(ShareService.event===captureCallback)ShareService.event=null
        // Enabled capture/call services own their lifetime beyond this activity.
        if(::media.isInitialized) media.setMethodCallHandler(null)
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
