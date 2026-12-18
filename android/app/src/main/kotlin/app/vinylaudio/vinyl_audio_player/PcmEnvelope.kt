package app.vinylaudio.vinyl_audio_player

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs

/** Computes a sampled overview for a single song, independent of the native decoder. */
internal class PcmEnvelope(private val durationMicros: Long) {
    private val peaks = DoubleArray(96)

    init {
        require(durationMicros > 0 && durationMicros <= Long.MAX_VALUE / peaks.size)
    }

    fun accept(
        buffer: ByteBuffer, offset: Int, size: Int, timestampMicros: Long,
        rate: Int, channels: Int, floatPcm: Boolean,
    ) {
        require(channels in 1..32 && rate in 1..768000)
        require(offset >= 0 && size >= 0 && offset <= buffer.limit() - size)
        val pcm = buffer.order(ByteOrder.nativeOrder())
        val width = if (floatPcm) 4 else 2
        // Sample one frame in eight for the overview. Include every channel.
        for (frame in 0 until size / (width * channels) step 8) {
            val time = timestampMicros + frame * 1_000_000L / rate
            val bin = (time.coerceIn(0, durationMicros) * peaks.size / durationMicros)
                .toInt().coerceAtMost(peaks.lastIndex)
            for (channel in 0 until channels) {
                val pos = offset + (frame * channels + channel) * width
                val level = if (floatPcm) abs(pcm.getFloat(pos).toDouble())
                    else abs(pcm.getShort(pos).toInt()) / 32768.0
                if (level.isFinite() && level > peaks[bin]) peaks[bin] = level
            }
        }
    }

    fun finish(): List<Double> {
        val peak = peaks.maxOrNull() ?: 0.0
        return if (peak > 0) peaks.map { it / peak } else emptyList()
    }
}
