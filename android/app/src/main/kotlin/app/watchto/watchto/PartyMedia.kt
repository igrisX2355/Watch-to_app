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
    @JvmStatic external fun picture(input:ByteArray)
    @JvmStatic external fun takePicture():ByteArray?
    @JvmStatic external fun screenEnabled():Boolean
    @JvmStatic external fun voiceState():Int
    @Volatile private var recording:AudioRecord?=null
    @Volatile private var playback:AudioTrack?=null
    @Volatile private var selectedInput:AudioDeviceInfo?=null
    @Volatile var recovering = false
    @Synchronized
    fun routeInput(device:AudioDeviceInfo?){selectedInput=device;recording?.setPreferredDevice(device)}

    @Synchronized
    fun voiceStatus()=mapOf("capture" to (recording!=null), "output" to (playback!=null), "inputType" to recording?.routedDevice?.type, "recovering" to recovering)

    @android.annotation.SuppressLint("MissingPermission")
    @Synchronized
    fun talk(){
        if(recording!=null)return
        System.loadLibrary("watchto_media")
        val channel=AudioFormat.CHANNEL_IN_MONO
        val encoding=AudioFormat.ENCODING_PCM_16BIT
        val recorder=AudioRecord(MediaRecorder.AudioSource.VOICE_COMMUNICATION,48000,channel,encoding,maxOf(5760,AudioRecord.getMinBufferSize(48000,channel,encoding)))
        if(recorder.state!=AudioRecord.STATE_INITIALIZED){recorder.release();error("Microphone unavailable")}
        selectedInput?.let { recorder.setPreferredDevice(it) }
        val session=recorder.audioSessionId
        val effects=listOfNotNull(runCatching{AcousticEchoCanceler.create(session)}.getOrNull(),runCatching{NoiseSuppressor.create(session)}.getOrNull(),runCatching{AutomaticGainControl.create(session)}.getOrNull())
        effects.forEach{runCatching{it.enabled=true}}
        try{recorder.startRecording()}catch(failure:Exception){
            effects.forEach{it.release()};recorder.release();throw failure
        }
        recording=recorder
        Thread {
            try {
                android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO)
                val frame=ShortArray(960)
                while(recording===recorder){
                    if(!transferVoiceFrame(frame, { recording===recorder }) { buffer, offset, count ->
                        recorder.read(buffer,offset,count,AudioRecord.READ_BLOCKING)
                    })break
                    if(recording===recorder)capture(frame)
                }
            } finally {
                synchronized(PartyMedia){if(recording===recorder)recording=null}
                effects.forEach{it.release()};recorder.release()
            }
        }.start()
    }

    @Synchronized
    fun listen(){
        if(playback!=null)return
        System.loadLibrary("watchto_media")
        val channel=AudioFormat.CHANNEL_OUT_MONO
        val encoding=AudioFormat.ENCODING_PCM_16BIT
        val track=AudioTrack.Builder().setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            .setAudioFormat(AudioFormat.Builder().setEncoding(encoding).setSampleRate(48000).setChannelMask(channel).build())
            .setBufferSizeInBytes(maxOf(3840,AudioTrack.getMinBufferSize(48000,channel,encoding))).build()
        if(track.state!=AudioTrack.STATE_INITIALIZED){track.release();error("Speaker unavailable")}
        try{track.play()}catch(failure:Exception){track.release();throw failure}
        playback=track
        Thread {
            try {
                android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO)
                val frame=ShortArray(960)
                while(playback===track){
                    render(frame)
                    if(!transferVoiceFrame(frame, { playback===track }) { buffer, offset, count ->
                        track.write(buffer,offset,count,AudioTrack.WRITE_BLOCKING)
                    })break
                }
            } finally {
                synchronized(PartyMedia){if(playback===track)playback=null}
                runCatching{track.stop()};track.release()
            }
        }.start()
    }
    @Synchronized
    fun mute(){val recorder=recording;recording=null;runCatching{recorder?.stop()}}
    @Synchronized
    fun stop(){
        mute()
        val track=playback;playback=null
        runCatching{track?.pause();track?.flush()}
    }
}

internal inline fun transferVoiceFrame(
    frame: ShortArray,
    active: () -> Boolean,
    transfer: (ShortArray, Int, Int) -> Int,
): Boolean {
    var offset = 0
    while (offset < frame.size && active()) {
        val count = transfer(frame, offset, frame.size - offset)
        if (count <= 0 || count > frame.size - offset) return false
        offset += count
    }
    return offset == frame.size && active()
}
