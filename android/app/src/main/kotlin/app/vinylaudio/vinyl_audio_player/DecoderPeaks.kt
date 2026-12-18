package app.vinylaudio.vinyl_audio_player

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Process
import android.os.SystemClock

/**
 * Bounded, low-priority offline decoder. The bars are peaks of PCM frames,
 * never generated noise. An unsupported stream or partial pass yields no bars.
 */
internal object DecoderPeaks {
    private const val MAX_MICROS = 15L * 60 * 1_000_000
    private const val TIME_BUDGET_MS = 16_000L

    fun read(context: Context, uri: Uri, cancelled: () -> Boolean): List<Double> {
        if (cancelled()) return emptyList()
        Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
        val source = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            val start = SystemClock.elapsedRealtime()
            source.setDataSource(context, uri, null)
            val track = (0 until source.trackCount).firstOrNull {
                source.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: return emptyList()
            val format = source.getTrackFormat(track)
            val duration = format.getLong(MediaFormat.KEY_DURATION)
            if (duration !in 1..MAX_MICROS) return emptyList()
            val mime = format.getString(MediaFormat.KEY_MIME) ?: return emptyList()
            source.selectTrack(track)
            val decoder = MediaCodec.createDecoderByType(mime)
            codec = decoder
            decoder.configure(format, null, null, 0)
            decoder.start()
            val envelope = PcmEnvelope(duration)
            val info = MediaCodec.BufferInfo()
            var drained = false
            var encoding = AudioFormat.ENCODING_PCM_16BIT
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            while (!cancelled() && SystemClock.elapsedRealtime() - start < TIME_BUDGET_MS) {
                if (!drained) {
                    val input = decoder.dequeueInputBuffer(3_000)
                    if (input >= 0) {
                        val buf = decoder.getInputBuffer(input) ?: return emptyList()
                        buf.clear()
                        val size = source.readSampleData(buf, 0)
                        if (size < 0) {
                            drained = true
                            decoder.queueInputBuffer(input, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        } else {
                            decoder.queueInputBuffer(input, 0, size, source.sampleTime, 0)
                            source.advance()
                        }
                    }
                }
                val output = decoder.dequeueOutputBuffer(info, 3_000)
                if (output == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val out = decoder.outputFormat
                    if (out.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                        encoding = out.getInteger(MediaFormat.KEY_PCM_ENCODING)
                    }
                    channels = out.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    rate = out.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    continue
                }
                if (output < 0) continue
                try {
                    if (encoding != AudioFormat.ENCODING_PCM_16BIT &&
                        encoding != AudioFormat.ENCODING_PCM_FLOAT) return emptyList()
                    if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                        val pcm = decoder.getOutputBuffer(output) ?: return emptyList()
                        envelope.accept(pcm, info.offset, info.size, info.presentationTimeUs,
                            rate, channels, encoding == AudioFormat.ENCODING_PCM_FLOAT)
                    }
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                        return envelope.finish()
                    }
                } finally {
                    decoder.releaseOutputBuffer(output, false)
                }
            }
        } catch (_: Exception) {
            // Device codec may be absent, in use by playback, or reject this container.
        } finally {
            runCatching { codec?.stop() }
            runCatching { codec?.release() }
            source.release()
        }
        return emptyList()
    }
}
