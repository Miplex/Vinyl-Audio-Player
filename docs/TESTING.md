# Testing

Use `flutter analyze` and `flutter test` on Flutter 3.44.4. The normal test suite covers the Dart state/BLoC, storage and migrations with real SQLite, queue order, engine command/error semantics, protocol handling with a stand-in transport, and widget interaction/resizing. The Flutter widget tests use controlled adapters and do not stand in for a physical device.

The optional codec tests generate their own short tones. No song files or third-party album art are required:

```sh
python3 scripts/qa_linux_audio.py --fixtures-only /tmp/vinyl-fixtures
VINYL_FIXTURES=/tmp/vinyl-fixtures flutter test test/library_test.dart
VINYL_NATIVE_AUDIO_TEST=1 flutter test test/audio_native_test.dart
```

For real Linux output, use `python3 scripts/qa_linux_audio.py --help`. The harness builds a Flutter integration entry point, launches it in a private PulseAudio session, captures PCM on a monitor, and checks the expected tones. Its `--isolated-ci-bus` mode starts a loopback D-Bus **only for a debug QA build** when a runner cannot create user Unix sockets. The normal application connects only to the regular user session bus.

The verification set includes MP3, PCM WAV, FLAC, AAC ADTS, AAC-in-M4A, Ogg Vorbis, Opus, WMAv2, AIFF and ALAC-in-M4A. A fixture path includes spaces, Unicode and URI special characters. This is evidence for those container/codec combinations, not a claim about all encoders, DRM, audio drivers or OS versions.

Run Flutter tests and Android builds sequentially in the same checkout. Both can regenerate the plugin registrant; a parallel test run can temporarily add a test-only plugin to a release compilation. The generated registrant and local SDK settings are excluded from the source archive.

## Manual acceptance on a device

1. Import a physical audio file and a watched folder. Restart the app, confirm saved metadata and reopen the same file without selecting it again.
2. Play, pause, scrub, and skip; change volume/rate and rotate or resize during playback. The vinyl spins only while the engine plays. Queue, position and track should survive layout changes.
3. Verify favorites and a reordered playlist after restart. Add a new file to a granted folder, then rescan.
4. Android: verify a real document provider, notification/lock-screen controls, audio focus, wired or Bluetooth controls, and playback after backgrounding. Try a revoked grant and a corrupt file.
5. Windows: build on Windows, verify a real output device and press system media keys; confirm the SMTC panel and their behavior with the window inactive.
6. For Linux, compare normal hardware rendering and software rendering if you use a virtual display. For visual/headless QA, set `LIBGL_ALWAYS_SOFTWARE=1`; the runner can select Flutter's software compositor instead of driving OpenGL through a software GL implementation.
