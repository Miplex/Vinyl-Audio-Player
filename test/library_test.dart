import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:vinyl_audio_player/contracts.dart';
import 'package:vinyl_audio_player/data/drift_library_repository.dart';
import 'package:vinyl_audio_player/data/desktop_envelope.dart';
import 'package:vinyl_audio_player/data/wav_envelope.dart';

/// PCM16 mono: 0.25s silence followed by 0.25s of a genuine sine.
File _wav(String path, {int hz = 300, bool silence = false}) {
  final bytes = ByteData(8044);
  void label(int pos, String s) =>
      bytes.buffer.asUint8List().setAll(pos, s.codeUnits);
  void u32(int pos, int n) => bytes.setUint32(pos, n, Endian.little);
  void u16(int pos, int n) => bytes.setUint16(pos, n, Endian.little);
  label(0, 'RIFF');
  u32(4, 8036);
  label(8, 'WAVEfmt ');
  u32(16, 16);
  u16(20, 1);
  u16(22, 1);
  u32(24, 8000);
  u32(28, 16000);
  u16(32, 2);
  u16(34, 16);
  label(36, 'data');
  u32(40, 8000);
  if (!silence) {
    for (var i = 2000; i < 4000; i++) {
      bytes.setInt16(
        44 + i * 2,
        (sin(i * 2 * pi * hz / 8000) * 21000).round(),
        Endian.little,
      );
    }
  }
  return File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes.buffer.asUint8List());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp, data, files;
  late DriftLibraryRepository repo;
  setUp(() async {
    temp = Directory.systemTemp.createTempSync('vinyl-storage-');
    files = Directory(p.join(temp.path, 'media'))..createSync();
    data = Directory(p.join(temp.path, 'data'));
    repo = await DriftLibraryRepository.openAt(data);
  });
  tearDown(() async {
    await repo.close();
    temp.deleteSync(recursive: true);
  });

  test(
    'actual WAV energy, not decorative peaks; untagged filename fallback',
    () async {
      final a = _wav(p.join(files.path, 'Винил #1 & 50%.WAV'));
      final b = _wav(p.join(files.path, 'empty.wav'), silence: true);
      final report = await repo.importPaths([a.path, b.path]);
      expect(report.added, 2);
      final track = (await repo.read()).tracks.first;
      expect(track.title, 'Винил #1 & 50%');
      expect(Uri.parse(track.uri).toFilePath(), a.path);
      expect(track.duration.inMilliseconds, 500);
      expect(track.sampleRate, 8000);
      expect(track.bitrate, 128000);
      expect(track.artist, isEmpty);
      expect(track.artworkPath, isNull);
      expect(track.waveform, takesRealSamples);
      expect(wavEnvelope(b), everyElement(0.0));
    },
  );

  test(
    'scan recursively, skip links, deduplicate byte copies, detect new files',
    () async {
      final first = _wav(p.join(files.path, 'a.wav'));
      final next = Directory(p.join(files.path, 'b'))..createSync();
      first.copySync(p.join(next.path, 'copy.wav'));
      File(p.join(files.path, 'notes.txt')).writeAsStringSync('Not music');
      if (!Platform.isWindows) {
        Link(p.join(next.path, 'do-not-follow')).createSync(files.path);
      }
      final initial = await repo.addDirectory(files.path);
      expect(initial.added, 1);
      expect(initial.duplicates, 1);
      expect(initial.errors, 0);
      final latest = _wav(p.join(next.path, 'new.wav'), hz: 701);
      expect((await repo.scanFolders()).added, 1);
      expect((await repo.scanFolders()).duplicates, 3);
      final library = await repo.read();
      expect(library.tracks, hasLength(2));
      expect(library.folders, hasLength(1));
      await repo.removeTrack(
        library.tracks.singleWhere((t) => t.title == 'new').id,
      );
      await repo.scanFolders();
      expect(
        (await repo.read()).tracks,
        hasLength(1),
        reason: 'No auto-resurrection',
      );
      expect(latest.existsSync(), isTrue);
      await repo.importPaths([latest.path]);
      expect((await repo.read()).tracks, hasLength(2));
    },
  );

  test(
    'manual and nested-folder provenance; never delete original files',
    () async {
      final a = _wav(p.join(files.path, 'a.wav'));
      final b = _wav(p.join(files.path, 'albums', 'b.wav'), hz: 501);
      await repo.addDirectory(files.path);
      await repo.addDirectory(b.parent.path);
      await repo.importPaths([a.path]);
      var library = await repo.read();
      expect(library.tracks, hasLength(2));
      expect(library.folders, hasLength(2));
      await repo.removeFolder(library.folders.first.id);
      library = await repo.read();
      expect(library.tracks, hasLength(2));
      await repo.removeFolder(library.folders.single.id);
      expect((await repo.read()).tracks.single.title, 'a');
      expect(b.existsSync(), isTrue);
    },
  );

  test(
    'Drift restart preserves playlist order, favourites, history, queue and settings',
    () async {
      final a = _wav(p.join(files.path, 'a.wav'));
      final b = _wav(p.join(files.path, 'b.wav'), hz: 775);
      await repo.importPaths([a.path, b.path]);
      final tracks = (await repo.read()).tracks;
      final one = tracks.first.id, two = tracks.last.id;
      await repo.recordPlayed(one);
      await repo.recordPlayed(two);
      await repo.recordPlayed(one);
      await repo.setFavorite(two, true);
      await repo.savePlaylist(
        Playlist(id: 'map', name: "Day's break", trackIds: [one, two]),
      );
      await repo.savePlaylist(
        Playlist(id: 'map', name: '  New order ', trackIds: [two, one]),
      );
      await repo.savePreferences({
        'queue': [two, one],
        'currentId': one,
        'ms': 110,
      });
      await repo.savePreferences({'theme': 'dark', 'fontScale': 1.2});
      await repo.close();
      repo = await DriftLibraryRepository.openAt(data);
      var restored = await repo.read();
      expect(restored.history, [one, two]);
      expect(restored.favorites, {two});
      expect(restored.playlists.single.name, 'New order');
      expect(restored.playlists.single.trackIds, [two, one]);
      expect(restored.preferences, {
        'queue': [two, one],
        'currentId': one,
        'ms': 110,
        'theme': 'dark',
        'fontScale': 1.2,
      });
      await repo.removeTrack(two);
      restored = await repo.read();
      expect(restored.favorites, isEmpty);
      expect(restored.history, [one]);
      expect(restored.playlists.single.trackIds, [one]);
      await repo.deletePlaylist('map');
      expect((await repo.read()).playlists, isEmpty);
    },
  );

  test(
    'failed playlist replacement rolls back both name and members',
    () async {
      final a = _wav(p.join(files.path, 'a.wav'));
      await repo.importPaths([a.path]);
      final id = (await repo.read()).tracks.single.id;
      await repo.savePlaylist(
        Playlist(id: 'p', name: "'); DROP TABLE tracks; --", trackIds: [id]),
      );
      await expectLater(
        repo.savePlaylist(
          const Playlist(id: 'p', name: 'broken', trackIds: ['missing']),
        ),
        throwsA(anything),
      );
      final recovered = await repo.read();
      expect(recovered.tracks, hasLength(1));
      expect(recovered.playlists.single.name, contains('DROP TABLE'));
      expect(recovered.playlists.single.trackIds, [id]);
    },
  );

  test('in-place edits retain library ID and favourites', () async {
    final a = _wav(p.join(files.path, 'a.wav'));
    await repo.addDirectory(files.path);
    final id = (await repo.read()).tracks.single.id;
    await repo.setFavorite(id, true);
    _wav(a.path, silence: true);
    a.setLastModifiedSync(DateTime.now().add(const Duration(seconds: 3)));
    await repo.scanFolders();
    final updated = await repo.read();
    expect(updated.tracks.single.id, id);
    expect(updated.tracks.single.waveform, everyElement(0.0));
    expect(updated.favorites, contains(id));
  });

  test(
    'concurrent imports coalesce; offline folder and missing path do not erase data',
    () async {
      final a = _wav(p.join(files.path, 'a.wav'));
      await Future.wait([
        repo.addDirectory(files.path),
        repo.importPaths([a.path]),
      ]);
      expect((await repo.read()).tracks, hasLength(1));
      files.renameSync(p.join(temp.path, 'unmounted'));
      expect((await repo.scanFolders()).errors, 1);
      expect((await repo.importPaths([a.path])).errors, 1);
      expect((await repo.read()).tracks, hasLength(1));
    },
  );

  test(
    'SAF bridge contract: tree/manual dedupe, bounded thumbnail, revoke on removal',
    () async {
      await repo.close();
      repo = await DriftLibraryRepository.openAt(
        data,
        useDocumentProvider: true,
      );
      const channel = MethodChannel('app.vinylaudio/library');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const root = 'content://provider/tree/primary%3AMusic';
      const explicit = 'content://provider/document/123';
      final revoked = <String>[];
      final artwork = img.encodePng(img.Image(width: 380, height: 490));
      var readCount = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments as Map?;
        switch (call.method) {
          case 'pickFolder':
            return root;
          case 'scanFolder':
          case 'pickFiles':
            final uri = call.method == 'scanFolder'
                ? '$root/document/123'
                : explicit;
            return [
              {
                'uri': uri,
                'identity': 'provider/123',
                'size': 10,
                'modified': 123,
                'name': 'name.mp3',
              },
            ];
          case 'metadata':
            readCount++;
            return {
              'title': 'Recorded',
              'artist': 'Studio',
              'album': 'Album',
              'year': 2025,
              'genre': 'Test',
              'duration': 76000,
              'sampleRate': 44100,
              'bitrate': 320000,
              'art': artwork,
            };
          case 'forgetFolder':
          case 'forgetFile':
            revoked.add(args!['uri'] as String);
            return null;
          default:
            throw StateError(call.method);
        }
      });
      await repo.addFolder();
      await repo.scanFolders();
      expect(readCount, 1, reason: 'No repeated decoding on unchanged rescan');
      await repo.importFiles();
      var snapshot = await repo.read();
      final track = snapshot.tracks.single;
      expect(track.title, 'Recorded');
      expect(track.year, 2025);
      expect(track.genre, 'Test');
      expect(track.duration.inSeconds, 76);
      expect(track.uri, explicit);
      final thumb = File(track.artworkPath!);
      expect(img.decodeJpg(thumb.readAsBytesSync())!.height, 320);
      await repo.removeFolder(root);
      snapshot = await repo.read();
      expect(snapshot.folders, isEmpty);
      expect(snapshot.tracks.single.uri, explicit);
      expect(thumb.existsSync(), isTrue);
      await repo.removeTrack(track.id);
      expect(thumb.existsSync(), isFalse);
      expect(revoked, [root, explicit]);
    },
  );

  test(
    'desktop waveform rejects non-local URIs and never fabricates a missing signal',
    () async {
      expect(
        await desktopEnvelope('https://invalid.example/track.mp3'),
        isEmpty,
      );
      expect(
        await desktopEnvelope('file://invalid.example/track.mp3'),
        isEmpty,
      );
      expect(
        await desktopEnvelope(
          File(p.join(files.path, 'absent.mp3')).uri.toString(),
        ),
        isEmpty,
      );
      if (Platform.isLinux || Platform.isWindows) {
        final sample = _wav(p.join(files.path, 'mono.wav'));
        expect(await desktopEnvelope(sample.uri.toString()), takesRealSamples);
      }
    },
  );

  if (Platform.environment['VINYL_LIBRARY_STRESS'] == '1') {
    test(
      '1000 generated WAVs: initial import, cached rescan, scheduler liveness',
      () async {
        final bytes = _wav(p.join(files.path, '0.wav')).readAsBytesSync();
        final contents = ByteData.sublistView(bytes);
        for (var i = 1; i < 1000; i++) {
          contents.setUint16(44, i, Endian.little);
          File(p.join(files.path, '$i.wav')).writeAsBytesSync(bytes);
        }
        var ticks = 0, maxTick = 0, last = 0;
        final sw = Stopwatch()..start();
        final heartbeat = Timer.periodic(const Duration(milliseconds: 10), (_) {
          ticks++;
          maxTick = max(maxTick, sw.elapsedMilliseconds - last);
          last = sw.elapsedMilliseconds;
        });
        try {
          final initial = await repo.addDirectory(files.path);
          final indexMs = sw.elapsedMilliseconds;
          final snapshot = await repo.read();
          final readMs = sw.elapsedMilliseconds - indexMs;
          final rescan = await repo.scanFolders();
          final rescanMs = sw.elapsedMilliseconds - readMs - indexMs;
          expect(initial.added, 1000);
          expect(rescan.duplicates, 1000);
          expect(snapshot.tracks.map((e) => e.id).toSet(), hasLength(1000));
          expect(ticks, greaterThan(0));
          debugPrint(
            '1000 files, 8044000 bytes: initial ${indexMs}ms, snapshot ${readMs}ms, rescan ${rescanMs}ms. 10ms timer ticked $ticks times, max interval ${maxTick}ms.',
          );
        } finally {
          heartbeat.cancel();
        }
      },
    );
  }

  final fixturePath = Platform.environment['VINYL_FIXTURES'];
  if (fixturePath != null) {
    test(
      'external ffmpeg: actual envelope per container, corrupt input, cancellation',
      () async {
        final manifest =
            jsonDecode(
                  await File(
                    p.join(fixturePath, 'manifest.json'),
                  ).readAsString(),
                )
                as List;
        String uri(String name) =>
            File(p.join(fixturePath, name)).uri.toString();
        final first = desktopEnvelope(uri(manifest.first['file']));
        final second = desktopEnvelope(uri(manifest[2]['file']));
        expect(await first, isEmpty);
        expect(await second, hasLength(96));
        expect(await desktopEnvelope(uri('corrupt.mp3')), isEmpty);
        for (final row in manifest) {
          final data = await desktopEnvelope(uri(row['file']));
          expect(data, hasLength(96), reason: row['file']);
          expect(data.reduce(max), equals(1));
          expect(data, everyElement(inInclusiveRange(0.0, 1.0)));
        }
      },
    );
    test(
      'external ffmpeg: all requested containers plus malformed MP3',
      () async {
        final result = await repo.addDirectory(fixturePath);
        final tracks = (await repo.read()).tracks;
        expect(result.added, 11);
        final manifest =
            jsonDecode(
                  await File(
                    p.join(fixturePath, 'manifest.json'),
                  ).readAsString(),
                )
                as List;
        for (final row in manifest) {
          final t = tracks.singleWhere(
            (t) => p.basename(Uri.parse(t.uri).toFilePath()) == row['file'],
          );
          expect(t.sampleRate, 48000, reason: row['file']);
          expect(t.bitrate, greaterThan(5000), reason: row['file']);
          expect(
            t.duration.inMilliseconds,
            inInclusiveRange(5700, 6300),
            reason: row['file'],
          );
          if (!['pcm_s16le', 'pcm_s16be'].contains(row['codec']) &&
              row['file'] != '04.aac') {
            expect(t.genre, 'Test', reason: row['file']);
            expect(t.album, 'Signal paths', reason: row['file']);
            expect(t.year, 2026, reason: row['file']);
            expect(t.title, 'Probe ${row['hz']} Hz');
            expect(t.artist, 'Vinyl QA');
            expect(t.sampleRate, 48000);
          }
          if (row['codec'] == 'pcm_s16le') {
            expect(t.title, '02');
            expect(t.duration.inSeconds, 6);
            expect(t.waveform, hasLength(96));
          }
        }
        expect(tracks.singleWhere((t) => t.title == 'corrupt').artist, isEmpty);
      },
    );
  }
}

final takesRealSamples = predicate<List<double>>(
  (wave) =>
      wave.length == 96 &&
      wave.take(48).every((v) => v == 0) &&
      wave.skip(48).every((v) => v > .8 && v <= 1),
  '96 sampled bins: silence then tone',
);
