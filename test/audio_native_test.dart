// Real local codecs; run with VINYL_NATIVE_AUDIO_TEST=1, ffmpeg and libmpv.
// The null sink checks transport and decoding, NOT volume at a physical speaker.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinyl_audio_player/contracts.dart';
import 'package:vinyl_audio_player/platform/audio/desktop_transport.dart';
import 'package:vinyl_audio_player/platform/audio/desktop_mixer.dart';
import 'package:vinyl_audio_player/platform/audio/native_audio_engine.dart';

Future<List<Track>> _fixtures(Directory dir) async {
  final tracks = <Track>[];
  for (final entry in {
    'sound.mp3': 'libmp3lame',
    'sound.flac': 'flac',
    'sound.wav': 'pcm_s16le',
    'sound.aac': 'aac',
    'sound.m4a': 'aac',
    'sound.ogg': 'libvorbis',
    'sound.opus': 'libopus',
    'sound.wma': 'wmav2',
    'sound.aiff': 'pcm_s16be',
    'apple.m4a': 'alac',
  }.entries) {
    final file = File('${dir.path}/音 # ${entry.key}');
    final result = await Process.run('ffmpeg', [
      '-nostdin',
      '-hide_banner',
      '-loglevel',
      'error',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=${440 + tracks.length * 10}:duration=3',
      '-c:a',
      entry.value,
      file.path,
    ]);
    if (result.exitCode != 0) throw StateError('ffmpeg: ${result.stderr}');
    tracks.add(
      Track(id: entry.key, uri: file.uri.toString(), title: entry.key),
    );
  }
  return tracks;
}

Future<void> _until(
  NativeAudioEngine engine,
  bool Function(PlaybackFrame) test,
) async {
  final timer = Stopwatch()..start();
  while (!test(engine.current)) {
    if (timer.elapsed > const Duration(seconds: 10) ||
        engine.current.phase == PlaybackPhase.error) {
      final f = engine.current;
      fail(
        'index=${f.index}, phase=${f.phase}, playing=${f.playing}, position=${f.position}, error=${f.error}',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  testWidgets(
    'libmpv actual 10 formats, native queue, repeat, EQ, seek and recovery',
    (tester) async {
      await tester.runAsync(() async {
        final fixture = await Directory.systemTemp.createTemp('vinyl_native_');
        final engine = NativeAudioEngine.withTransport(
          DesktopMixer(create: () => DesktopTransport(testAudioDriver: 'null')),
        );
        try {
          final tracks = await _fixtures(fixture);
          await engine.initialize();
          expect(engine.current.error, isNull);
          for (final t in tracks) {
            await engine.load([t]);
            expect(
              engine.current.phase,
              PlaybackPhase.ready,
              reason: '${t.title}: ${engine.current.error}',
            );
            expect(
              engine.current.duration.inMilliseconds,
              inInclusiveRange(2700, 3400),
              reason: t.title,
            );
            await engine.play();
            await _until(
              engine,
              (f) => f.position.inMilliseconds > 80 && f.playing,
            );
            await engine.pause();
            expect(engine.current.playing, isFalse);
          }
          await engine.load(
            tracks,
            index: 1,
            position: const Duration(milliseconds: 1200),
          );
          // A restored shuffled queue must not discard an asynchronous seek.
          await engine.setShuffle(true);
          await engine.setShuffle(false);
          await _until(
            engine,
            (f) => (f.position.inMilliseconds - 1200).abs() < 90,
          );
          expect(engine.current.playing, isFalse);
          await engine.play();
          await _until(
            engine,
            (f) => f.position.inMilliseconds > 1300 && f.playing,
          );
          await engine.setVolume(.4);
          await engine.setPlaybackSpeed(1.5);
          await engine.setEqualizerBand(0, 2);
          await engine.setEqualizerBand(2, -3);
          expect(engine.current.phase, PlaybackPhase.ready);
          await engine.seek(const Duration(milliseconds: 2220));
          await _until(
            engine,
            (f) =>
                f.index == 2 && f.playing && f.position.inMilliseconds < 1000,
          );
          await engine.setRepeat(RepeatMode.one);
          await engine.seek(const Duration(milliseconds: 2300));
          await _until(engine, (f) => f.position.inMilliseconds >= 2000);
          await _until(
            engine,
            (f) => f.position.inMilliseconds < 1300 && f.playing,
          );
          expect(engine.current.index, 2);
          await engine.setRepeat(RepeatMode.all);
          await engine.seek(const Duration(milliseconds: 2100), index: 9);
          await _until(engine, (f) => f.index == 0 && f.playing);
          await engine.setRepeat(RepeatMode.off);
          await engine.seek(const Duration(milliseconds: 2100), index: 9);
          await _until(
            engine,
            (f) => f.phase == PlaybackPhase.completed && !f.playing,
          );
          await engine.play();
          await _until(
            engine,
            (f) =>
                f.index == 9 && f.playing && f.position.inMilliseconds < 2000,
          );
          await engine.setShuffle(true);
          expect(engine.current.index, 9);
          await engine.next();
          expect(engine.current.index, isNot(9));
          await engine.previous();
          expect(engine.current.index, 9);
          await engine.setShuffle(false);
          await engine.setPlaybackSpeed(1);
          await engine.load(tracks.take(3).toList());
          await engine.setCrossfade(const Duration(milliseconds: 1500));
          await engine.play();
          await _until(
            engine,
            (f) => f.position.inMilliseconds >= 1850 && f.index == 0,
          );
          await engine.pause();
          expect(engine.current.playing, false);
          await Future<void>.delayed(const Duration(milliseconds: 250));
          await engine.resume();
          await _until(engine, (f) => f.index == 1 && f.playing);
          expect(engine.current.position.inMilliseconds, greaterThan(250));
          await engine.seek(const Duration(milliseconds: 2100));
          await _until(engine, (f) => f.index == 2 && f.playing);
          await engine.setCrossfade(Duration.zero);
          expect(engine.current.playing, true);
          expect(engine.current.index, 2);
          final bad = File('${fixture.path}/damaged.mp3');
          await bad.writeAsString('not audio');
          await engine.load([
            Track(id: 'bad', uri: bad.uri.toString(), title: 'bad'),
          ]);
          expect(engine.current.phase, PlaybackPhase.error);
          // A local playlist renamed to .mp3 must not resolve indirect paths.
          final indirect = File('${fixture.path}/disguised.mp3');
          final music = File.fromUri(Uri.parse(tracks.first.uri));
          await indirect.writeAsString('#EXTM3U\n${music.path}\n');
          await engine.load([
            Track(
              id: 'indirect',
              uri: indirect.uri.toString(),
              title: 'playlist',
            ),
          ]);
          expect(engine.current.phase, PlaybackPhase.error);
          await engine.load(tracks);
          await engine.play();
          await _until(
            engine,
            (f) => f.playing && f.position.inMilliseconds > 100,
          );
          await engine.stop();
          expect(engine.current.phase, PlaybackPhase.idle);
        } finally {
          await engine.dispose();
          await fixture.delete(recursive: true);
        }
      });
    },
    skip:
        Platform.environment['VINYL_NATIVE_AUDIO_TEST'] != '1' ||
        !Platform.isLinux,
  );
}
