import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart' as mpv;

import '../../contracts.dart';
import 'audio_transport.dart';

/// One libmpv instance handles a playlist on Linux or Windows. No audio or
/// video is sent to a server, and artwork never opens a video surface.
class DesktopTransport extends AudioTransport {
  DesktopTransport({this.testAudioDriver});
  final String? testAudioDriver;
  late final mpv.Player _player;
  bool _started = false;
  mpv.NativePlayer get _native => _player.platform! as mpv.NativePlayer;

  @override
  Future<void> initialize() async {
    mpv.MediaKit.ensureInitialized();
    _player = mpv.Player(
      configuration: const mpv.PlayerConfiguration(
        title: 'Vinyl Audio Player',
        bufferSize: 8 * 1024 * 1024,
        protocolWhitelist: ['file'],
      ),
    );
    _started = true;
    // Do not fetch auxiliary files or process references from a media file.
    for (final option in <String, String>{
      'vid': 'no',
      'sub-auto': 'no',
      'audio-file-auto': 'no',
      'demuxer': 'lavf',
      'access-references': 'no',
      'ytdl': 'no',
      'cache-on-disk': 'no',
      'gapless-audio': 'weak',
      'ao': ?testAudioDriver,
    }.entries) {
      await _native.setProperty(option.key, option.value);
    }
    final stream = _player.stream;
    void notify(dynamic _) => changed?.call();
    subscriptions.addAll([
      stream.playing.listen(notify),
      stream.buffering.listen(notify),
      stream.completed.listen(notify),
      stream.playlist.listen(notify),
      stream.duration.listen(notify),
      stream.position.listen(notify),
      stream.error.listen((e) {
        _startupError ??= e;
        failed?.call(e);
      }),
    ]);
  }

  String? _startupError;
  @override
  Future<void> open(List<Uri> sources, int index, Duration position) async {
    _startupError = null;
    final items = sources
        .map((uri) => mpv.Media(uri.toFilePath()))
        .toList(growable: false);
    // Player.open normally delegates to a temporary M3U and loadlist. The
    // local-only policy also disables *that* form of playlist indirection.
    // Append each verified path as a single argv element to a paused deck.
    // media_kit exposes current for its native playlist-playing-pos observer.
    await _player.stop();
    await _player.pause();
    _native.current = items;
    for (final source in sources) {
      final path = source.toFilePath();
      await _native.command([
        'loadfile',
        Platform.isWindows ? r'\\?\' + path : path,
        'append',
      ]);
    }
    await _native.setProperty('playlist-pos', index.toString());
    // open() returns after queueing commands, before libmpv verifies the audio
    // stream. Check both the target index and the decoded stream parameters.
    // The engine also bounds the whole operation if the native call stalls.
    final clock = Stopwatch()..start();
    while (true) {
      if (_startupError != null) throw AudioFailure(_startupError!);
      final state = _player.state;
      if (state.playlist.index == index &&
          state.audioParams.sampleRate != null) {
        break;
      }
      if (clock.elapsed > const Duration(seconds: 5)) {
        throw const AudioFailure(
          'Cannot decode this file. Check the format or audio output device.',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (position > Duration.zero) {
      await seek(boundedPosition(position, _player.state.duration));
    }
  }

  @override
  PlaybackFrame get snapshot {
    final s = _player.state;
    return PlaybackFrame(
      index: s.playlist.medias.isEmpty ? null : s.playlist.index,
      phase: s.completed ? PlaybackPhase.completed : PlaybackPhase.ready,
      position: s.position,
      duration: s.duration,
      buffered: s.buffer,
      playing: s.playing && !s.completed,
      buffering: s.buffering && s.playing && !s.completed,
    );
  }

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> stop() async {
    if (_started) await _player.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    final slot = _player.state.playlist.index;
    await _player.seek(position);
    // mpv acknowledges a seek before emitting the new position. While paused,
    // wait briefly for that event so a subsequent shuffle retains the playhead.
    if (_player.state.playing) return;
    final clock = Stopwatch()..start();
    while ((_player.state.position - position).abs().inMilliseconds > 60 &&
        _player.state.playlist.index == slot &&
        !_player.state.completed &&
        clock.elapsedMilliseconds < 250) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  @override
  Future<void> volume(double value) => _player.setVolume(value * 100);
  @override
  Future<void> speed(double value) => _player.setRate(value);
  @override
  Future<void> repeat(RepeatMode mode) =>
      _player.setPlaylistMode(switch (mode) {
        RepeatMode.one => mpv.PlaylistMode.single,
        RepeatMode.all => mpv.PlaylistMode.loop,
        RepeatMode.off => mpv.PlaylistMode.none,
      });

  static const _bands = <double>[60, 230, 910, 3600, 14000];
  final _gains = List<double>.filled(_bands.length, 0);
  @override
  List<double> get frequencies => _bands;

  @override
  Future<void> gain(int band, double db) async {
    final gains = [..._gains]..[band] = db;
    final filters = <String>[
      for (var i = 0; i < gains.length; i++)
        if (gains[i] != 0)
          'equalizer=f=${_bands[i].round()}:width_type=o:width=1.4:g=${gains[i].toStringAsFixed(2)}',
    ];
    final graph = filters.isEmpty ? '' : 'lavfi=[${filters.join(',')}]';
    final oldGraph = await _native.getProperty('af');
    await _native.setProperty('af', graph);
    final active = await _native.getProperty('af');
    if (filters.isNotEmpty && !active.contains('equalizer')) {
      await _native.setProperty('af', oldGraph);
      throw const AudioFailure(
        'This installation of libmpv lacks equalizer support.',
      );
    }
    _gains[band] = db;
  }

  @override
  Future<void> dispose() async {
    await super.dispose();
    if (_started) await _player.dispose();
  }
}
