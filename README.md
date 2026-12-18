# Vinyl Audio Player

An offline Flutter music player for Android, Linux and Windows. The interface pairs a pale, curved record-sleeve library with a silver turntable, hand-drawn vinyl grooves and a moving tonearm. Compact mode presents the library and turntable as separate views. The app starts with an empty library: use **Add music** to select files or a folder.

![Vinyl in a Linux test run, playing a generated audio file](docs/screenshots/linux-desktop.png)

[Compact layout screenshot](docs/screenshots/linux-compact.png) · Images use synthetic QA recordings and artwork.

## Everyday use

- Select a track to build a queue from the current view. Use the queue panel to jump to, add or remove a track. Shuffle and repeat operate on the native queue.
- Search by track, artist, album or genre; sort by title, artist, album or date. Use the collection panel for favorites, recently added tracks, history and playlists. Playlist order is independent of queue order.
- Select the settings menu for theme, type scale, motion, RPM, volume, playback speed, available equalizer bands and the sleep timer. RPM changes only the turntable animation.
- The last queue, track and position are saved locally; starting the app never deliberately autoplays. Imported files remain on the device. Removing an entry or folder does not delete the original music.
- The timeline uses a real signal envelope when it is obtainable, otherwise a standard seek control. It is not a live spectrum analyzer. No codec is guessed from the filename alone during playback.

## Run and build

Use Flutter **3.44.4** / Dart **3.12.2** and the checked-in `pubspec.lock`.

```sh
flutter pub get
flutter analyze
flutter test
```

| Target | Development | Release build |
| --- | --- | --- |
| Linux x86-64 | `flutter run -d linux` | `flutter build linux --release` |
| Android | `flutter run -d <device>` | `flutter build apk --release --target-platform android-arm64` |
| Windows x64 | `flutter run -d windows` | `flutter build windows --release` from Windows |

See [platform setup](docs/PLATFORM_SUPPORT.md) and [testing](docs/TESTING.md) before interpreting those build targets as verified. A production Android build is unsigned without a signing setup. For a **local preview only**, opt into the development key: `ORG_GRADLE_PROJECT_vinylPreview=true flutter build apk --release --target-platform android-arm64`. Do not use that key to publish.

Linux uses the system libmpv and a desktop file chooser through the XDG portal. Without a portal, select a local source via the command line (Linux and Windows):

```sh
./vinyl_audio_player --import "/path/to/song.flac" --folder "/path/to/album"
```

Use multiple `--import` or `--folder` arguments to add distinct sources. Typical desktop shortcuts: Space play/pause; left/right seek; Ctrl+left/right previous/next; Ctrl+O import; Ctrl+F search; Ctrl+Q queue; Ctrl+, settings. System button coverage varies by OS.

## Project guide

[Specification](docs/MASTER_DEVELOPMENT_SPEC.md) · [Architecture](docs/ARCHITECTURE.md) · [Roadmap](docs/DEVELOPMENT_ROADMAP.md) · [Status](docs/DEVELOPMENT_STATUS.md) · [Audio engine](docs/AUDIO_ENGINE.md) · [Release notes](docs/CHANGELOG.md)
