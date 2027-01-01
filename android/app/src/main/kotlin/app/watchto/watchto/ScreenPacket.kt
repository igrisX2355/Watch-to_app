package app.watchto.watchto

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** One independent AVC access unit; dimensions travel with rotations. */
object ScreenPacket {
    const val HEADER = 24
    const val MAX_BYTES = 2_000_000
    private const val MAGIC = 0x57544131 // WTA1, network byte order
    data class Header(val width: Int, val height: Int, val sentMs: Long, val sequence: Int)
    fun encode(width: Int, height: Int, sentMs: Long, sequence: Int, config: ByteArray, frame: ByteBuffer): ByteArray {
        require(width in 1..4096 && height in 1..4096)
        val size = HEADER + config.size + frame.remaining()
        require(size in HEADER + 1..MAX_BYTES)
        val packet = ByteBuffer.allocate(size).order(ByteOrder.BIG_ENDIAN)
        packet.putInt(MAGIC).putShort(width.toShort()).putShort(height.toShort())
            .putLong(sentMs).putInt(sequence).putInt(1)
        packet.put(config).put(frame)
        return packet.array()
    }
    fun header(packet: ByteArray): Header? {
        if (packet.size !in HEADER + 1..MAX_BYTES) return null
        val input = ByteBuffer.wrap(packet).order(ByteOrder.BIG_ENDIAN)
        if (input.int != MAGIC) return null
        val width = input.short.toInt() and 65535
        val height = input.short.toInt() and 65535
        val sent = input.long
        val sequence = input.int
        if (input.int != 1 || width !in 1..4096 || height !in 1..4096) return null
        return Header(width, height, sent, sequence)
    }
}
