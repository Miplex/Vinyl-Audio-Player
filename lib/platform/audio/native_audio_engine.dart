import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../contracts.dart';
import 'android_transport.dart';
import 'audio_transport.dart';
import 'desktop_mixer.dart';
import 'linux_media_session.dart';
import 'system_controls.dart';

/// Owns one transport and serializes all commands, including those from the
/// lock screen. Media order is mapped separately so shuffle never mutates
/// the user's playlist or changes the identity of the current queue slot.
class NativeAudioEngine implements AudioEngine, CrossfadeControl {
  NativeAudioEngine()
    : _device = Platform.isAndroid ? AndroidTransport() : DesktopMixer(),
      _attachControls = true;

  @visibleForTesting
  NativeAudioEngine.withTransport(this._device) : _attachControls = false;

  final AudioTransport _device;
  final bool _attachControls;
  Mpris? _mpris;
  SystemControls? _system;
  final _frames = StreamController<PlaybackFrame>.broadcast(sync: true);
  PlaybackFrame _frame = const PlaybackFrame();
  List<Track> _queue = const [];
  PlaybackOrder? _order;
  int? _selected;
  bool _shuffle = false;
  RepeatMode _repeat = RepeatMode.off;
  double _volume = 1, _speed = 1;
  bool _ready = false, _disposed = false, _opening = false, _loaded = false;
  int _request = 0;
  Object? _openError;
  Future<void> _tail = Future.value();
  Future<void>? _initialization;
  static const _commandLimit = Duration(seconds: 12);

  @override
  PlaybackFrame get current => _frame;
  @override
  Stream<PlaybackFrame> get frames => _frames.stream;
  @override
  bool get supportsEqualizer => _ready && _device.frequencies.isNotEmpty;

  @override
  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    if (_disposed) return;
    try {
      if (_device case DesktopMixer mixer) {
        mixer.schedule = (task) => _serial(() => task().timeout(_commandLimit));
      }
      await _device.initialize().timeout(_commandLimit);
      if (_disposed) return;
      _ready = true;
      _device.changed = _refresh;
      _device.failed = _asynchronousError;
    } catch (error) {
      _emit(
        PlaybackFrame(
          phase: PlaybackPhase.error,
          error: Platform.isLinux
              ? 'Audio unavailable. Install libmpv and restart the app.'
              : 'Cannot start the native audio device. Restart the player.',
        ),
      );
      return;
    }
    if (!_attachControls) return;
    try {
      if (Platform.isLinux) {
        _mpris = Mpris(
          this,
          step: (int delta) => _step(delta, keepPaused: true),
          stop: _stopForSession,
        );
        await _mpris!.initialize();
      } else {
        _system = await SystemControls.attach(
          this,
        ).timeout(const Duration(seconds: 5));
      }
    } catch (error) {
      // OS media controls are independent of the decoder. Playback remains
      // available if the bus or system session is unavailable.
      debugPrint('Vinyl: no system media controls (${error.runtimeType}).');
    }
  }

  void _emit(PlaybackFrame frame) {
    if (_disposed) return;
    _frame = frame;
    _frames.add(frame);
    _mpris?.publish(_queue, frame, _repeat, _shuffle);
    _system?.publish(_queue, frame, _repeat, _shuffle);
  }

  /// State is derived from decoder events, never from a synthetic timer.
  void _refresh() {
    if (!_ready || _opening || !_loaded || _disposed || _order == null) return;
    final real = _device.snapshot;
    final slot = real.index;
    if (slot == null || slot < 0 || slot >= _order!.original.length) return;
    final i = _selected = _order!.original[slot];
    final duration = real.duration > Duration.zero
        ? real.duration
        : _queue[i].duration;
    final ended = real.phase == PlaybackPhase.completed;
    final position = ended && duration > Duration.zero
        ? duration
        : boundedPosition(real.position, duration);
    final newFrame = PlaybackFrame(
      phase: real.phase,
      index: i,
      position: position,
      duration: duration,
      buffered: boundedPosition(real.buffered, duration),
      volume: _volume,
      speed: _speed,
      playing: !ended && real.playing,
      buffering: !ended && real.buffering,
    );
    final old = _frame;
    if (old.index == i &&
        old.phase == newFrame.phase &&
        old.duration == duration &&
        old.playing == newFrame.playing &&
        old.buffering == newFrame.buffering &&
        old.position == position &&
        old.buffered == newFrame.buffered &&
        old.speed == _speed &&
        old.volume == _volume) {
      return;
    }
    _emit(newFrame);
  }

  void _settingsFrame() {
    final frame = _frame;
    _emit(
      PlaybackFrame(
        phase: frame.phase,
        index: frame.index,
        position: frame.position,
        duration: frame.duration,
        buffered: frame.buffered,
        volume: _volume,
        speed: _speed,
        playing: frame.playing,
        buffering: frame.buffering,
        error: frame.error,
      ),
    );
  }

  void _asynchronousError(Object error) {
    if (_disposed) return;
    if (_opening) {
      _openError ??= error;
    } else if (_loaded) {
      _loaded = false;
      final request = _request;
      unawaited(
        _serial(() async {
          if (request == _request && !_loaded) await _fail(error);
        }),
      );
    }
  }

  static String _description(Object error) {
    if (error is FormatException) {
      return 'Only local audio files are supported.';
    }
    if (error is TimeoutException) {
      return 'The audio source took too long to respond.';
    }
    final message = (error is AudioFailure ? error.message : error.toString())
        .toLowerCase();
    if (message.contains('permission') ||
        message.contains('denied') ||
        message.contains('securityexception')) {
      return message.contains('focus')
          ? 'Audio focus was denied. Try again when the other app stops.'
          : 'Access denied. Select the audio file or folder again.';
    }
    if (message.contains('not found') ||
        message.contains('no such file') ||
        message.contains('does not exist')) {
      return 'File not found. Check its location or reconnect the drive.';
    }
    if (message.contains('audio output') ||
        message.contains('audio device') ||
        message.contains('audiosink') ||
        message.contains('audiotrack')) {
      return 'Audio output unavailable. Check the sound device and try again.';
    }
    return 'Cannot play this file. It may be damaged, inaccessible or use an unsupported codec.';
  }

  Future<void> _fail(Object error) async {
    _loaded = false;
    _emit(
      PlaybackFrame(
        phase: PlaybackPhase.error,
        index: _selected,
        speed: _speed,
        volume: _volume,
        error: _description(error),
      ),
    );
    try {
      await _device.stop().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Preserve the original actionable error.
    }
  }

  Future<void> _serial(Future<void> Function() task, {bool nonfatal = false}) {
    final result = _tail.then((_) async {
      if (_disposed) return;
      await initialize();
      if (_disposed || !_ready) return;
      try {
        await task();
      } catch (error) {
        if (nonfatal) rethrow;
        await _fail(error);
      }
    });
    _tail = result.catchError((Object _) {});
    return result;
  }

  @override
  Future<void> load(
    List<Track> queue, {
    int index = 0,
    Duration position = Duration.zero,
  }) {
    if (queue.isEmpty) return stop();
    final copy = List<Track>.unmodifiable(queue);
    final request = ++_request;
    return _serial(() async {
      if (request != _request) return;
      _queue = copy;
      _selected = index.clamp(0, copy.length - 1);
      _order = PlaybackOrder(copy.length, _selected!, _shuffle);
      await _open(_selected!, position);
    });
  }

  Future<void> _open(int index, Duration position) async {
    _selected = index;
    _loaded = false;
    _opening = true;
    _openError = null;
    final start = position.isNegative ? Duration.zero : position;
    _emit(
      PlaybackFrame(
        phase: PlaybackPhase.loading,
        index: index,
        duration: _queue[index].duration,
        position: start,
        buffering: true,
        volume: _volume,
        speed: _speed,
      ),
    );
    try {
      final order = _order!;
      final sources = [
        for (final n in order.original)
          localSource(_queue[n].uri, allowContent: Platform.isAndroid),
      ];
      final slot = order.native(index);
      if (sources[slot].isScheme('file')) {
        final file = File.fromUri(sources[slot]);
        final stat = await file.stat().timeout(const Duration(seconds: 3));
        if (stat.type != FileSystemEntityType.file) {
          throw const AudioFailure('File not found');
        }
        if (stat.size == 0) throw const AudioFailure('Empty audio source');
      }
      await _device.open(sources, slot, start).timeout(_commandLimit);
      if (_openError != null) throw _openError!;
      await _device.repeat(_repeat).timeout(_commandLimit);
      if (_openError != null) throw _openError!;
      _loaded = true;
    } finally {
      _opening = false;
    }
    _refresh();
  }

  @override
  Future<void> play() {
    final request = _request;
    return _serial(() async {
      if (request != _request || _selected == null || !_loaded) return;
      if (_frame.phase == PlaybackPhase.completed) {
        await _open(_selected!, Duration.zero);
      }
      await _play();
    });
  }

  Future<void> _play() async {
    if (!_loaded || _disposed) return;
    await _device.play().timeout(_commandLimit);
    _refresh();
  }

  @override
  Future<void> resume() => play();
  @override
  Future<void> pause() => _serial(() async {
    if (!_loaded) return;
    await _device.pause().timeout(_commandLimit);
    _refresh();
  });

  @override
  Future<void> stop() {
    ++_request;
    return _serial(() async {
      _loaded = false;
      _order = null;
      _queue = const [];
      _selected = null;
      await _device.stop().timeout(_commandLimit);
      _emit(PlaybackFrame(volume: _volume, speed: _speed));
    });
  }

  @override
  Future<void> seek(Duration position, {int? index}) => _serial(() async {
    final target = index ?? _selected;
    if (target == null || target < 0 || target >= _queue.length) return;
    if (!_loaded ||
        target != _selected ||
        _frame.phase == PlaybackPhase.completed) {
      final wasPlaying = _frame.playing;
      await _open(target, position);
      if (wasPlaying) await _play();
    } else {
      await _device
          .seek(boundedPosition(position, _frame.duration))
          .timeout(_commandLimit);
      _refresh();
    }
  });

  @override
  Future<void> next() => _step(1);
  @override
  Future<void> previous() => _step(-1);
  Future<void> _step(int amount, {bool keepPaused = false}) =>
      _serial(() async {
        if (_order == null || _selected == null) return;
        final start = !keepPaused || _frame.playing;
        await _open(_order!.step(_selected!, amount), Duration.zero);
        if (start) await _play();
      });

  Future<void> _stopForSession() => _serial(() async {
    if (!_loaded || _selected == null) return;
    await _device.pause().timeout(_commandLimit);
    await _open(_selected!, Duration.zero);
  });

  @override
  Future<void> setVolume(double volume) => _serial(() async {
    if (!volume.isFinite) return;
    final value = volume.clamp(0.0, 1.0);
    await _device.volume(value).timeout(_commandLimit);
    _volume = value;
    _settingsFrame();
  });

  @override
  Future<void> setPlaybackSpeed(double speed) => _serial(() async {
    if (!speed.isFinite) return;
    final value = speed.clamp(0.5, 2.0);
    await _device.speed(value).timeout(_commandLimit);
    _speed = value;
    _settingsFrame();
  });

  @override
  Future<void> setShuffle(bool value) => _serial(() async {
    if (_shuffle == value) return;
    _shuffle = value;
    if (_selected == null) return;
    _order = PlaybackOrder(_queue.length, _selected!, value);
    if (!_loaded || _queue.length == 1) return;
    final wasPlaying = _frame.playing;
    await _open(_selected!, _frame.position);
    if (wasPlaying) await _play();
  });

  @override
  Future<void> setRepeat(RepeatMode repeat) => _serial(() async {
    await _device.repeat(repeat).timeout(_commandLimit);
    _repeat = repeat;
    _settingsFrame();
  });

  @override
  Future<List<double>> equalizerFrequencies() async =>
      supportsEqualizer ? List.unmodifiable(_device.frequencies) : const [];

  @override
  Future<void> setEqualizerBand(int index, double gainDb) => _serial(() async {
    if (!gainDb.isFinite || index < 0 || index >= _device.frequencies.length) {
      throw ArgumentError('Invalid equalizer setting.');
    }
    await _device.gain(index, gainDb.clamp(-10.0, 10.0)).timeout(_commandLimit);
  }, nonfatal: true);

  @override
  bool get supportsCrossfade => _ready && _device is DesktopMixer;

  @override
  Future<void> setCrossfade(Duration duration) => _serial(() async {
    if (_device case DesktopMixer mixer) {
      final value = Duration(
        milliseconds: duration.inMilliseconds.clamp(0, 8000),
      );
      final switchModes =
          (mixer.crossfade == Duration.zero) != (value == Duration.zero);
      final wasPlaying = _frame.playing;
      final position = _frame.position;
      await mixer.configure(value).timeout(_commandLimit);
      if (switchModes && _loaded && _selected != null && _queue.length > 1) {
        await _open(_selected!, position);
        if (wasPlaying) await _play();
      }
    }
  });

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    ++_request;
    await _tail;
    await _initialization;
    _device.changed = null;
    _device.failed = null;
    await _mpris?.dispose();
    await _system?.detach();
    try {
      await _device.dispose().timeout(_commandLimit);
    } finally {
      await _frames.close();
    }
  }
}
