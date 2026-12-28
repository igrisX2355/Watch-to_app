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

class ShareService:Service(){
    companion object {var event:((List<Int>?)->Unit)?=null}
    private val worker=HandlerThread("watchto-screen")
    private lateinit var handler:Handler
    private var projection:MediaProjection?=null
    private var display:VirtualDisplay?=null
    private var reader:ImageReader?=null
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
        val notification=androidx.core.app.NotificationCompat.Builder(this,"screen").setSmallIcon(android.R.drawable.ic_menu_share).setContentTitle("Soul Watch is sharing your screen").setOngoing(true).build()
        startForeground(817,notification)
    }
    override fun onStartCommand(intent:Intent?,flags:Int,startId:Int):Int{
        val data=intent?.getParcelableExtra<Intent>("grant")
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
        val scale=minOf(1f,1920f/maxOf(width,height),1080f/minOf(width,height))
        val columns=maxOf(1,(width*scale).toInt());val rows=maxOf(1,(height*scale).toInt())
        if(dimensions==Pair(columns,rows))return
        dimensions=Pair(columns,rows)
        val density=resources.displayMetrics.densityDpi
        val next=ImageReader.newInstance(columns,rows,PixelFormat.RGBA_8888,2)
        next.setOnImageAvailableListener({stream->
            runCatching {
                stream.acquireLatestImage()?.use{image->
                    val now=SystemClock.elapsedRealtime()
                    if(now-last<100)return@use
                    last=now
                    val plane=image.planes[0]
                    val bitmap=Bitmap.createBitmap(plane.rowStride/plane.pixelStride,rows,Bitmap.Config.ARGB_8888)
                    bitmap.copyPixelsFromBuffer(plane.buffer)
                    val cropped=Bitmap.createBitmap(bitmap,0,0,columns,rows)
                    val bytes=ByteArrayOutputStream();cropped.compress(Bitmap.CompressFormat.JPEG,65,bytes)
                    PartyMedia.picture(bytes.toByteArray())
                    if(cropped!==bitmap)cropped.recycle()
                    bitmap.recycle()
                }
            }
        },handler)
        if(display==null)display=projection!!.createVirtualDisplay("Soul Watch",columns,rows,density,DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,next.surface,null,handler)
        else {display?.resize(columns,rows,density);display?.surface=next.surface}
        reader?.close();reader=next;event?.invoke(listOf(columns,rows))
    }
    override fun onDestroy(){
        projection?.unregisterCallback(callback);display?.release();reader?.close();projection?.stop();projection=null
        worker.quitSafely();event?.invoke(null);super.onDestroy()
    }
}
