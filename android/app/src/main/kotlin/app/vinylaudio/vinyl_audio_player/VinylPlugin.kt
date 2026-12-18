package app.vinylaudio.vinyl_audio_player

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

/** Owned by the same FlutterEngine as audio_service, not by a transient view. */
class VinylPlugin : FlutterPlugin, ActivityAware, PluginRegistry.ActivityResultListener {
    private companion object {
        const val FILES = 0x43a1
        const val FOLDER = 0x43a2
    }
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private val decoder = Executors.newSingleThreadExecutor()
    private val generation = AtomicLong()
    private val equalizer = SessionEqualizer()
    private lateinit var storage: SafLibrary
    private lateinit var libraryChannel: MethodChannel
    private lateinit var effectChannel: MethodChannel
    private var binding: ActivityPluginBinding? = null
    private var pending: MethodChannel.Result? = null
    private var expectedCode = -1
    @Volatile private var closed = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        storage = SafLibrary(binding.applicationContext)
        libraryChannel = MethodChannel(binding.binaryMessenger, "app.vinylaudio/library")
        libraryChannel.setMethodCallHandler(::libraryCall)
        effectChannel = MethodChannel(binding.binaryMessenger, "app.vinylaudio/equalizer")
        effectChannel.setMethodCallHandler(equalizer::handle)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        closed = true
        generation.incrementAndGet()
        libraryChannel.setMethodCallHandler(null)
        effectChannel.setMethodCallHandler(null)
        equalizer.release()
        io.shutdownNow()
        decoder.shutdownNow()
        pending = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        binding?.removeActivityResultListener(this)
        binding = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        onDetachedFromActivityForConfigChanges()
        pending?.success(null)
        pending = null
    }

    private fun async(reply: MethodChannel.Result, waveform: Boolean = false, block: () -> Any?) {
        val pool = if (waveform) decoder else io
        pool.execute {
            try {
                val result = block()
                main.post { if (!closed) reply.success(result) }
            } catch (_: SecurityException) {
                main.post { if (!closed) reply.error("access", "Access denied or expired. Select it again.", null) }
            } catch (_: java.io.FileNotFoundException) {
                main.post { if (!closed) reply.error("missing", "Source is no longer available.", null) }
            } catch (_: IllegalArgumentException) {
                main.post { if (!closed) reply.error("invalid", "Unsupported selection or library limit reached.", null) }
            } catch (_: Exception) {
                main.post { if (!closed) reply.error("provider", "Could not read this document provider.", null) }
            }
        }
    }

    private fun libraryCall(call: MethodCall, reply: MethodChannel.Result) {
        if (call.method == "pickFiles" || call.method == "pickFolder") {
            openPicker(call.method == "pickFolder", reply)
            return
        }
        val value = call.argument<String>("uri")
        if (value == null || !value.startsWith("content://")) {
            return reply.error("uri", "Expected a document URI.", null)
        }
        val uri = Uri.parse(value)
        when (call.method) {
            "scanFolder" -> async(reply) { storage.scan(uri) }
            "forgetFolder", "forgetFile" -> async(reply) { storage.forget(uri); null }
            "metadata" -> async(reply) { storage.metadata(uri) }
            "waveform" -> {
                val current = generation.incrementAndGet()
                async(reply, waveform = true) {
                    storage.waveform(uri) { generation.get() != current || closed }
                }
            }
            else -> reply.notImplemented()
        }
    }

    private fun openPicker(folder: Boolean, reply: MethodChannel.Result) {
        val activity = binding?.activity
            ?: return reply.error("activity", "Return to the app before selecting music.", null)
        if (pending != null) return reply.error("busy", "A picker is already open.", null)
        expectedCode = if (folder) FOLDER else FILES
        val intent = Intent(if (folder) Intent.ACTION_OPEN_DOCUMENT_TREE else Intent.ACTION_OPEN_DOCUMENT)
        intent.putExtra(Intent.EXTRA_LOCAL_ONLY, true)
        if (!folder) {
            // Some providers classify valid ALAC/Opus files as application/octet-stream.
            intent.type = "*/*"
            intent.addCategory(Intent.CATEGORY_OPENABLE)
            intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        pending = reply
        try {
            activity.startActivityForResult(intent, expectedCode)
        } catch (_: Exception) {
            pending = null
            reply.error("picker", "No compatible document picker available.", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val reply = pending ?: return false
        if (requestCode != expectedCode) return false
        pending = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            reply.success(null)
            return true
        }
        val uris = linkedSetOf<Uri>()
        data.data?.let { uris.add(it) }
        data.clipData?.let { clip ->
            for (n in 0 until clip.itemCount) clip.getItemAt(n).uri?.let { uris.add(it) }
        }
        async(reply) {
            if (requestCode == FOLDER) {
                uris.firstOrNull()?.let { storage.keepFolder(it) }
            } else {
                storage.keepFiles(uris)
            }
        }
        return true
    }
}
