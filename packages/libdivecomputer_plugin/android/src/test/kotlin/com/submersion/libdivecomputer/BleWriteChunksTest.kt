package com.submersion.libdivecomputer

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test

// Issue #5394: a write-without-response larger than the negotiated ATT
// payload (MTU - 3) cannot go out as one ATT Write Command, so it is split.
class BleWriteChunksTest {

    private fun bytes(count: Int) = ByteArray(count) { it.toByte() }

    @Test
    fun aWriteThatFitsGoesOutWhole() {
        val data = bytes(20)
        val chunks = BleWriteChunks.split(data, mtu = 23, withoutResponse = true)
        assertEquals(1, chunks.size)
        assertSame(data, chunks[0])
    }

    @Test
    fun aWriteLargerThanThePayloadIsSplitInOrder() {
        // A libdivecomputer HDLC frame for Divesoft's MSG_CONNECT is 27 bytes:
        // too big for the 20-byte payload of an unnegotiated link.
        val data = bytes(27)
        val chunks = BleWriteChunks.split(data, mtu = 23, withoutResponse = true)
        assertEquals(listOf(20, 7), chunks.map { it.size })
        assertArrayEquals(data, chunks.reduce { acc, next -> acc + next })
    }

    @Test
    fun aFullHdlcBufferFitsAMtuOf247() {
        // libdivecomputer sizes Divesoft's HDLC writes to 244 bytes, the
        // payload of the 247-byte MTU the protocol was built around.
        val chunks = BleWriteChunks.split(bytes(244), mtu = 247, withoutResponse = true)
        assertEquals(1, chunks.size)
    }

    @Test
    fun anExactMultipleLeavesNoEmptyTail() {
        val chunks = BleWriteChunks.split(bytes(40), mtu = 23, withoutResponse = true)
        assertEquals(listOf(20, 20), chunks.map { it.size })
    }

    @Test
    fun aWriteWithResponseIsNeverSplit() {
        // Android turns an oversized write request into a long write
        // (prepare + execute) itself, so the peripheral sees one value.
        val data = bytes(100)
        val chunks = BleWriteChunks.split(data, mtu = 23, withoutResponse = false)
        assertEquals(1, chunks.size)
        assertSame(data, chunks[0])
    }

    @Test
    fun anImplausibleMtuStillMakesProgress() {
        // Below the ATT minimum of 23 nothing sensible is known; fall back to
        // the minimum rather than looping on a zero-byte payload.
        val chunks = BleWriteChunks.split(bytes(45), mtu = 0, withoutResponse = true)
        assertEquals(listOf(20, 20, 5), chunks.map { it.size })
    }

    @Test
    fun aPieceNeverExceedsTheLargestAttributeValue() {
        // At Android's 517-byte MTU the ATT payload is 514, but no attribute
        // value may exceed 512 bytes and BluetoothGatt refuses a longer one.
        val chunks = BleWriteChunks.split(bytes(600), mtu = 517, withoutResponse = true)
        assertEquals(listOf(512, 88), chunks.map { it.size })
    }

    @Test
    fun anEmptyWriteGoesOutAsIs() {
        val chunks = BleWriteChunks.split(ByteArray(0), mtu = 23, withoutResponse = true)
        assertEquals(1, chunks.size)
        assertEquals(0, chunks[0].size)
    }
}
