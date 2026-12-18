import 'dart:async';
import 'dart:typed_data';

class Track {
  const Track({
    required this.id,
    required this.uri,
    required this.title,
    this.artist = '',
    this.album = '',
    this.genre = '',
    this.year,
    this.duration = Duration.zero,
    this.artwork,
    this.artworkPath,
    this.addedAt = 0,
    this.bitrate,
    this.sampleRate,
    this.waveform = const [],
  });
  final String id, uri, title, artist, album, genre;
  final int? year, bitrate, sampleRate;
  final int addedAt;
  final Duration duration;
  final Uint8List? artwork;
  final String? artworkPath;
  final List<double> waveform;
}

class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    this.trackIds = const [],
  });
  final String id, name;
  final List<String> trackIds;
}

class MusicFolder {
  const MusicFolder({required this.id, required this.name});
  final String id, name;
}

class LibrarySnapshot {
  const LibrarySnapshot({
    this.tracks = const [],
    this.playlists = const [],
    this.favorites = const {},
    this.history = const [],
    this.folders = const [],
    this.preferences = const {},
  });
  final List<Track> tracks;
  final List<Playlist> playlists;
  final Set<String> favorites;
  final List<String> history;
  final List<MusicFolder> folders;
  final Map<String, Object?> preferences;
}

class ImportReport {
  const ImportReport({this.added = 0, this.duplicates = 0, this.errors = 0});
  final int added, duplicates, errors;
}

abstract interface class LibraryRepository {
  Future<LibrarySnapshot> read();
  Future<ImportReport> importFiles();
  Future<ImportReport> addFolder();
  Future<ImportReport> scanFolders();
  Future<void> removeFolder(String id);
  Future<void> removeTrack(String id);
  Future<void> setFavorite(String id, bool value);
  Future<void> recordPlayed(String id);
  Future<void> savePlaylist(Playlist playlist);
  Future<void> deletePlaylist(String id);
  Future<void> savePreferences(Map<String, Object?> values);
  Future<void> close();
}

enum PlaybackPhase { idle, loading, ready, completed, error }

enum RepeatMode { off, all, one }

class PlaybackFrame {
  const PlaybackFrame({
    this.phase = PlaybackPhase.idle,
    this.index,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.volume = 1,
    this.speed = 1,
    this.playing = false,
    this.buffering = false,
    this.error,
  });
  final PlaybackPhase phase;
  final int? index;
  final Duration position, duration, buffered;
  final double volume, speed;
  final bool playing, buffering;
  final String? error;
}

abstract interface class AudioEngine {
  PlaybackFrame get current;
  Stream<PlaybackFrame> get frames;
  bool get supportsEqualizer;
  Future<void> initialize();
  Future<void> load(
    List<Track> queue, {
    int index = 0,
    Duration position = Duration.zero,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> seek(Duration position, {int? index});
  Future<void> setVolume(double volume);
  Future<void> setPlaybackSpeed(double speed);
  Future<void> setShuffle(bool value);
  Future<void> setRepeat(RepeatMode repeat);
  Future<void> next();
  Future<void> previous();
  Future<List<double>> equalizerFrequencies();
  Future<void> setEqualizerBand(int index, double gainDb);
  Future<void> dispose();
}

/// Optional decoder capability. False means the UI must not expose the control.
abstract interface class CrossfadeControl {
  bool get supportsCrossfade;
  Future<void> setCrossfade(Duration duration);
}
