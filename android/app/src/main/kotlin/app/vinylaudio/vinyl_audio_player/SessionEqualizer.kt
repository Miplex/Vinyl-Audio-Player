package app.vinylaudio.vinyl_audio_player

import android.media.audiofx.Equalizer
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/** Device-dependent. Never attach to session zero (global output). */
internal class SessionEqualizer {
    private var effect: Equalizer? = null
    private var sessionId = -1

    fun release() {
        runCatching { effect?.release() }
        effect = null
        sessionId = -1
    }

    fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "attach" -> {
                val id = (call.arguments as? Number)?.toInt() ?: -1
                if (id != sessionId) release()
                if (id <= 0) {
                    reply.success(emptyList<Double>())
                    return
                }
                try {
                    val eq = effect ?: Equalizer(0, id).also { effect = it; sessionId = id }
                    check(eq.hasControl())
                    val centers = List(eq.numberOfBands.toInt()) { index ->
                        eq.getCenterFreq(index.toShort()) / 1000.0
                    }
                    check(centers.isNotEmpty())
                    reply.success(centers)
                } catch (_: Exception) {
                    release()
                    reply.success(emptyList<Double>())
                }
            }
            "setGain" -> {
                val ok = runCatching {
                    val eq = checkNotNull(effect)
                    val index = checkNotNull(call.argument<Number>("index")).toInt()
                    val gain = checkNotNull(call.argument<Number>("db")).toDouble()
                    require(gain.isFinite() && index in 0 until eq.numberOfBands.toInt())
                    val bounds = eq.bandLevelRange
                    val level = (gain * 100).roundToInt().coerceIn(bounds[0].toInt(), bounds[1].toInt())
                    eq.setBandLevel(index.toShort(), level.toShort())
                    if (!eq.enabled) check(eq.setEnabled(true) == 0)
                    true
                }.getOrDefault(false)
                reply.success(ok)
            }
            "release" -> {
                release()
                reply.success(null)
            }
            else -> reply.notImplemented()
        }
    }
}
