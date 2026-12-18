import 'dart:async';
import 'dart:math';

import '../../contracts.dart';
import 'audio_transport.dart';
import 'desktop_transport.dart';

/// Optional desktop crossfade. At zero seconds this is a transparent wrapper
/// around a single libmpv playlist. When enabled, each of two reusable decks
/// holds at most one file. Only decoder progress advances the envelope.
class DesktopMixer extends AudioTransport {
  DesktopMixer({AudioTransport Function()? create})
    : _create = create ?? DesktopTransport.new;

  final AudioTransport Function() _create;
  late AudioTransport _main;
  AudioTransport? _spare;
  bool _initialized = false;
  List<Uri> _sources = const [];
  int _slot = 0;
  RepeatMode _mode = RepeatMode.off;
  double _level = 1, _rate = 1;
  final Map<int, double> _gains = {};
  Duration _duration = Duration.zero;
  bool _enabled = false;
  bool _running = false, _armed = false, _mixing = false, _queued = false;
  Object? _standbyError;
  double _progress = 0;

  /// Every deck switch is ordered with pause/stop/seek and OS commands.
  late Future<void> Function(Future<void> Function()) schedule;
  Duration get crossfade => _duration;

  @override
  Future<void> initialize() async {
    _main = _create();
    _initialized = true;
    await _main.initialize();
    _connect(_main);
  }

  void _connect(AudioTransport device) {
    device.changed = () {
      if (!identical(device, _main)) return;
      if (_enabled && _running && _next != null) {
        final frame = _main.snapshot;
        final eof = frame.phase == PlaybackPhase.completed;
        if (eof ||
            (frame.playing &&
                frame.duration > Duration.zero &&
                frame.duration - frame.position <=
                    (_duration + const Duration(seconds: 1)) * _rate)) {
          _enqueueAdvance();
        }
        // An outgoing EOF isn't the end of the queue.
        if (eof) return;
      }
      changed?.call();
    };
    device.failed = (error) {
      if (identical(device, _main)) {
        failed?.call(error);
      } else {
        _standbyError = error;
      }
    };
  }

  void _enqueueAdvance() {
    if (_queued) return;
    _queued = true;
    unawaited(
      schedule(() async {
        try {
          if (_running && _enabled && _next != null) await _advance();
        } finally {
          _queued = false;
        }
        // EOF may have arrived while the decoder was starting the second
        // deck, when notices were coalesced. Never lose this handoff.
        if (_running &&
            _enabled &&
            _next != null &&
            _main.snapshot.phase == PlaybackPhase.completed) {
          _enqueueAdvance();
        }
      }),
    );
  }

  int? get _next {
    if (_sources.length <= 1 || _mode == RepeatMode.one) return null;
    if (_slot + 1 < _sources.length) return _slot + 1;
    return _mode == RepeatMode.all ? 0 : null;
  }

  Future<void> _advance() async {
    final next = _next!;
    final back = _spare!;
    if (!_armed && _standbyError == null) {
      // Read ahead only near the boundary. A malformed next track is reported
      // at handover, not while its predecessor is still playing.
      try {
        await back.volume(0);
        await back.open([_sources[next]], 0, Duration.zero);
        await back.repeat(RepeatMode.off);
        _armed = true;
      } catch (error) {
        _standbyError = error;
      }
    }
    final old = _main.snapshot;
    final ended = old.phase == PlaybackPhase.completed;
    if (_standbyError != null) {
      if (ended) throw _standbyError!;
      if (_mixing) {
        await back.stop();
        _mixing = false;
        _progress = 0;
        await _main.volume(_level);
      }
      return;
    }
    final overlap = min(
      _duration.inMicroseconds * _rate,
      min(old.duration.inMicroseconds, back.snapshot.duration.inMicroseconds) /
          2,
    );
    final left = (old.duration - old.position).inMicroseconds;
    if (ended) {
      final outgoing = _main;
      _main = back;
      _spare = outgoing;
      _slot = next;
      _progress = 0;
      _armed = false;
      await _main.volume(_level);
      if (!_mixing) await _main.play();
      _mixing = false;
      await outgoing.stop();
      changed?.call();
      return;
    }
    if (!old.playing || overlap <= 0 || left >= overlap) return;
    if (!_mixing) {
      await back.play();
      _mixing = true;
    }
    _progress = (1 - left / overlap).clamp(0.0, 1.0);
    await _applyLevels();
  }

  Future<void> _applyLevels() async {
    // Equal-power sin/cos law for uncorrelated material. The knob always
    // represents the master volume, not the temporary gain of either deck.
    // libmpv maps its volume knob to the cube of the normalized amplitude,
    // hence the inverse cube root before writing the decoder's volume.
    final theta = _progress * pi / 2;
    await Future.wait([
      _main.volume(_level * pow(cos(theta), 1 / 3)),
      if (_mixing) _spare!.volume(_level * pow(sin(theta), 1 / 3)),
    ]);
  }

  Future<void> _cancelOverlap() async {
    if (_armed || _mixing || _standbyError != null) {
      await _spare?.stop();
    }
    _armed = false;
    _mixing = false;
    _standbyError = null;
    _progress = 0;
    await _main.volume(_level);
  }

  /// Switching from/to native playlist mode requires reloading once; the
  /// engine restores the selected queue index, playhead, and playback intent.
  Future<void> configure(Duration value) async {
    if (value == _duration) return;
    await _cancelOverlap();
    if (value > Duration.zero && _spare == null) {
      final spare = _create();
      try {
        await spare.initialize();
        await spare.volume(0);
        await spare.speed(_rate);
        for (final g in _gains.entries) {
          await spare.gain(g.key, g.value);
        }
        _spare = spare;
        _connect(spare);
      } catch (_) {
        await spare.dispose();
        rethrow;
      }
    } else if (value == Duration.zero) {
      await _spare?.dispose();
      _spare = null;
    }
    _duration = value;
  }

  @override
  Future<void> open(List<Uri> sources, int index, Duration position) async {
    _running = false;
    if (_enabled) await _cancelOverlap();
    _sources = sources;
    _slot = index;
    _enabled = _duration > Duration.zero && sources.length > 1;
    if (!_enabled) {
      await _main.open(sources, index, position);
    } else {
      await _main.open([sources[index]], 0, position);
    }
    await repeat(_mode);
  }

  @override
  PlaybackFrame get snapshot {
    final s = _main.snapshot;
    if (!_enabled) return s;
    return PlaybackFrame(
      phase: s.phase,
      index: _slot,
      position: s.position,
      duration: s.duration,
      buffered: s.buffered,
      playing: s.playing,
      buffering: s.buffering,
    );
  }

  @override
  Future<void> play() async {
    _running = true;
    await _main.play();
    if (_mixing) await _spare!.play();
  }

  @override
  Future<void> pause() async {
    _running = false;
    await _main.pause();
    if (_mixing) await _spare!.pause();
  }

  @override
  Future<void> stop() async {
    _running = false;
    await _main.stop();
    if (_enabled) await _cancelOverlap();
    _sources = const [];
    _enabled = false;
  }

  @override
  Future<void> seek(Duration position) async {
    if (_enabled) await _cancelOverlap();
    await _main.seek(position);
  }

  @override
  Future<void> volume(double value) async {
    _level = value;
    await _applyLevels();
  }

  @override
  Future<void> speed(double value) async {
    _rate = value;
    await _main.speed(value);
    await _spare?.speed(value);
  }

  @override
  Future<void> repeat(RepeatMode mode) async {
    if (_enabled && mode != _mode) await _cancelOverlap();
    _mode = mode;
    await _main.repeat(
      _enabled && mode != RepeatMode.one ? RepeatMode.off : mode,
    );
  }

  @override
  List<double> get frequencies => _main.frequencies;

  @override
  Future<void> gain(int band, double db) async {
    await _main.gain(band, db);
    await _spare?.gain(band, db);
    _gains[band] = db;
  }

  @override
  Future<void> dispose() async {
    _running = false;
    await super.dispose();
    if (_initialized) await _main.dispose();
    await _spare?.dispose();
    _spare = null;
  }
}
