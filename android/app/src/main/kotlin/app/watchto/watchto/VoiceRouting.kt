package app.watchto.watchto

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper

/** Communication routing is enabled only while the microphone is enabled. */
class VoiceRouting(context: Context) : AutoCloseable {
    private val bluetoothAllowed = Build.VERSION.SDK_INT < 31 || context.checkSelfPermission(android.Manifest.permission.BLUETOOTH_CONNECT) == android.content.pm.PackageManager.PERMISSION_GRANTED
    private val manager = context.getSystemService(AudioManager::class.java)
    private val handler = Handler(Looper.getMainLooper())
    private val previousMode = manager.mode
    private val previousSpeaker = manager.isSpeakerphoneOn
    private var closed = false
    private var sco = false
    private val retry = Runnable { refresh() }
    private val devices = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>) { refresh() }
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) { refresh() }
    }
    init { manager.registerAudioDeviceCallback(devices, handler); refresh() }
    @android.annotation.SuppressLint("MissingPermission")
    fun refresh() {
        if (closed) return
        handler.removeCallbacks(retry)
        manager.mode = AudioManager.MODE_IN_COMMUNICATION
        if (Build.VERSION.SDK_INT >= 31) {
            val selected = manager.availableCommunicationDevices.filter { bluetoothAllowed || priority(it.type)!=0 }.minByOrNull { priority(it.type) } ?: return
            if (manager.communicationDevice?.id != selected.id && !manager.setCommunicationDevice(selected)) {
                handler.postDelayed(retry, 500)
            }
        } else {
            val bluetooth = manager.getDevices(AudioManager.GET_DEVICES_INPUTS).any { it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO }
            if (bluetooth && !sco) {
                manager.isSpeakerphoneOn = false
                manager.startBluetoothSco(); manager.isBluetoothScoOn = true; sco = true
            } else if (!bluetooth && sco) {
                manager.isBluetoothScoOn = false; manager.stopBluetoothSco(); sco = false
            }
        }
        PartyMedia.routeInput(preferredInput())
    }
    fun preferredInput(): AudioDeviceInfo? {
        if (closed) return null
        val selected = if (Build.VERSION.SDK_INT >= 31) manager.communicationDevice?.type else null
        return manager.getDevices(AudioManager.GET_DEVICES_INPUTS).filter { (bluetoothAllowed || priority(it.type)!=0) && (selected == null || it.type == selected) }
            .minByOrNull { priority(it.type) }
    }
    override fun close() {
        if (closed) return
        closed = true; handler.removeCallbacks(retry)
        PartyMedia.routeInput(null)
        manager.unregisterAudioDeviceCallback(devices)
        if (Build.VERSION.SDK_INT >= 31) manager.clearCommunicationDevice()
        else if (sco) { manager.isBluetoothScoOn = false; manager.stopBluetoothSco() }
        manager.isSpeakerphoneOn = previousSpeaker
        if (manager.mode == AudioManager.MODE_IN_COMMUNICATION) manager.mode = previousMode
    }
    companion object {
        // A2DP is an output-only music route, never a microphone candidate.
        internal fun priority(type: Int): Int = when (type) {
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO, 26 /* BLE_HEADSET */ -> 0
            AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_USB_HEADSET -> 1
            AudioDeviceInfo.TYPE_BUILTIN_EARPIECE, AudioDeviceInfo.TYPE_BUILTIN_MIC -> 2
            else -> 3
        }
    }
}
