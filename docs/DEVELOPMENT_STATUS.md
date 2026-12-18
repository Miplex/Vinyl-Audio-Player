# Development status

| Phase | Outcome |
| --- | --- |
| 0 — Audit | No existing Vinyl checkout found. Selected Flutter 3.44.4/Dart 3.12.2, Android Media3 and direct desktop libmpv. |
| 1 — Foundation | Independent Flutter project, modular app, navigation, BLoC, Freezed, Drift schema v1. |
| 2 — UI | Original curved sleeve library, custom record, tonearm and controls; compact, split and landscape layouts. |
| 3 — Audio | Local native playback, real state, errors, device controls, EQ on supported transports. |
| 4 — Library | File/folder import with periodic rescans, persistent SAF references on Android, dedupe, tags and bounded thumbnails. |
| 5 — Collections | Favorites, history, persistent playlists and queue, speed, sleep timer, repeat/shuffle, optional desktop crossfade. |
| 6 — System integration | Android MediaSession/foreground audio and SAF configured; Linux MPRIS; Windows SMTC runner. Distinguish build coverage from physical confirmation. |
| 7 — Stabilization | SQLite, BLoC, rendering, audio codecs and real Linux output tested. See the release report and platform notes for exact build/device coverage. |

Known constraints: Windows is not testable on a Linux build host. Android hardware and OEM-specific services need on-device checks. Gapless transitions are native capabilities, not sample-accurate guarantees. Crossfade is desktop-only. Scanning preserves unavailable entries; it does not delete originals. No streaming, server, DRM or online catalog.
