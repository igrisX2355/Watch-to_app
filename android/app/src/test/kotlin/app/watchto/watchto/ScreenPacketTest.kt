package app.watchto.watchto
import java.nio.ByteBuffer
import org.junit.Assert.*
import org.junit.Test
class ScreenPacketTest {
    @Test fun preservesDimensionsTimestampSequenceAndAnnexB() {
        val data=ScreenPacket.encode(1920,1080,123456L,7,byteArrayOf(0,0,0,1,0x67),ByteBuffer.wrap(byteArrayOf(0,0,0,1,0x65)))
        assertArrayEquals(byteArrayOf(87,84,65,49,7,-128,4,56), data.copyOfRange(0,8))
        val header=ScreenPacket.header(data)!!
        assertEquals(1920,header.width);assertEquals(1080,header.height)
        assertEquals(123456L,header.sentMs);assertEquals(7,header.sequence)
        assertEquals(34,data.size)
    }
    @Test fun rejectsMalformedAndOversizedFrames() {
        assertNull(ScreenPacket.header(ByteArray(24)))
        assertNull(ScreenPacket.header(ByteArray(ScreenPacket.MAX_BYTES+1)))
        val valid=ScreenPacket.encode(2,2,0,0,byteArrayOf(),ByteBuffer.wrap(byteArrayOf(1)))
        valid[23]=0;assertNull(ScreenPacket.header(valid))
        assertThrows(IllegalArgumentException::class.java) { ScreenPacket.encode(0,2,0,0,byteArrayOf(),ByteBuffer.wrap(byteArrayOf(1))) }
    }
}
