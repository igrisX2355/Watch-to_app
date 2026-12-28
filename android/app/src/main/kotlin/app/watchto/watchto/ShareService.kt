package app.watchto.watchto

import android.app.*
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.*
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer

class ShareService:Service(){
    companion object {
        var event:((Long,List<Int>?)->Unit)?=null
        @Volatile var paused=false
    }
    private var session=0L
    private val worker=HandlerThread("watchto-screen")
    private lateinit var handler:Handler
    private var projection:MediaProjection?=null
    private var display:VirtualDisplay?=null
    @Volatile private var reader:ImageReader?=null
    private var last=0L
    private var dimensions=Pair(0,0)
    private val callback=object:MediaProjection.Callback(){
        override fun onStop(){stopSelf()}
        override fun onCapturedContentResize(width:Int,height:Int){resize(width,height)}
    }
    override fun onBind(intent:Intent?)=null
    override fun onCreate(){
        super.onCreate();worker.start();handler=Handler(worker.looper)
        if(Build.VERSION.SDK_INT>=26)getSystemService(NotificationManager::class.java).createNotificationChannel(NotificationChannel("screen","Screen sharing",NotificationManager.IMPORTANCE_LOW))
        val stop=PendingIntent.getService(this,817,Intent(this,ShareService::class.java).setAction("stop"),PendingIntent.FLAG_IMMUTABLE)
        val notification=androidx.core.app.NotificationCompat.Builder(this,"screen")
            .setSmallIcon(android.R.drawable.ic_menu_share)
            .setContentTitle("Watchto is sharing your screen")
            .addAction(android.R.drawable.ic_media_pause,"Stop sharing",stop)
            .setOngoing(true).build()
        startForeground(817,notification)
    }
    override fun onStartCommand(intent:Intent?,flags:Int,startId:Int):Int{
        if(intent?.action=="stop"){stopSelf();return START_NOT_STICKY}
        val requested=intent?.getLongExtra("session",0L)?:0L
        if(projection!=null){
            if(requested!=session)event?.invoke(requested,null)
            return START_NOT_STICKY
        }
        session=requested
        paused=false
        val data=intent?.let{androidx.core.content.IntentCompat.getParcelableExtra(it,"grant",Intent::class.java)}
        if(data==null){stopSelf();return START_NOT_STICKY}
        runCatching {
            System.loadLibrary("watchto_media")
            projection=getSystemService(MediaProjectionManager::class.java).getMediaProjection(Activity.RESULT_OK,data)
            projection!!.registerCallback(callback,Handler(Looper.getMainLooper()))
            resize(resources.displayMetrics.widthPixels,resources.displayMetrics.heightPixels)
        }.onFailure{stopSelf()}
        return START_NOT_STICKY
    }
    override fun onConfigurationChanged(config:android.content.res.Configuration){
        super.onConfigurationChanged(config)
        if(Build.VERSION.SDK_INT<34)resize(resources.displayMetrics.widthPixels,resources.displayMetrics.heightPixels)
    }
    private fun resize(width:Int,height:Int){
        if(width<1 || height<1 || projection==null)return
        runCatching { configureDisplay(width,height) }.onFailure { stopSelf() }
    }
    private fun configureDisplay(width:Int,height:Int){
        val scale=minOf(1f,1920f/maxOf(width,height),1080f/minOf(width,height))
        val columns=maxOf(1,(width*scale).toInt());val rows=maxOf(1,(height*scale).toInt())
        if(dimensions==Pair(columns,rows))return
        dimensions=Pair(columns,rows)
        val density=resources.displayMetrics.densityDpi
        val next=ImageReader.newInstance(columns,rows,PixelFormat.RGBA_8888,2)
        val previous=reader
        reader=next
        previous?.close()
        val bytes=ByteArrayOutputStream()
        val bitmap=Bitmap.createBitmap(columns,rows,Bitmap.Config.ARGB_8888)
        val pixels=ByteBuffer.allocateDirect(bitmap.byteCount)
        next.setOnImageAvailableListener({stream->
            runCatching {
                stream.acquireLatestImage()?.use{image->
                    val now=SystemClock.elapsedRealtime()
                    if(paused || stream!==reader || now-last<100)return@use
                    last=now
                    val plane=image.planes[0]
                    val buffer=plane.buffer
                    if(plane.rowStride==bitmap.rowBytes){
                        bitmap.copyPixelsFromBuffer(buffer)
                    }else{
                        pixels.clear()
                        for(row in 0 until rows){
                            val start=row*plane.rowStride
                            buffer.limit(start+bitmap.rowBytes)
                            buffer.position(start)
                            pixels.put(buffer)
                        }
                        pixels.flip()
                        bitmap.copyPixelsFromBuffer(pixels)
                    }
                    bytes.reset()
                    if(bitmap.compress(Bitmap.CompressFormat.JPEG,65,bytes) && !paused && stream===reader)
                        PartyMedia.picture(session,bytes.toByteArray())
                }
            }
        },handler)
        if(display==null)display=projection!!.createVirtualDisplay("Watchto",columns,rows,density,DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,next.surface,null,handler)
        else {display?.resize(columns,rows,density);display?.surface=next.surface}
        if(display==null){stopSelf();return}
        event?.invoke(session,listOf(columns,rows))
    }
    override fun onDestroy(){
        paused=true
        projection?.unregisterCallback(callback);display?.release();reader?.close();reader=null;projection?.stop();projection=null
        worker.quitSafely();event?.invoke(session,null);super.onDestroy()
    }
}
