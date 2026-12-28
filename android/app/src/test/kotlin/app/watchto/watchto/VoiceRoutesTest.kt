package app.watchto.watchto

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class VoiceRoutesTest {
    @Test fun prefersHeadsetsButHonorsManualSpeaker() {
        val devices = setOf("Speaker", "Wired", "Bluetooth", "Earpiece")
        assertEquals("Wired", chooseVoiceRoute("Auto", devices))
        assertEquals("Bluetooth", chooseVoiceRoute("Auto", devices - "Wired"))
        assertEquals("Speaker", chooseVoiceRoute("Speaker", devices))
    }

    @Test fun disconnectFallsBackToAnAvailableRoute() {
        assertEquals("Speaker", chooseVoiceRoute("Bluetooth", setOf("Earpiece", "Speaker")))
        assertNull(chooseVoiceRoute("Auto", emptySet()))
    }
}
