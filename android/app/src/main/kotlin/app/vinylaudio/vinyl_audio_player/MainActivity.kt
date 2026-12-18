package app.vinylaudio.vinyl_audio_player

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        // audio_service owns a cached engine. Register once, not once per rotation.
        if (!engine.plugins.has(VinylPlugin::class.java)) {
            engine.plugins.add(VinylPlugin())
        }
    }
}
