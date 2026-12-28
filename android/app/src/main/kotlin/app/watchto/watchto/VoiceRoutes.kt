package app.watchto.watchto

import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper

internal fun chooseVoiceRoute(request: String, available: Set<String>): String? {
    if (request in available) return request
    return listOf("Wired", "Bluetooth", "Speaker", "Earpiece").firstOrNull { it in available }
}

@Suppress("DEPRECATION")
internal class VoiceRoutes(private val audio: AudioManager, private val update: (Map<String, Any>) -> Unit) {
    private var active = false
    private var selected = "Auto"
    private var oldMode = AudioManager.MODE_NORMAL
    private var oldSpeaker = false
    private var sco = false
    private val handler = Handler(Looper.getMainLooper())
    private val refresh = Runnable { if (active) runCatching { select(selected) } }
    private val callback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<AudioDeviceInfo>) = changed()
        override fun onAudioDevicesRemoved(removed: Array<AudioDeviceInfo>) = changed()
    }

    private fun changed() {
        handler.removeCallbacks(refresh)
        if (active) handler.postDelayed(refresh, 300)
    }

    fun start() {
        if (active) return
        oldMode = audio.mode
        oldSpeaker = audio.isSpeakerphoneOn
        active = true
        audio.mode = AudioManager.MODE_IN_COMMUNICATION
        audio.registerAudioDeviceCallback(callback, handler)
        select("Auto")
    }

    fun select(request: String) {
        if (!active) return
        val devices = if (Build.VERSION.SDK_INT >= 31) audio.availableCommunicationDevices
            else audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).toList()
        val routes = mutableMapOf<String, AudioDeviceInfo>()
        for (device in devices) {
            val name = when (device.type) {
                AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                AudioDeviceInfo.TYPE_USB_HEADSET, AudioDeviceInfo.TYPE_USB_DEVICE -> "Wired"
                AudioDeviceInfo.TYPE_BLUETOOTH_SCO, AudioDeviceInfo.TYPE_BLE_HEADSET,
                AudioDeviceInfo.TYPE_HEARING_AID -> "Bluetooth"
                AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Speaker"
                AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "Earpiece"
                else -> continue
            }
            routes[name] = device
        }
        selected = if (request in routes) request else "Auto"
        val route = chooseVoiceRoute(selected, routes.keys)
        val device = routes[route]
        if (Build.VERSION.SDK_INT >= 31) {
            if (device == null || (audio.communicationDevice?.id != device.id && !audio.setCommunicationDevice(device))) {
                audio.clearCommunicationDevice()
                selected = "Auto"
            }
        } else {
            if (sco && route != "Bluetooth") {
                audio.stopBluetoothSco()
                sco = false
            }
            audio.isSpeakerphoneOn = route == "Speaker"
            if (route == "Bluetooth" && !sco && audio.isBluetoothScoAvailableOffCall) {
                audio.startBluetoothSco()
                sco = true
            }
        }
        update(mapOf("selected" to selected, "routes" to (listOf("Auto") + routes.keys)))
    }

    fun stop() {
        if (!active) return
        active = false
        handler.removeCallbacks(refresh)
        runCatching { audio.unregisterAudioDeviceCallback(callback) }
        runCatching {
            if (Build.VERSION.SDK_INT >= 31) audio.clearCommunicationDevice() else {
                if (sco) audio.stopBluetoothSco()
                sco = false
                audio.isSpeakerphoneOn = oldSpeaker
            }
        }
        if (audio.mode == AudioManager.MODE_IN_COMMUNICATION) audio.mode = oldMode
    }
}
