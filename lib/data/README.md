# Local catalog and media analysis

`DriftLibraryRepository.open()` uses the platform application-support directory.
It stores **references to music**, a private SQLite catalog (`vinyl.sqlite`)
and a directory of small JPEGs (`vinyl-covers/`). Deleting a track never
deletes the original audio. The database includes file paths, metadata,
play history and preferences. It is local and unencrypted. Moving it to
another machine will not transfer files or grant Android permissions.

## Indexing and removal

- Linux and Windows use absolute file URIs. Initial scans recursively walk
  selected folders, skip symlinks, and hash each matching file once per
  new or changed source. SHA-256 identifies byte-identical copies, not two
  different encodings of the same song. Reading all bytes can take time on
  slow disks. Rescans compare URI, size and modification time first; changes
  preserving both size and timestamp may not be noticed.
- Android uses persistable, read-only Storage Access Framework grants and
  content URIs. Provider authority plus document ID identifies a track even
  when selected through both a directory and the individual file picker.
  Two copies with different document IDs can remain distinct. Grant limits
  depend on Android and the provider. Prefer a folder for a large collection.
  Missing or revoked sources may require selecting the folder again.
- Multiple locations can refer to one track. Explicit imports take precedence
  over folder references. Removing a folder only drops its references and
  unlists now-unreferenced tracks. A deliberately removed track is excluded
  from automatic discovery in those folders. To add it again, explicitly
  import the file. Temporarily missing files are not purged by a scan.
- The desktop tag reader and full-file digests run in a worker isolate.
  A job takes up to 24 entries or closes after reaching 32 MiB of declared
  input, whichever comes first. This is a batching threshold, **not** a file
  size limit. Android reads metadata on a native executor. The catalog
  commits a batch at a time; an interrupted import can leave completed
  batches in place. Reimporting reuses those records.
- The play log retains the last 1,000 events. History shows each distinct
  track once, newest first. Deleting the last location removes that track
  from playlists, favourites and history using foreign keys. Saved queue IDs
  that no longer exist are ignored when the application starts.

## Schema and format boundaries

`catalog.dart` owns the initial Drift migration (schema version 1).
`tracks`, `roots`, `locations` and `exclusions` record provenance. The empty
root represents explicit imports. `playlists` and `members` enforce one
position per entry and one instance of each track per playlist. Renaming
and replacing the ordered members form a single transaction. `favorites`
and `plays` refer to the same stable track IDs. `prefs` stores JSON per key,
so saving playback state does not replace visual preferences.

The [desktop tag library](https://pub.dev/packages/audio_metadata_reader)
handles common tags. Additional read-only probes cover basic ASF/WMA headers,
constant-sample-rate raw ADTS AAC frame timing and common ALAC sample
descriptions. They do not handle every layout. FLAC, Ogg, Opus and M4A
container rates are averages from file size and measured duration when
available. Missing tags fall back to the filename. A successful import
does not guarantee that a decoder can play the file.

JPEG, PNG and WebP cover inputs are limited at the thumbnail step to 8 MiB,
16 million pixels and 8,192 pixels on either edge. The desktop thumbnail
is at most 320 pixels on its long edge. Android first reduces embedded
pictures to at most 256 pixels and 64 KiB. Corrupt or unsupported artwork
falls back to the UI's default label.

## Waveform

Desktop WAV indexing samples up to 384 frames in each of up to 96 time
bins for supported PCM or float32 data. Other desktop tracks can use an
optional local `ffmpeg` binary on PATH when selected for playback. The
decoder runs without a shell, with a format selected by extension and the
local-file input protocol. It rectifies decoded mono audio before
downsampling and normalizes the measured peaks for display. Analysis stops
after 8 seconds, on supersession, or if the decoded envelope exceeds 30
minutes. This optional path skips files larger than 256 MiB and remote
URIs. It never supplies audio to the player. The seek control remains
available without a waveform. Android has its own native decoder.

## Reproduce the checks

From the project root:

```sh
flutter pub get
flutter test --no-pub test/library_test.dart
# Optional Linux extension. Use a new, nonexistent fixture folder.
python3 scripts/qa_linux_audio.py --fixtures-only /tmp/vinyl-test-fixtures
VINYL_FIXTURES=/tmp/vinyl-test-fixtures VINYL_LIBRARY_STRESS=1 \
  flutter test --no-pub test/library_test.dart -r expanded
```

The optional tests need FFmpeg and ffprobe. They cover ten encoded fixtures,
a malformed MP3, waveform cancellation and a 1,000-file synthetic import.
The SAF test uses a mock channel with real SQLite and thumbnail processing.
It does not certify Android device permissions or a real document provider.
