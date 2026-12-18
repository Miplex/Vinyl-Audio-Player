import 'package:flutter/material.dart' show ThemeMode;
import 'package:freezed_annotation/freezed_annotation.dart';
import '../contracts.dart';

part 'vinyl_state.freezed.dart';

enum LibraryView { all, favorites, recent, history, playlist }

enum TrackSort { title, artist, album, newest }

@freezed
abstract class VinylState with _$VinylState {
  const VinylState._();
  const factory VinylState({
    @Default(LibrarySnapshot()) LibrarySnapshot library,
    @Default(PlaybackFrame()) PlaybackFrame playback,
    @Default(<Track>[]) List<Track> queue,
    @Default(false) bool busy,
    String? notice,
    @Default('') String query,
    @Default('') String genre,
    @Default(LibraryView.all) LibraryView view,
    String? playlistId,
    @Default(TrackSort.title) TrackSort sort,
    @Default(ThemeMode.light) ThemeMode theme,
    @Default(1.0) double fontScale,
    @Default(33.333) double rpm,
    @Default(false) bool compact,
    @Default(false) bool reduceMotion,
    @Default(false) bool shuffle,
    @Default(RepeatMode.off) RepeatMode repeat,
    DateTime? sleepUntil,
    @Default(<double>[]) List<double> eqFrequencies,
    @Default(<double>[]) List<double> eqGains,
    @Default(<double>[]) List<double> waveform,
    @Default(false) bool crossfadeAvailable,
    @Default(0) int crossfadeSeconds,
  }) = _VinylState;

  Track? get track {
    final i = playback.index;
    return i != null && i >= 0 && i < queue.length ? queue[i] : null;
  }

  List<String> get genres {
    final names = library.tracks
        .map((t) => t.genre)
        .where((x) => x.isNotEmpty)
        .toSet()
        .toList();
    return names..sort();
  }

  List<Track> get visibleTracks {
    final ids = {for (final t in library.tracks) t.id: t};
    final source = switch (view) {
      LibraryView.favorites => library.tracks.where(
        (t) => library.favorites.contains(t.id),
      ),
      LibraryView.recent => library.tracks,
      LibraryView.history =>
        library.history.map((id) => ids[id]).whereType<Track>(),
      LibraryView.playlist =>
        library.playlists
            .where((p) => p.id == playlistId)
            .expand((p) => p.trackIds)
            .map((id) => ids[id])
            .whereType<Track>(),
      LibraryView.all => library.tracks,
    };
    final q = query.toLowerCase().trim();
    final filtered = source
        .where(
          (t) =>
              (genre.isEmpty || t.genre == genre) &&
              (q.isEmpty ||
                  '${t.title} ${t.artist} ${t.album} ${t.genre}'
                      .toLowerCase()
                      .contains(q)),
        )
        .toList();
    if (view == LibraryView.history || view == LibraryView.playlist) {
      return filtered;
    }
    if (view == LibraryView.recent || sort == TrackSort.newest) {
      filtered.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      return view == LibraryView.recent
          ? filtered.take(100).toList(growable: false)
          : filtered;
    }
    String key(Track t) => switch (sort) {
      TrackSort.artist => t.artist,
      TrackSort.album => t.album,
      _ => t.title,
    };
    filtered.sort((a, b) {
      final c = key(a).toLowerCase().compareTo(key(b).toLowerCase());
      return c == 0
          ? a.title.toLowerCase().compareTo(b.title.toLowerCase())
          : c;
    });
    return filtered;
  }
}
