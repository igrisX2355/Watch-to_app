package app.watchto.watchto

import android.media.*
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.AutomaticGainControl
import android.media.audiofx.NoiseSuppressor
import androidx.annotation.Keep

@Keep
object PartyMedia {
    @JvmStatic external fun capture(input:ShortArray)
    @JvmStatic external fun render(output:ShortArray)
    @JvmStatic external fun picture(session:Long,input:ByteArray)
    @Volatile private var recording:AudioRecord?=null
    @Volatile private var playback:AudioTrack?=null
    @Volatile var captureFailed:(()->Unit)?=null

    @android.annotation.SuppressLint("MissingPermission")
    fun talk(){
        if(recording!=null)return
        System.loadLibrary("watchto_media")
        val channel=AudioFormat.CHANNEL_IN_MONO
        val encoding=AudioFormat.ENCODING_PCM_16BIT
        val recorder=AudioRecord(MediaRecorder.AudioSource.VOICE_COMMUNICATION,48000,channel,encoding,maxOf(5760,AudioRecord.getMinBufferSize(48000,channel,encoding)))
        if(recorder.state!=AudioRecord.STATE_INITIALIZED){recorder.release();error("Microphone unavailable")}
        val session=recorder.audioSessionId
        val effects=listOfNotNull(runCatching{AcousticEchoCanceler.create(session)}.getOrNull(),runCatching{NoiseSuppressor.create(session)}.getOrNull(),runCatching{AutomaticGainControl.create(session)}.getOrNull())
        effects.forEach{runCatching{it.enabled=true}}
        try {
            recorder.startRecording()
            check(recorder.recordingState==AudioRecord.RECORDSTATE_RECORDING)
        } catch (error:Exception) {
            effects.forEach{it.release()};recorder.release();throw error
        }
        recording=recorder
        Thread {
            try {
                android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO)
                val frame=ShortArray(960)
                var filled=0
                while(recording===recorder){
                    val count=recorder.read(frame,filled,frame.size-filled)
                    if(count<=0)break
                    filled+=count
                    if(filled==frame.size){
                        if(recording===recorder)capture(frame)
                        filled=0
                    }
                }
            } finally {
                if(recording===recorder){recording=null;captureFailed?.invoke()}
                effects.forEach{it.release()};recorder.release()
            }
        }.start()
    }

    fun listen(){
        if(playback!=null)return
        System.loadLibrary("watchto_media")
        val channel=AudioFormat.CHANNEL_OUT_MONO
        val encoding=AudioFormat.ENCODING_PCM_16BIT
        val track=AudioTrack.Builder().setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            .setAudioFormat(AudioFormat.Builder().setEncoding(encoding).setSampleRate(48000).setChannelMask(channel).build())
            .setBufferSizeInBytes(maxOf(3840,AudioTrack.getMinBufferSize(48000,channel,encoding))).build()
        track.play();playback=track
        Thread {
            try {
                android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO)
                val frame=ShortArray(960)
                while(playback===track){render(frame);if(track.write(frame,0,frame.size)<0)break}
            } finally {track.release()}
        }.start()
    }
    fun mute(){val recorder=recording;recording=null;runCatching{recorder?.stop()}}
    fun stop(){mute();playback=null}
}
