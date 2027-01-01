package com.submersion.libdivecomputer

// Splits a command write to fit one ATT packet (issue #5394).
//
// Pure Kotlin (no Android imports) so it runs as a plain JVM test.
//
// A write without response travels as a single ATT Write Command, whose value
// can be at most MTU - 3 bytes. Android does not fragment one: depending on
// the stack an oversized value is truncated on the air or the write fails, and
// either way the computer never sees the whole command. libdivecomputer sizes
// its writes for the MTU a protocol was designed around (244 bytes of HDLC for
// Divesoft, the payload of a 247-byte MTU), so when the link settles on a
// smaller MTU the command has to go out in pieces. A serial stream reassembles
// them; that is what the HDLC framing on top is for.
//
// A write with response is left whole: Android sends an oversized one as a
// long write (prepare + execute), and the peripheral receives a single value.
object BleWriteChunks {
    // The ATT default MTU, in force until an exchange raises it.
    const val DEFAULT_MTU = 23

    // ATT opcode (1) plus attribute handle (2).
    private const val ATT_WRITE_HEADER = 3

    // The largest attribute value ATT allows. At Android's 517-byte MTU the
    // payload would be 514, but BluetoothGatt refuses any value over 512.
    private const val MAX_ATTRIBUTE_VALUE = 512

    fun split(data: ByteArray, mtu: Int, withoutResponse: Boolean): List<ByteArray> {
        // Nothing below the ATT minimum is a real MTU; fall back to it so a
        // bad value can never produce a zero-byte payload.
        val payload = minOf(maxOf(mtu, DEFAULT_MTU) - ATT_WRITE_HEADER, MAX_ATTRIBUTE_VALUE)
        if (!withoutResponse || data.size <= payload) return listOf(data)
        return (data.indices step payload).map { start ->
            data.copyOfRange(start, minOf(start + payload, data.size))
        }
    }
}
