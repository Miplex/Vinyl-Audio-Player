import 'dart:async';
import 'package:vinyl_audio_player/contracts.dart';

class MemoryLibrary implements LibraryRepository {
  MemoryLibrary({this.tracks = const [], Map<String, Object?>? prefs})
    : prefs = {...?prefs};
  final List<Track> tracks;
  final Map<String, Object?> prefs;
  final playlists = <String, Playlist>{};
  final favorites = <String>{};
  final history = <String>[];
  @override
  Future<LibrarySnapshot> read() async => LibrarySnapshot(
    tracks: tracks,
    playlists: playlists.values.toList(),
    favorites: {...favorites},
    history: [...history],
    preferences: {...prefs},
  );
  @override
  Future<void> savePlaylist(Playlist p) async {
    playlists[p.id] = p;
  }

  @override
  Future<void> deletePlaylist(String id) async {
    playlists.remove(id);
  }

  @override
  Future<void> recordPlayed(String id) async {
    history.remove(id);
    history.insert(0, id);
  }

  @override
  Future<void> setFavorite(String id, bool value) async {
    if (value) {
      favorites.add(id);
    } else {
      favorites.remove(id);
    }
  }

  @override
  Future<void> savePreferences(Map<String, Object?> values) async {
    prefs.addAll(values);
  }

  @override
  Future<ImportReport> importFiles() async => const ImportReport(added: 1);
  @override
  Future<ImportReport> scanFolders() async => const ImportReport();
  @override
  Future<ImportReport> addFolder() async => const ImportReport();
  @override
  Future<void> removeFolder(String id) async {}
  @override
  Future<void> removeTrack(String id) async {}
  @override
  Future<void> close() async {}
}

class MemoryEngine implements AudioEngine {
  final _c = StreamController<PlaybackFrame>.broadcast(sync: true);
  @override
  PlaybackFrame current = const PlaybackFrame();
  @override
  Stream<PlaybackFrame> get frames => _c.stream;
  @override
  bool get supportsEqualizer => false;
  bool shuffle = false;
  RepeatMode repeat = RepeatMode.off;
  List<Track> queue = [];
  bool fail = false;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> load(
    List<Track> queue, {
    int index = 0,
    Duration position = Duration.zero,
  }) async {
    this.queue = queue;
    if (fail) {
      current = PlaybackFrame(
        index: index,
        phase: PlaybackPhase.error,
        error: 'sample failure',
      );
      _c.add(current);
    } else {
      _emit(index: index, position: position, playing: false);
    }
  }

  void _emit({
    int? index,
    Duration? position,
    bool? playing,
    double? volume,
    double? speed,
  }) {
    final i = index ?? current.index;
    current = PlaybackFrame(
      index: i,
      duration: i == null ? Duration.zero : queue[i].duration,
      phase: i == null ? PlaybackPhase.idle : PlaybackPhase.ready,
      position: position ?? current.position,
      playing: playing ?? current.playing,
      volume: volume ?? current.volume,
      speed: speed ?? current.speed,
    );
    _c.add(current);
  }

  @override
  Future<void> play() async {
    if (current.phase == PlaybackPhase.ready) _emit(playing: true);
  }

  @override
  Future<void> pause() async => _emit(playing: false);
  @override
  Future<void> resume() async => play();
  @override
  Future<void> stop() async {
    current = const PlaybackFrame();
    _c.add(current);
  }

  @override
  Future<void> seek(Duration position, {int? index}) async =>
      _emit(index: index, position: position);
  @override
  Future<void> next() async {
    if (queue.isNotEmpty) {
      _emit(
        index: ((current.index ?? -1) + 1) % queue.length,
        position: Duration.zero,
      );
    }
  }

  @override
  Future<void> previous() async {
    if (queue.isNotEmpty) {
      _emit(
        index: ((current.index ?? 0) - 1) % queue.length,
        position: Duration.zero,
      );
    }
  }

  @override
  Future<void> setVolume(double volume) async => _emit(volume: volume);
  @override
  Future<void> setPlaybackSpeed(double speed) async => _emit(speed: speed);
  @override
  Future<void> setShuffle(bool value) async {
    shuffle = value;
  }

  @override
  Future<void> setRepeat(RepeatMode repeat) async {
    this.repeat = repeat;
  }

  @override
  Future<List<double>> equalizerFrequencies() async => [];
  @override
  Future<void> setEqualizerBand(int index, double gainDb) async {}
  @override
  Future<void> dispose() async => _c.close();
}
