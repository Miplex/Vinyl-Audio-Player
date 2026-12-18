# Architecture

- `contracts.dart` defines local track identity, library persistence and the audio engine boundary. No contract imports Flutter, SQL or a platform backend.
- `application/` is responsible for state and use cases: filtering, playlist/queue semantics, settings, and replaying the saved transport state without starting playback.
- `data/` owns SQLite, import, metadata and link to the file/folder picker. Flutter's document picker or Android SAF decides which locations are accessible; there is no network library.
- `platform/audio/` bridges the domain contract to a native per-OS player and forwards real playback streams to BLoC. OS media controls dispatch to the same player queue.
- `presentation/` renders the adaptive library and turntable as two panes on desktop and separate views on narrow screens. The vinyl effect follows the actual transport.
- `main.dart` builds and owns adapters, Flutter navigation and app lifecycle. Platform support is not inferred solely from an available Dart package.
