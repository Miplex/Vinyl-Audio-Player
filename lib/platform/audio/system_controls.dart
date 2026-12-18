import 'dart:io';

import 'package:audio_service/audio_service.dart' as media;
import 'package:flutter/foundation.dart';

import '../../contracts.dart';

/// MediaSession (Android) and SMTC (Windows). The OS only receives a
/// bounded slice of the queue, never the whole database or the audio path.
class SystemControls extends media.BaseAudioHandler {
  SystemControls(this._engine);

  final AudioEngine _engine;
  int _offset = 0;
  List<Track>? _lastQueue;
  Track? _lastTrack;
  Duration? _lastDuration;
  PlaybackFrame? _lastFrame;
  final _clock = Stopwatch()..start();

  static Future<SystemControls> attach(AudioEngine engine) async {
    return media.AudioService.init(
      builder: () => SystemControls(engine),
      config: const media.AudioServiceConfig(
        androidNotificationChannelId: 'app.vinylaudio.player.playback',
        androidNotificationChannelName: 'Vinyl Audio Player',
        androidNotificationIcon: 'drawable/ic_stat_vinyl',
        artDownscaleWidth: 384,
        artDownscaleHeight: 384,
      ),
    );
  }

  static String _label(String text) =>
      text.length > 256 ? String.fromCharCodes(text.runes.take(256)) : text;

  static media.MediaItem _metadata(Track song, {Duration? duration}) {
    final length = duration != null && duration > Duration.zero
        ? duration
        : song.duration;
    return media.MediaItem(
      id: song.id,
      title: _label(song.title),
      artist: _label(song.artist),
      album: _label(song.album),
      genre: _label(song.genre),
      duration: length > Duration.zero ? length : null,
      artUri: song.artworkPath == null ? null : File(song.artworkPath!).uri,
    );
  }

  void publish(
    List<Track> items,
    PlaybackFrame frame,
    RepeatMode repeat,
    bool shuffle,
  ) {
    const pageSize = 24;
    final i = frame.index;
    final offset = (i ?? 0) ~/ pageSize * pageSize;
    final valid = i != null && i >= 0 && i < items.length;
    final track = valid ? items[i] : null;
    final newItem =
        !identical(track, _lastTrack) || frame.duration != _lastDuration;
    if (!identical(_lastQueue, items) || _offset != offset) {
      _offset = offset;
      _lastQueue = items;
      queue.add(
        items
            .skip(_offset)
            .take(pageSize)
            .map(_metadata)
            .toList(growable: false),
      );
    }
    if (newItem) {
      _lastTrack = track;
      _lastDuration = frame.duration;
      mediaItem.add(
        track == null ? null : _metadata(track, duration: frame.duration),
      );
    }

    // Android and Windows advance position themselves between state updates.
    final old = _lastFrame;
    if (!newItem &&
        old != null &&
        frame.phase == old.phase &&
        old.playing == frame.playing &&
        frame.buffering == old.buffering &&
        frame.speed == old.speed &&
        frame.index == old.index &&
        frame.error == old.error &&
        _clock.elapsedMilliseconds < 1000) {
      final expected =
          old.position +
          (old.playing && !old.buffering
              ? _clock.elapsed * frame.speed
              : Duration.zero);
      if ((frame.position - expected).abs() < const Duration(milliseconds: 300)) {
        return;
      }
    }
    _clock.reset();
    _lastFrame = frame;

    final processing = switch (frame.phase) {
      PlaybackPhase.idle => media.AudioProcessingState.idle,
      PlaybackPhase.loading => media.AudioProcessingState.loading,
      PlaybackPhase.ready =>
        frame.buffering
            ? media.AudioProcessingState.buffering
            : media.AudioProcessingState.ready,
      PlaybackPhase.completed => media.AudioProcessingState.completed,
      PlaybackPhase.error => media.AudioProcessingState.error,
    };
    playbackState.add(
      media.PlaybackState(
        controls: valid
            ? [
                media.MediaControl.skipToPrevious,
                if (frame.playing)
                  media.MediaControl.pause
                else
                  media.MediaControl.play,
                media.MediaControl.skipToNext,
                media.MediaControl.stop,
              ]
            : const [],
        androidCompactActionIndices: valid ? const [0, 1, 2] : null,
        systemActions: valid ? const {media.MediaAction.seek} : const {},
        repeatMode: switch (repeat) {
          RepeatMode.off => media.AudioServiceRepeatMode.none,
          RepeatMode.one => media.AudioServiceRepeatMode.one,
          RepeatMode.all => media.AudioServiceRepeatMode.all,
        },
        shuffleMode: shuffle
            ? media.AudioServiceShuffleMode.all
            : media.AudioServiceShuffleMode.none,
        processingState: processing,
        playing: frame.playing,
        updatePosition: frame.position,
        bufferedPosition: frame.buffered,
        speed: frame.speed,
        queueIndex: valid ? i - _offset : null,
        errorCode: frame.error == null ? null : 1,
        errorMessage: frame.error,
      ),
    );
  }

  @override
  Future<void> play() => _engine.play();
  @override
  Future<void> pause() => _engine.pause();
  @override
  Future<void> stop() => _engine.stop();
  @override
  Future<void> skipToNext() => _engine.next();
  @override
  Future<void> skipToPrevious() => _engine.previous();
  @override
  Future<void> seek(Duration position) => _engine.seek(position);
  @override
  Future<void> setSpeed(double speed) => _engine.setPlaybackSpeed(speed);
  @override
  Future<void> fastForward() =>
      seek(_engine.current.position + const Duration(seconds: 10));
  @override
  Future<void> rewind() =>
      seek(_engine.current.position - const Duration(seconds: 10));
  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    await _engine.seek(Duration.zero, index: _offset + index);
    await _engine.play();
  }

  Future<void> detach() async {
    _lastQueue = null;
    _lastTrack = null;
    queue.add(const []);
    mediaItem.add(null);
    playbackState.add(media.PlaybackState());
    // audio_service is process-wide: do not close streams observed by it.
    if (kDebugMode) debugPrint('Vinyl: media session stopped.');
  }
}
