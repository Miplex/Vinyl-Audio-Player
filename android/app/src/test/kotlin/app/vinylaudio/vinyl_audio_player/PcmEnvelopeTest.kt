package app.vinylaudio.vinyl_audio_player

import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PcmEnvelopeTest {
    @Test fun stereoRightChannelAndSignedMinimum() {
        val envelope = PcmEnvelope(96_000L)
        val data = ByteBuffer.allocate(64).order(ByteOrder.nativeOrder())
        data.putShort(2, Short.MIN_VALUE)
        data.putShort(32, 16384)
        envelope.accept(data, 0, 64, 0, 8000, 2, false)
        val result = envelope.finish()
        assertEquals(96, result.size)
        assertEquals(1.0, result[0], 0.0)
        assertEquals(0.5, result[1], 0.0)
        assertTrue(result.drop(2).all { it == 0.0 })
    }

    @Test fun floatOffsetsAndTimestampsAreBounded() {
        val envelope = PcmEnvelope(96_000L)
        val data = ByteBuffer.allocate(16).order(ByteOrder.nativeOrder())
        data.putFloat(0, 1f)
        data.putFloat(4, -0.2f)
        data.putFloat(8, 0.4f)
        data.putFloat(12, Float.NaN)
        envelope.accept(data, 4, 4, -10, 48000, 1, true)
        envelope.accept(data, 8, 4, 100_000, 48000, 1, true)
        envelope.accept(data, 12, 4, 48_000, 48000, 1, true)
        val result = envelope.finish()
        assertEquals(0.5, result.first(), 0.0001)
        assertEquals(1.0, result.last(), 0.0)
        assertEquals(0.0, result[48], 0.0)
    }

    @Test fun silenceHasNoInventedSignal() {
        val envelope = PcmEnvelope(500_000L)
        envelope.accept(ByteBuffer.allocate(4096), 0, 4096, 0, 44100, 2, false)
        assertTrue(envelope.finish().isEmpty())
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsOutOfBoundsBuffers() {
        PcmEnvelope(1L).accept(ByteBuffer.allocate(4), 2, 4, 0, 48000, 1, false)
    }
}
