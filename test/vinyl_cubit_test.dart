import 'dart:async';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:vinyl_audio_player/application/vinyl_cubit.dart';
import 'package:vinyl_audio_player/contracts.dart';
import 'support/fakes.dart';

const a = Track(
  id: 'a',
  uri: 'file:///a.wav',
  title: 'Alpha',
  artist: 'Zed',
  genre: 'Jazz',
  duration: Duration(seconds: 20),
  addedAt: 1,
);
const b = Track(
  id: 'b',
  uri: 'file:///b.wav',
  title: 'Beta',
  artist: 'Abel',
  genre: 'Folk',
  duration: Duration(seconds: 20),
  addedAt: 2,
);
const c = Track(
  id: 'c',
  uri: 'file:///c.wav',
  title: 'Coda',
  artist: 'Arnon',
  genre: 'Jazz',
  duration: Duration(seconds: 20),
  addedAt: 3,
);

void main() {
  late MemoryLibrary storage;
  late MemoryEngine engine;
  late VinylCubit cubit;
  setUp(() async {
    storage = MemoryLibrary(tracks: [b, a, c]);
    engine = MemoryEngine();
    cubit = VinylCubit(storage, engine);
    await cubit.initialize();
  });
  tearDown(() async {
    if (!cubit.isClosed) await cubit.close();
  });

  test('library sort, genre and case-insensitive search compose', () {
    expect(cubit.state.visibleTracks, [a, b, c]);
    cubit.setSort(TrackSort.artist);
    expect(cubit.state.visibleTracks, [b, c, a]);
    cubit.setGenre('Jazz');
    expect(cubit.state.visibleTracks, [c, a]);
    cubit.setQuery('ZE');
    expect(cubit.state.visibleTracks, [a]);
  });

  test('play, pause, seek, skip and native state agree', () async {
    await cubit.selectTrack(a);
    expect(cubit.state.track, a);
    expect(cubit.state.playback.playing, isTrue);
    await cubit.seek(const Duration(seconds: 4));
    expect(cubit.state.playback.position.inSeconds, 4);
    await cubit.togglePlay();
    expect(cubit.state.playback.playing, isFalse);
    await cubit.next();
    expect(cubit.state.track, b);
    await cubit.previous();
    expect(cubit.state.track, a);
    await cubit.togglePlay();
    expect(cubit.state.playback.playing, isTrue);
    await cubit.stop();
    expect(cubit.state.playback.position, Duration.zero);
    expect(cubit.state.playback.playing, isFalse);
  });

  test(
    'queue/preferences and last position restore without autoplay',
    () async {
      await cubit.selectTrack(b);
      await cubit.seek(const Duration(seconds: 7));
      await cubit.setVolume(.42);
      await cubit.setSpeed(1.5);
      await cubit.toggleShuffle();
      await cubit.cycleRepeat();
      cubit.setTheme(ThemeMode.dark);
      cubit.setRpm(45);
      await cubit.close();
      final restarted = VinylCubit(storage, MemoryEngine());
      addTearDown(restarted.close);
      await restarted.initialize();
      expect(restarted.state.queue, [a, b, c]);
      expect(restarted.state.track, b);
      expect(restarted.state.playback.position.inSeconds, 7);
      expect(restarted.state.playback.playing, isFalse);
      expect(restarted.state.repeat, RepeatMode.all);
      expect(restarted.state.shuffle, isTrue);
      expect(restarted.state.theme, ThemeMode.dark);
      expect(restarted.state.rpm, 45);
      expect(restarted.state.playback.volume, .42);
      expect(restarted.state.playback.speed, 1.5);
    },
  );

  test('favorite, playlist order, queue and recent history', () async {
    await cubit.toggleFavorite(a);
    cubit.setView(LibraryView.favorites);
    expect(cubit.state.visibleTracks, [a]);
    await cubit.createPlaylist(' Sunday ');
    final p = cubit.state.library.playlists.single;
    expect(p.name, 'Sunday');
    await cubit.addToPlaylist(p, a);
    await cubit.addToPlaylist(p, b);
    await cubit.addToPlaylist(p, c);
    await cubit.reorderPlaylist(p, 0, 3);
    expect(cubit.state.visibleTracks, [b, c, a]);
    await cubit.selectTrack(b);
    await cubit.removeFromQueue(0);
    await cubit.playQueueIndex(1);
    expect(cubit.state.track, a);
    await cubit.removeFromPlaylist(p, c);
    expect(cubit.state.visibleTracks, [b, a]);
    await cubit.deletePlaylist(p);
    expect(cubit.state.view, LibraryView.all);
    expect(cubit.state.library.history.first, 'a');
  });

  test('a failed track can be retried without corrupting the queue', () async {
    engine.fail = true;
    await cubit.selectTrack(c);
    expect(cubit.state.playback.phase, PlaybackPhase.error);
    expect(cubit.state.playback.playing, isFalse);
    expect(cubit.state.track, c);
    engine.fail = false;
    await cubit.togglePlay();
    expect(cubit.state.playback.playing, isTrue);
    expect(cubit.state.track, c);
  });

  test('sleep timer pauses rather than clearing playback', () async {
    await cubit.selectTrack(a);
    cubit.setSleep(const Duration(milliseconds: 10));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(cubit.state.sleepUntil, isNull);
    expect(cubit.state.playback.playing, isFalse);
    expect(cubit.state.track, a);
  });

  test('malformed optional preferences do not prevent startup', () async {
    final invalid = VinylCubit(
      MemoryLibrary(
        tracks: [a],
        prefs: {
          'queue': 72,
          'volume': double.nan,
          'fontScale': 3,
          'theme': 'bad',
        },
      ),
      MemoryEngine(),
    );
    addTearDown(invalid.close);
    await invalid.initialize();
    expect(invalid.state.queue, isEmpty);
    expect(invalid.state.playback.volume, 1);
    expect(invalid.state.fontScale, 1.35);
    expect(invalid.state.theme, ThemeMode.light);
    expect(invalid.state.notice, isNull);
  });
  test('faster track changes discard stale visualization results', () async {
    final requests = <String, Completer<List<double>>>{};
    final waves = VinylCubit(
      MemoryLibrary(tracks: [a, b]),
      MemoryEngine(),
      desktopWaveform: (uri) {
        final next = Completer<List<double>>();
        requests[uri] = next;
        return next.future;
      },
    );
    addTearDown(waves.close);
    await waves.initialize();
    await waves.selectTrack(a);
    await waves.selectTrack(b);
    requests[b.uri]!.complete([.5, .7]);
    await Future<void>.delayed(Duration.zero);
    requests[a.uri]!.complete([.2, .6]);
    await Future<void>.delayed(Duration.zero);
    expect(waves.state.track, b);
    expect(waves.state.waveform, [.5, .7]);
  });

  test(
    'rapid queued track selections coalesce to the newest request',
    () async {
      await Future.wait([
        cubit.selectTrack(a),
        cubit.selectTrack(b),
        cubit.selectTrack(c),
      ]);
      expect(cubit.state.track, c);
      expect(storage.history, ['c']);
    },
  );
  test('a slow catalog refresh does not revert freshly typed search', () async {
    final repo = _GateLibrary();
    final gated = VinylCubit(repo, MemoryEngine());
    addTearDown(gated.close);
    await gated.initialize();
    final gate = Completer<void>();
    repo.gate = gate;
    final favorite = gated.toggleFavorite(a);
    await Future<void>.delayed(Duration.zero);
    gated.setQuery('New search');
    gate.complete();
    await favorite;
    expect(gated.state.query, 'New search');
    expect(gated.state.library.favorites, contains('a'));
  });
}

class _GateLibrary extends MemoryLibrary {
  _GateLibrary() : super(tracks: [a]);
  Completer<void>? gate;
  @override
  Future<LibrarySnapshot> read() async {
    await gate?.future;
    return super.read();
  }
}
