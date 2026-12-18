import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinyl_audio_player/contracts.dart';
import 'package:vinyl_audio_player/platform/audio/audio_transport.dart';
import 'package:vinyl_audio_player/platform/audio/native_audio_engine.dart';
import 'package:vinyl_audio_player/platform/audio/desktop_mixer.dart';
import 'package:vinyl_audio_player/platform/audio/system_controls.dart';

/// Stateful boundary probe. No fabricated timings in the app: see also
/// audio_native_test.dart for decoder and transport tests with real sound.
class Probe extends AudioTransport {
  int initCalls = 0, opens = 0, disposals = 0, stops = 0;
  bool playing = false, broken = false;
  int index = 0;
  Duration position = Duration.zero;
  PlaybackPhase phase = PlaybackPhase.ready;
  RepeatMode mode = RepeatMode.off;
  List<Uri> queue = [];
  Completer<void>? barrier;
  void Function()? onPlay;
  double level = 1, rate = 1, band = 0;
  @override
  PlaybackFrame get snapshot => PlaybackFrame(
    phase: phase,
    index: index,
    position: position,
    playing: playing,
    duration: const Duration(minutes: 2),
    buffered: const Duration(seconds: 91),
  );
  @override
  List<double> get frequencies => const [120, 1000];
  @override
  Future<void> initialize() async {
    initCalls++;
  }

  @override
  Future<void> open(List<Uri> sources, int index, Duration position) async {
    opens++;
    playing = false;
    queue = sources;
    this.index = index;
    this.position = position;
    phase = PlaybackPhase.ready;
    changed?.call();
    await barrier?.future;
    if (broken) throw const AudioFailure('decoder refused this file');
  }

  @override
  Future<void> play() async {
    playing = true;
    onPlay?.call();
    changed?.call();
  }

  @override
  Future<void> pause() async {
    playing = false;
    changed?.call();
  }

  @override
  Future<void> seek(Duration position) async {
    this.position = position;
    changed?.call();
  }

  @override
  Future<void> stop() async {
    playing = false;
    stops++;
    changed?.call();
  }

  @override
  Future<void> repeat(RepeatMode mode) async {
    this.mode = mode;
  }

  @override
  Future<void> volume(double value) async {
    level = value;
  }

  @override
  Future<void> speed(double value) async {
    rate = value;
  }

  @override
  Future<void> gain(int band, double db) async {
    this.band = db;
  }

  @override
  Future<void> dispose() async {
    disposals++;
    await super.dispose();
  }
}

void main() {
  late Directory fixture;
  late List<Track> items;
  late Probe device;
  late NativeAudioEngine engine;
  setUp(() async {
    fixture = await Directory.systemTemp.createTemp('vinyl_probe_');
    items = [
      for (var i = 0; i < 4; i++)
        Track(
          id: 't$i',
          title: 'Song $i',
          uri: (await File(
            '${fixture.path}/$i.mp3',
          ).writeAsBytes([1])).uri.toString(),
        ),
    ];
    device = Probe();
    engine = NativeAudioEngine.withTransport(device);
  });
  tearDown(() async {
    await engine.dispose();
    await fixture.delete(recursive: true);
  });
  test('shuffle keeps current and maps all slots exactly once', () {
    for (final count in [1, 2, 64, 10000]) {
      final order = PlaybackOrder(count, count - 1, true, random: Random(42));
      expect(order.original.first, count - 1);
      expect(order.original.toSet(), hasLength(count));
      for (var i = 0; i < count; i++) {
        expect(order.original[order.native(i)], i);
        expect(order.step(order.step(i, 1), -1), i);
      }
    }
  });
  test(
    'rejects network, relative, newline paths; handles escaped local paths and SAF',
    () {
      for (final url in [
        'https://example.invalid/bad.mp3',
        'relative.mp3',
        'file://otherpc/share/a.mp3',
        'file:///tmp/music%0Aremote.mp3',
        'file:///tmp/hmm%00track.mp3',
        'content://provider/tree/%3A123',
      ]) {
        expect(() => localSource(url, allowContent: false), throwsA(anything));
      }
      const saf = 'content://provider/document/primary%3AFolder%2F%231.mp3';
      expect(localSource(saf, allowContent: true).toString(), saf);
      final local = File('${fixture.path}/á # 百.wav').uri;
      expect(localSource(local.toString(), allowContent: false), local);
    },
  );
  test(
    'load is paused, reports actual positions and settings; lifecycle is idempotent',
    () async {
      final phases = <PlaybackPhase>[];
      final listener = engine.frames.listen((f) => phases.add(f.phase));
      await Future.wait([engine.initialize(), engine.initialize()]);
      await engine.load(items, index: 2, position: const Duration(seconds: 5));
      expect(phases, [PlaybackPhase.loading, PlaybackPhase.ready]);
      expect(engine.current.index, 2);
      expect(engine.current.playing, false);
      expect(engine.current.position.inSeconds, 5);
      expect(engine.current.buffered.inSeconds, 91);
      expect(device.initCalls, 1);
      await engine.play();
      expect(engine.current.playing, true);
      await engine.pause();
      expect(engine.current.playing, false);
      await engine.resume();
      await engine.seek(const Duration(minutes: 3));
      expect(engine.current.position.inSeconds, 120);
      await engine.seek(const Duration(seconds: -1));
      expect(engine.current.position, Duration.zero);
      await engine.setPlaybackSpeed(1.25);
      await engine.setVolume(.38);
      expect(engine.current.speed, device.rate);
      expect(device.rate, 1.25);
      expect(engine.current.volume, device.level);
      expect(device.level, .38);
      await engine.stop();
      expect(engine.current.phase, PlaybackPhase.idle);
      expect(engine.current.index, isNull);
      await listener.cancel();
      await engine.dispose();
      await engine.dispose();
      expect(device.disposals, 1);
    },
  );
  test('queued stop supersedes unstarted load/play', () async {
    await Future.wait([engine.load(items), engine.play(), engine.stop()]);
    expect(device.opens, 0);
    expect(engine.current.phase, PlaybackPhase.idle);
    expect(device.playing, false);
  });
  test('a newer load wins over delayed setup, commands never race', () async {
    device.barrier = Completer<void>();
    final first = engine.load(items);
    await engine.frames.firstWhere((f) => f.phase == PlaybackPhase.loading);
    final requests = [
      first,
      engine.play(),
      engine.load(items, index: 2),
      engine.play(),
    ];
    device.barrier!.complete();
    await Future.wait(requests);
    expect(engine.current.index, 2);
    expect(engine.current.playing, true);
    expect(device.opens, 2);
  });
  test(
    'native automatic transitions map through shuffle and do not mutate input',
    () async {
      await engine.load(items, index: 2);
      await engine.play();
      await engine.setShuffle(true);
      expect(engine.current.index, 2);
      expect(engine.current.playing, isTrue);
      expect(device.queue[0].toString(), items[2].uri);
      device.index = 1;
      device.changed!();
      expect(items[engine.current.index!].uri, device.queue[1].toString());
      await engine.previous();
      expect(engine.current.index, 2);
      await engine.setShuffle(false);
      expect(device.queue.map((e) => e.toString()), items.map((e) => e.uri));
      await engine.seek(Duration.zero, index: 3);
      await engine.next();
      expect(engine.current.index, 0);
      await engine.previous();
      expect(engine.current.index, 3);
    },
  );
  test(
    'repeat is forwarded, EOF never advertises playing, replay starts at zero',
    () async {
      await engine.load(items, index: 1);
      await engine.play();
      for (final mode in RepeatMode.values) {
        await engine.setRepeat(mode);
        expect(device.mode, mode);
      }
      device.phase = PlaybackPhase.completed;
      device.changed!();
      expect(engine.current.playing, isFalse);
      expect(engine.current.position, engine.current.duration);
      await engine.play();
      expect(engine.current.position, Duration.zero);
      expect(engine.current.index, 1);
      expect(engine.current.playing, true);
    },
  );
  test(
    'missing and corrupted media errors are actionable and recoverable',
    () async {
      await File.fromUri(Uri.parse(items[1].uri)).delete();
      await engine.load(items, index: 1);
      expect(engine.current.phase, PlaybackPhase.error);
      expect(engine.current.error, contains('not found'));
      expect(device.opens, 0);
      device.broken = true;
      await engine.next();
      expect(engine.current.index, 2);
      expect(engine.current.phase, PlaybackPhase.error);
      expect(engine.current.error, contains('codec'));
      device.broken = false;
      await engine.next();
      expect(engine.current.index, 3);
      expect(engine.current.phase, PlaybackPhase.ready);
      expect(engine.current.error, isNull);
    },
  );
  test(
    'asynchronous device errors stop stale audio without leaking a file path',
    () async {
      await engine.load(items);
      await engine.play();
      final error = engine.frames.firstWhere(
        (s) => s.phase == PlaybackPhase.error,
      );
      device.failed!('Audio device error: /private/sensitive.mp3');
      expect(
        (await error).error,
        'Audio output unavailable. Check the sound device and try again.',
      );
      await engine.pause();
      expect(device.stops, 1);
      expect(engine.current.phase, PlaybackPhase.error);
    },
  );
  test('EQ writes are bounded and bad settings do not stop playback', () async {
    await engine.load(items);
    await engine.play();
    expect(await engine.equalizerFrequencies(), [120, 1000]);
    await engine.setEqualizerBand(1, -2);
    expect(device.band, -2);
    await engine.setEqualizerBand(0, 90);
    expect(device.band, 10);
    await expectLater(engine.setEqualizerBand(7, 1), throwsArgumentError);
    expect(engine.current.playing, true);
    await engine.pause();
    expect(device.playing, false);
  });
  test(
    'media controls route play, seek and queue index on a capped page',
    () async {
      final handler = SystemControls(engine);
      final songs = List<Track>.generate(
        1000,
        (i) => Track(id: 'id$i', uri: items[0].uri, title: 'Song $i'),
      );
      await engine.load(songs, index: 49);
      handler.publish(songs, engine.current, RepeatMode.off, false);
      expect(handler.mediaItem.value!.title, 'Song 49');
      expect(handler.queue.value.length, 24);
      expect(handler.playbackState.value.queueIndex, 1);
      await handler.play();
      expect(engine.current.playing, true);
      await handler.seek(const Duration(seconds: 4));
      expect(engine.current.position.inSeconds, 4);
      await handler.skipToQueueItem(2);
      expect(engine.current.index, 50);
      await handler.pause();
      expect(engine.current.playing, false);
      await handler.detach();
    },
  );

  test(
    'desktop overlap holds equal power, pauses both, reuses decks and disables cleanly',
    () async {
      final decks = <Probe>[];
      final mixer = DesktopMixer(
        create: () {
          final deck = Probe();
          decks.add(deck);
          return deck;
        },
      );
      engine = NativeAudioEngine.withTransport(mixer);
      await engine.initialize();
      await engine.load(items);
      expect(decks, hasLength(1));
      expect(decks.first.queue, hasLength(4));
      await engine.setCrossfade(const Duration(seconds: 4));
      await engine.play();
      expect(decks, hasLength(2));
      expect(decks.first.queue, hasLength(1));
      decks.first.position = const Duration(seconds: 118);
      decks.first.changed!();
      // Setting volume is also a barrier for the scheduled transition.
      await engine.setVolume(.8);
      expect(decks.last.playing, true);
      expect(decks.last.queue.single.toString(), items[1].uri);
      expect(pow(decks.first.level / .8, 3), closeTo(sqrt(.5), 1e-5));
      expect(pow(decks.last.level / .8, 3), closeTo(sqrt(.5), 1e-5));
      await engine.pause();
      expect(decks.every((d) => !d.playing), true);
      await engine.resume();
      expect(decks.every((d) => d.playing), true);
      decks.last.position = const Duration(seconds: 2);
      decks.first.phase = PlaybackPhase.completed;
      decks.first.playing = false;
      decks.first.changed!();
      await engine.setVolume(.9);
      expect(engine.current.index, 1);
      expect(engine.current.position.inSeconds, 2);
      expect(decks.last.level, .9);
      expect(decks.first.playing, false);
      await engine.setCrossfade(Duration.zero);
      expect(decks, hasLength(2));
      expect(decks.first.disposals, 1);
      expect(decks.last.queue, hasLength(4));
      expect(engine.current.index, 1);
      expect(engine.current.position.inSeconds, 2);
      expect(engine.current.playing, true);
    },
  );
  test('EOF while opening the second deck cannot strand a crossfade', () async {
    final decks = <Probe>[];
    final mixer = DesktopMixer(
      create: () {
        final deck = Probe();
        decks.add(deck);
        return deck;
      },
    );
    engine = NativeAudioEngine.withTransport(mixer);
    await engine.initialize();
    await engine.setCrossfade(const Duration(seconds: 2));
    await engine.load(items);
    await engine.play();
    decks.last.onPlay = () {
      decks.first.phase = PlaybackPhase.completed;
      decks.first.playing = false;
      decks.first.changed!();
    };
    decks.first.position = const Duration(seconds: 119);
    decks.first.changed!();
    await engine.setVolume(.5);
    await engine.setVolume(.6);
    expect(engine.current.index, 1);
    expect(engine.current.playing, true);
    expect(decks.last.level, .6);
    expect(decks.first.stops, 1);
  });

  test(
    'repeat-one avoids overlapping identical tracks and seeking cancels a transition',
    () async {
      final decks = <Probe>[];
      final mixer = DesktopMixer(
        create: () {
          final deck = Probe();
          decks.add(deck);
          return deck;
        },
      );
      engine = NativeAudioEngine.withTransport(mixer);
      await engine.initialize();
      await engine.setCrossfade(const Duration(seconds: 2));
      await engine.setRepeat(RepeatMode.one);
      await engine.load(items);
      await engine.play();
      decks.first.position = const Duration(seconds: 119);
      decks.first.changed!();
      await engine.setVolume(.75);
      expect(decks.last.opens, 0);
      expect(decks.first.mode, RepeatMode.one);
      await engine.setRepeat(RepeatMode.off);
      decks.first.changed!();
      await engine.setVolume(.75);
      expect(decks.last.playing, true);
      await engine.seek(const Duration(seconds: 30));
      expect(decks.first.level, .75);
      expect(decks.last.playing, false);
      expect(engine.current.position.inSeconds, 30);
    },
  );
}
