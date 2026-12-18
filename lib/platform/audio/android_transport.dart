import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' as ja;

import '../../contracts.dart';
import 'audio_transport.dart';

/// Android uses the platform's Media3/ExoPlayer. A native playlist permits
/// seamless transitions where supported by the decoder, container and device.
class AndroidTransport extends AudioTransport {
  late final ja.AudioPlayer _player;
  late final AudioSession _session;
  bool _started = false;
  bool _closed = false;

  @override
  Future<void> initialize() async {
    _session = await AudioSession.instance;
    await _session.configure(const AudioSessionConfiguration.music());
    _player = ja.AudioPlayer(
      handleAudioSessionActivation: false,
      useProxyForRequestHeaders: false,
    );
    _started = true;
    subscriptions.addAll([
      _player.playerStateStream.listen((_) => changed?.call()),
      _player.currentIndexStream.listen((_) => changed?.call()),
      _player.durationStream.listen((_) => changed?.call()),
      _player.bufferedPositionStream.listen((_) => changed?.call()),
      _player
          .createPositionStream(
            minPeriod: const Duration(milliseconds: 100),
            maxPeriod: const Duration(milliseconds: 200),
          )
          .listen((_) => changed?.call()),
      _player.errorStream.listen((event) => failed?.call(event)),
      _player.androidAudioSessionIdStream.listen(_onSession),
    ]);
  }

  @override
  PlaybackFrame get snapshot {
    final state = _player.processingState;
    final phase = switch (state) {
      ja.ProcessingState.idle => PlaybackPhase.idle,
      ja.ProcessingState.loading => PlaybackPhase.loading,
      ja.ProcessingState.completed => PlaybackPhase.completed,
      _ => PlaybackPhase.ready,
    };
    return PlaybackFrame(
      phase: phase,
      index: _player.currentIndex,
      position: _player.position,
      duration: _player.duration ?? Duration.zero,
      buffered: _player.bufferedPosition,
      playing: _player.playing && phase != PlaybackPhase.completed,
      buffering:
          state == ja.ProcessingState.loading ||
          state == ja.ProcessingState.buffering,
    );
  }

  @override
  Future<void> open(List<Uri> sources, int index, Duration position) async {
    await _player.pause();
    // ProgressiveAudioSource intentionally avoids interpreting a local
    // playlist as HLS/DASH, even if it has a suspiciously named extension.
    await _player.setAudioSources(
      sources.map(ja.ProgressiveAudioSource.new).toList(growable: false),
      initialIndex: index,
      initialPosition: position,
    );
    _onSession(_player.androidAudioSessionId);
    await _binding;
  }

  @override
  Future<void> play() async {
    if (!await _session.setActive(true)) {
      throw const AudioFailure(
        'Audio focus was denied. Try again after the other app stops.',
      );
    }
    if (_closed) return;
    // just_audio resolves play() at pause/end, not on first audio. Never put
    // that Future on the serial command chain, which would deadlock pause.
    unawaited(_player.play().catchError((Object error) => failed?.call(error)));
  }

  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> stop() async {
    if (!_started) return;
    await _player.stop();
    await _session.setActive(false);
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> volume(double value) => _player.setVolume(value);
  @override
  Future<void> speed(double value) => _player.setSpeed(value);
  @override
  Future<void> repeat(RepeatMode mode) => _player.setLoopMode(switch (mode) {
    RepeatMode.one => ja.LoopMode.one,
    RepeatMode.all => ja.LoopMode.all,
    RepeatMode.off => ja.LoopMode.off,
  });

  // Attach EQ separately from ExoPlayer: hardware effects are not present
  // on every device, and unavailable effects must never prevent playback.
  static const _eq = MethodChannel('app.vinylaudio/equalizer');
  int? _sessionId;
  List<double> _frequencies = const [];
  final Map<int, double> _gains = {};
  Future<void> _binding = Future.value();

  void _onSession(int? id) {
    if (_closed || id == _sessionId) return;
    _sessionId = id;
    _frequencies = const [];
    _binding = _binding.then((_) async {
      if (_closed || id != _sessionId) return;
      try {
        if (id == null || id <= 0) {
          await _eq.invokeMethod<void>('release');
          return;
        }
        final result = await _eq.invokeListMethod<num>('attach', id);
        if (_closed || id != _sessionId || result == null) return;
        _frequencies = List.unmodifiable(result.map((item) => item.toDouble()));
        for (final e in _gains.entries.toList()) {
          if (e.key < _frequencies.length) await _setGain(e.key, e.value);
        }
      } catch (_) {
        _frequencies = const [];
      } finally {
        changed?.call();
      }
    });
  }

  @override
  List<double> get frequencies => _frequencies;

  Future<void> _setGain(int band, double db) async {
    final applied = await _eq.invokeMethod<bool>('setGain', {
      'index': band,
      'db': db,
    });
    if (applied != true) {
      throw const AudioFailure('Equalizer is unavailable on this device.');
    }
  }

  @override
  Future<void> gain(int band, double db) async {
    await _binding;
    await _setGain(band, db);
    _gains[band] = db;
  }

  @override
  Future<void> dispose() async {
    _closed = true;
    await super.dispose();
    if (_started) {
      await _binding;
      try {
        await _eq.invokeMethod<void>('release');
      } on MissingPluginException {
        // Optional effect is unavailable on this engine.
      } on PlatformException {
        // Native resources are also released when detaching the engine.
      }
      await _player.dispose();
      await _session.setActive(false);
    }
  }
}
