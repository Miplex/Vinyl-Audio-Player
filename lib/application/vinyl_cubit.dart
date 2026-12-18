import 'dart:async';
import 'dart:math';
import 'dart:io';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../contracts.dart';
import 'vinyl_state.dart';
export 'vinyl_state.dart';

class VinylCubit extends Cubit<VinylState> {
  VinylCubit(this.repository, this.engine, {this.desktopWaveform})
    : super(const VinylState());
  final Future<List<double>> Function(String uri)? desktopWaveform;
  final LibraryRepository repository;
  final AudioEngine engine;
  StreamSubscription<PlaybackFrame>? _frames;
  Timer? _autoscan, _bookmark, _sleep;
  bool _foreground = true,
      _closed = false,
      _changing = false,
      _transportReady = false;
  String? _lastPlayed, _waveformId;
  int _selectionTicket = 0, _waveformTicket = 0;
  bool _eqReading = false;
  final Map<String, List<double>> _waveforms = {};
  static const _mediaChannel = MethodChannel('app.vinylaudio/library');
  Future<void> _transport = Future.value(), _storage = Future.value();
  final _random = Random.secure();

  void _set(VinylState value) {
    if (!_closed && !isClosed) emit(value);
  }

  void _notice(String message) => _set(state.copyWith(notice: message));
  void clearNotice() => _set(state.copyWith(notice: null));
  static num _number(Object? raw, num fallback, num min, num max) =>
      raw is num && raw.isFinite ? raw.clamp(min, max) : fallback;
  T _enum<T extends Enum>(List<T> values, Object? raw, T fallback) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return fallback;
  }

  Future<void> initialize() async {
    _set(state.copyWith(busy: true));
    try {
      final snapshot = await repository.read();
      final p = snapshot.preferences;
      final ids = {for (final t in snapshot.tracks) t.id: t};
      final storedQueue = p['queue'];
      final list = storedQueue is List
          ? storedQueue
                .whereType<String>()
                .map((i) => ids[i])
                .whereType<Track>()
                .toList()
          : <Track>[];
      _set(
        state.copyWith(
          library: snapshot,
          queue: list,
          theme: _enum(ThemeMode.values, p['theme'], ThemeMode.light),
          sort: _enum(TrackSort.values, p['sort'], TrackSort.title),
          fontScale: _number(p['fontScale'], 1, .85, 1.35).toDouble(),
          rpm: _number(p['rpm'], 33.333, 16, 78).toDouble(),
          compact: p['compact'] == true,
          reduceMotion: p['reduceMotion'] == true,
          shuffle: p['shuffle'] == true,
          repeat: _enum(RepeatMode.values, p['repeat'], RepeatMode.off),
        ),
      );
      await engine.initialize();
      _transportReady = true;
      if (engine case CrossfadeControl control when control.supportsCrossfade) {
        final seconds = _number(p['crossfadeSeconds'], 0, 0, 8).toInt();
        await control.setCrossfade(Duration(seconds: seconds));
        _set(
          state.copyWith(crossfadeAvailable: true, crossfadeSeconds: seconds),
        );
      }
      _frames = engine.frames.listen(
        _onFrame,
        onError: (Object e) => _notice('Audio engine: $e'),
      );
      await engine.setVolume(_number(p['volume'], 1, 0, 1).toDouble());
      await engine.setPlaybackSpeed(_number(p['speed'], 1, .5, 2).toDouble());
      final id = p['currentId'];
      final index = list.indexWhere((t) => t.id == id);
      if (list.isNotEmpty) {
        await engine.load(
          list,
          index: max(0, index),
          position: index < 0
              ? Duration.zero
              : Duration(
                  milliseconds: _number(p['ms'], 0, 0, 86400000).toInt(),
                ),
        );
      }
      await engine.setShuffle(state.shuffle);
      await engine.setRepeat(state.repeat);
      await _discoverEq();
      _onFrame(engine.current);
    } catch (e) {
      _notice('Could not restore playback or the library: $e');
    } finally {
      _set(state.copyWith(busy: false));
    }
    if (_closed) return;
    _autoscan = Timer.periodic(const Duration(minutes: 3), (_) {
      if (_foreground && state.library.folders.isNotEmpty) {
        unawaited(scanFolders(silent: true));
      }
    });
  }

  void _onFrame(PlaybackFrame f) {
    if (_closed || _changing) return;
    final previous = state.track?.id;
    _set(state.copyWith(playback: f));
    final track = state.track;
    if (track?.id != _waveformId) {
      _waveformId = track?.id;
      final ticket = ++_waveformTicket;
      _set(
        state.copyWith(
          waveform: track == null
              ? const []
              : (_waveforms[track.id] ?? track.waveform),
        ),
      );
      if (track != null &&
          (Platform.isAndroid || desktopWaveform != null) &&
          track.waveform.isEmpty &&
          !_waveforms.containsKey(track.id)) {
        unawaited(_loadWaveform(track, ticket));
      }
    }
    if (track != null &&
        f.phase == PlaybackPhase.ready &&
        state.eqFrequencies.isEmpty) {
      unawaited(_discoverEq());
    }
    if (track != null &&
        f.playing &&
        f.phase == PlaybackPhase.ready &&
        track.id != _lastPlayed) {
      _lastPlayed = track.id;
      unawaited(
        _write(() async {
          await repository.recordPlayed(track.id);
          await _reload();
        }),
      );
    }
    if (state.track?.id != previous || f.playing) {
      _bookmark ??= Timer(const Duration(seconds: 4), () {
        _bookmark = null;
        if (_transportReady) unawaited(saveTransport());
      });
    }
  }

  Future<void> _loadWaveform(Track track, int ticket) async {
    try {
      final List<num>? payload = Platform.isAndroid
          ? await _mediaChannel.invokeListMethod<num>('waveform', {
              'uri': track.uri,
            })
          : await desktopWaveform?.call(track.uri);
      final result =
          payload
              ?.take(128)
              .where((v) => v.isFinite)
              .map((v) => v.clamp(0, 1).toDouble())
              .toList(growable: false) ??
          const <double>[];
      if (ticket != _waveformTicket || _closed) return;
      if (result.isNotEmpty) {
        if (_waveforms.length >= 20) _waveforms.remove(_waveforms.keys.first);
        _waveforms[track.id] = result;
      }
      _set(state.copyWith(waveform: result));
    } on PlatformException {
      // A codec can play even if its PCM envelope is unavailable.
    } on MissingPluginException {
      // Native integration is optional.
    } catch (_) {
      // A missing or failed optional desktop decoder leaves the seekbar usable.
    }
  }

  Future<void> _discoverEq() async {
    if (!engine.supportsEqualizer ||
        _eqReading ||
        state.eqFrequencies.isNotEmpty) {
      return;
    }
    _eqReading = true;
    try {
      final f = await engine.equalizerFrequencies();
      if (f.isEmpty) return;
      final saved = state.library.preferences['eqGains'];
      final values = List<double>.generate(
        f.length,
        (i) => saved is List && i < saved.length
            ? _number(saved[i], 0, -10, 10).toDouble()
            : 0,
      );
      for (var i = 0; i < values.length; i++) {
        if (values[i] != 0) await engine.setEqualizerBand(i, values[i]);
      }
      _set(state.copyWith(eqFrequencies: f, eqGains: values));
    } catch (_) {
      /* An unavailable device effect is not exposed. */
    } finally {
      _eqReading = false;
    }
  }

  Future<void> _write(Future<void> Function() task) {
    final result = _storage.then((_) async {
      if (_closed) return;
      try {
        await task();
      } catch (e) {
        _notice('Library: $e');
      }
    });
    _storage = result;
    return result;
  }

  Future<void> _dispatch(Future<void> Function() operation) {
    final result = _transport.then((_) async {
      if (!_transportReady || _closed) return;
      try {
        await operation();
      } catch (e) {
        _notice('Playback: $e');
      }
    });
    _transport = result;
    return result;
  }

  Future<void> _reload() async {
    final snapshot = await repository.read();
    _set(state.copyWith(library: snapshot));
  }

  Future<void> _import(
    Future<ImportReport> Function() import, {
    bool silent = false,
  }) async {
    if (state.busy || _closed) return;
    _set(state.copyWith(busy: true));
    try {
      final report = await import();
      await _reload();
      if (!silent &&
          (report.added > 0 || report.duplicates > 0 || report.errors > 0)) {
        _notice(
          'Added ${report.added} · Already present ${report.duplicates} · Unreadable ${report.errors}',
        );
      }
    } catch (e) {
      if (!silent) _notice('Import failed: $e');
    } finally {
      _set(state.copyWith(busy: false));
    }
  }

  Future<void> importFiles() => _import(repository.importFiles);
  Future<void> addFolder() => _import(repository.addFolder);
  Future<void> scanFolders({bool silent = false}) =>
      _import(repository.scanFolders, silent: silent);
  Future<void> importDesktop(Future<ImportReport> Function() paths) =>
      _import(paths);

  Future<void> removeFolder(String id) async {
    await _write(() async {
      await repository.removeFolder(id);
      await _reload();
    });
    await _reconcileQueue();
  }

  Future<void> removeTrack(Track track) async {
    await _write(() async {
      await repository.removeTrack(track.id);
      await _reload();
    });
    await _reconcileQueue();
  }

  Future<void> _reconcileQueue() => _dispatch(() async {
    final catalog = {for (final t in state.library.tracks) t.id: t};
    final old = state.queue;
    final newQueue = old.map((t) => catalog[t.id]).whereType<Track>().toList();
    if (newQueue.length == old.length &&
        !List.generate(
          old.length,
          (i) => old[i].uri != newQueue[i].uri,
        ).contains(true)) {
      return;
    }
    final target = newQueue.indexWhere((t) => t.id == state.track?.id);
    await _replaceQueue(
      newQueue,
      index: max(0, target),
      position: target < 0 ? Duration.zero : state.playback.position,
      autoplay: target >= 0 && state.playback.playing,
    );
  });

  void setQuery(String value) => _set(state.copyWith(query: value));
  void setGenre(String value) => _set(state.copyWith(genre: value));
  void setSort(TrackSort value) {
    _set(state.copyWith(sort: value));
    _saveUi();
  }

  void setView(LibraryView view, {String? playlistId}) =>
      _set(state.copyWith(view: view, playlistId: playlistId));
  Future<void> toggleFavorite(Track t) => _write(() async {
    await repository.setFavorite(t.id, !state.library.favorites.contains(t.id));
    await _reload();
  });

  Future<void> _replaceQueue(
    List<Track> tracks, {
    int index = 0,
    Duration position = Duration.zero,
    required bool autoplay,
  }) async {
    _changing = true;
    final previous = state.playback;
    _set(
      state.copyWith(
        queue: List.unmodifiable(tracks),
        playback: PlaybackFrame(
          phase: tracks.isEmpty ? PlaybackPhase.idle : PlaybackPhase.loading,
          index: tracks.isEmpty ? null : index,
          duration: tracks.isEmpty ? Duration.zero : tracks[index].duration,
          position: position,
          volume: previous.volume,
          speed: previous.speed,
          buffering: tracks.isNotEmpty,
        ),
        waveform: const [],
      ),
    );
    PlaybackFrame? failure;
    try {
      if (tracks.isEmpty) {
        await engine.stop();
      } else {
        await engine.load(tracks, index: index, position: position);
        if (autoplay) await engine.play();
      }
    } catch (error) {
      failure = PlaybackFrame(
        phase: PlaybackPhase.error,
        index: tracks.isEmpty ? null : index,
        volume: previous.volume,
        speed: previous.speed,
        error: 'Cannot open the selected track.',
      );
      rethrow;
    } finally {
      _changing = false;
      _waveformId = null;
      _onFrame(
        failure ??
            (tracks.isEmpty
                ? PlaybackFrame(volume: previous.volume, speed: previous.speed)
                : engine.current),
      );
      await saveTransport();
    }
  }

  Future<void> selectTrack(Track track) {
    final ticket = ++_selectionTicket;
    return _dispatch(() async {
      if (ticket != _selectionTicket) return;
      final list = state.visibleTracks;
      final index = list.indexWhere((t) => t.id == track.id);
      await _replaceQueue(
        index < 0 ? [track] : list,
        index: max(index, 0),
        autoplay: true,
      );
    });
  }

  Future<void> togglePlay() => _dispatch(() async {
    if (state.playback.playing) {
      await engine.pause();
      await saveTransport();
      return;
    }
    if (state.queue.isEmpty) {
      final all = state.visibleTracks;
      if (all.isNotEmpty) await _replaceQueue(all, autoplay: true);
      return;
    }
    if (state.playback.phase == PlaybackPhase.error ||
        state.playback.index == null) {
      await _replaceQueue(
        state.queue,
        index: state.playback.index ?? 0,
        autoplay: true,
      );
    } else {
      if (state.playback.phase == PlaybackPhase.completed) {
        await engine.seek(Duration.zero);
      }
      await engine.resume();
    }
  });
  Future<void> playQueueIndex(int i) => _dispatch(() async {
    if (i < 0 || i >= state.queue.length) return;
    await engine.seek(Duration.zero, index: i);
    await engine.play();
    await saveTransport();
  });
  Future<void> next() => _dispatch(() async {
    await engine.next();
    await saveTransport();
  });
  Future<void> previous() => _dispatch(() async {
    await engine.previous();
    await saveTransport();
  });
  Future<void> stop() => _dispatch(() async {
    await engine.pause();
    await engine.seek(Duration.zero);
    await saveTransport();
  });
  Future<void> seek(Duration p) => _dispatch(() async {
    await engine.seek(p.isNegative ? Duration.zero : p);
    await saveTransport();
  });
  Future<void> setVolume(double v) => _dispatch(() async {
    await engine.setVolume(v.clamp(0, 1).toDouble());
    await saveTransport();
  });
  Future<void> setSpeed(double v) => _dispatch(() async {
    await engine.setPlaybackSpeed(v.clamp(.5, 2).toDouble());
    await saveTransport();
  });
  Future<void> toggleShuffle() => _dispatch(() async {
    final v = !state.shuffle;
    await engine.setShuffle(v);
    _set(state.copyWith(shuffle: v));
    await saveTransport();
  });
  Future<void> cycleRepeat() => _dispatch(() async {
    final r =
        RepeatMode.values[(state.repeat.index + 1) % RepeatMode.values.length];
    await engine.setRepeat(r);
    _set(state.copyWith(repeat: r));
    await saveTransport();
  });
  Future<void> addToQueue(Track t) => _dispatch(() async {
    final i = state.queue.indexWhere((x) => x.id == t.id);
    if (i >= 0) {
      _notice('Already in the queue');
      return;
    }
    await _replaceQueue(
      [...state.queue, t],
      index: state.playback.index ?? 0,
      position: state.playback.position,
      autoplay: state.playback.playing,
    );
    _notice('Added to the queue');
  });
  Future<void> removeFromQueue(int i) => _dispatch(() async {
    if (i < 0 || i >= state.queue.length) return;
    final current = state.playback.index ?? 0;
    final list = [...state.queue]..removeAt(i);
    await _replaceQueue(
      list,
      index: max(0, min(list.length - 1, current - (i < current ? 1 : 0))),
      position: i == current ? Duration.zero : state.playback.position,
      autoplay: state.playback.playing,
    );
  });
  void setSleep(Duration? d) {
    _sleep?.cancel();
    _set(state.copyWith(sleepUntil: d == null ? null : DateTime.now().add(d)));
    if (d != null) {
      _sleep = Timer(d, () {
        _set(state.copyWith(sleepUntil: null));
        unawaited(
          _dispatch(() async {
            await engine.pause();
            await saveTransport();
          }),
        );
      });
    }
  }

  Future<void> setEqBand(int i, double v) => _dispatch(() async {
    if (i < 0 || i >= state.eqGains.length) return;
    final gain = v.clamp(-10, 10).toDouble();
    await engine.setEqualizerBand(i, gain);
    _set(state.copyWith(eqGains: [...state.eqGains]..[i] = gain));
    _saveUi();
  });

  Future<void> setCrossfade(int seconds) => _dispatch(() async {
    if (engine case CrossfadeControl control when control.supportsCrossfade) {
      final value = seconds.clamp(0, 8);
      await control.setCrossfade(Duration(seconds: value));
      _set(state.copyWith(crossfadeSeconds: value));
      _saveUi();
    }
  });

  void setTheme(ThemeMode value) {
    _set(state.copyWith(theme: value));
    _saveUi();
  }

  void setFontScale(double value) {
    _set(state.copyWith(fontScale: value.clamp(.85, 1.35).toDouble()));
    _saveUi();
  }

  void setCompact(bool value) {
    _set(state.copyWith(compact: value));
    _saveUi();
  }

  void setRpm(double value) {
    _set(state.copyWith(rpm: value.clamp(16, 78).toDouble()));
    _saveUi();
  }

  void setReduceMotion(bool value) {
    _set(state.copyWith(reduceMotion: value));
    _saveUi();
  }

  void _saveUi() {
    final s = state;
    unawaited(
      _write(
        () => repository.savePreferences({
          'theme': s.theme.name,
          'sort': s.sort.name,
          'fontScale': s.fontScale,
          'rpm': s.rpm,
          'compact': s.compact,
          'reduceMotion': s.reduceMotion,
          'eqGains': s.eqGains,
          'crossfadeSeconds': s.crossfadeSeconds,
        }),
      ),
    );
  }

  Future<void> saveTransport() {
    if (!_transportReady) return Future.value();
    final s = state;
    return _write(
      () => repository.savePreferences({
        'queue': s.queue.map((t) => t.id).toList(),
        'currentId': s.track?.id,
        'ms': s.playback.position.inMilliseconds,
        'volume': s.playback.volume,
        'speed': s.playback.speed,
        'repeat': s.repeat.name,
        'shuffle': s.shuffle,
      }),
    );
  }

  void setForeground(bool value) {
    _foreground = value;
    if (!value) {
      unawaited(saveTransport());
    }
  }

  Future<void> createPlaylist(String raw) => _write(() async {
    final n = raw.trim();
    if (n.isEmpty) return;
    final id =
        '${DateTime.now().microsecondsSinceEpoch}_${_random.nextInt(1 << 31)}';
    await repository.savePlaylist(Playlist(id: id, name: n));
    await _reload();
    setView(LibraryView.playlist, playlistId: id);
  });
  Playlist _playlist(Playlist p) =>
      state.library.playlists.firstWhere((x) => x.id == p.id, orElse: () => p);
  Future<void> renamePlaylist(Playlist p, String name) => _write(() async {
    final n = name.trim();
    if (n.isEmpty) return;
    final latest = _playlist(p);
    await repository.savePlaylist(
      Playlist(id: p.id, name: n, trackIds: latest.trackIds),
    );
    await _reload();
  });
  Future<void> deletePlaylist(Playlist p) => _write(() async {
    await repository.deletePlaylist(p.id);
    await _reload();
    if (state.playlistId == p.id) setView(LibraryView.all);
  });
  Future<void> addToPlaylist(Playlist p, Track t) => _write(() async {
    final latest = _playlist(p);
    if (latest.trackIds.contains(t.id)) return;
    await repository.savePlaylist(
      Playlist(
        id: p.id,
        name: latest.name,
        trackIds: [...latest.trackIds, t.id],
      ),
    );
    await _reload();
    _notice('Added to ${latest.name}');
  });
  Future<void> removeFromPlaylist(Playlist p, Track t) => _write(() async {
    final latest = _playlist(p);
    await repository.savePlaylist(
      Playlist(
        id: p.id,
        name: latest.name,
        trackIds: latest.trackIds.where((i) => i != t.id).toList(),
      ),
    );
    await _reload();
  });
  Future<void> reorderPlaylist(
    Playlist p,
    int oldIndex,
    int newIndex,
  ) => _write(() async {
    final latest = _playlist(p);
    // Indices refer to the displayed subset when a search or genre filter is active.
    final visible = state.visibleTracks.map((t) => t.id).toList();
    if (oldIndex < 0 ||
        oldIndex >= visible.length ||
        newIndex < 0 ||
        newIndex > visible.length) {
      return;
    }
    if (newIndex > oldIndex) newIndex--;
    final moved = visible.removeAt(oldIndex);
    visible.insert(newIndex, moved);
    final set = visible.toSet();
    var cursor = 0;
    final ordered = [
      for (final id in latest.trackIds)
        if (set.contains(id)) visible[cursor++] else id,
    ];
    await repository.savePlaylist(
      Playlist(id: p.id, name: latest.name, trackIds: ordered),
    );
    await _reload();
  });

  @override
  Future<void> close() async {
    _bookmark?.cancel();
    _sleep?.cancel();
    _autoscan?.cancel();
    await _frames?.cancel();
    await _transport;
    await saveTransport();
    await _storage;
    _closed = true;
    try {
      await engine.dispose();
    } finally {
      await repository.close();
      await super.close();
    }
  }
}
