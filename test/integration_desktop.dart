// Native Linux integration probe. The runner (scripts/qa_linux_audio.py)
// creates one private virtual output and ten known test signals. This target
// intentionally is not part of flutter test: it needs a real Flutter process,
// libmpv, D-Bus and a PulseAudio monitor.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dbus/dbus.dart';
import 'package:flutter/widgets.dart' hide RepeatMode;
import 'package:vinyl_audio_player/contracts.dart';
import 'package:vinyl_audio_player/platform/audio/native_audio_engine.dart';

const _wait = Duration(seconds: 6);

void _check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

typedef _Tone = ({Track track, int hz, String codec});

/// Verify actual sink PCM, not only timestamps. 100 ms windows at 48 kHz;
/// a Goertzel detector at the *expected* frequency rejects unrelated sound.
class _Capture {
  final Process _capture;
  final _samples = <int>[];
  int _offset = 0;
  int _frequency = 0;
  double _coefficient = 0;
  int _peak = 0;
  double _purity = 0;
  int _consecutive = 0;
  int _silent = 0;
  double _amplitude = 0;
  final _mixedPower = <double>[];
  // The two lossless test tones selected for the mix check are 360/420 Hz.
  final _otherCoefficient = 2 * cos(2 * pi * 420 / 48000);
  _Capture(this._capture) {
    _capture.stdout.listen((bytes) {
      _samples.addAll(bytes);
      const window = 4800;
      while (_samples.length - _offset >= 2 * window) {
        var prev = 0.0, older = 0.0, energy = 0.0;
        var prev2 = 0.0, older2 = 0.0;
        var peak = 0;
        for (int i = 0; i < window; i++) {
          final s = (_samples[_offset] | (_samples[_offset + 1] << 8)).toSigned(
            16,
          );
          _offset += 2;
          final y = s + _coefficient * prev - older;
          older = prev;
          prev = y;
          if (_frequency == 360) {
            final y2 = s + _otherCoefficient * prev2 - older2;
            older2 = prev2;
            prev2 = y2;
          }
          energy += s * s;
          peak = max(peak, s.abs());
        }
        _peak = peak;
        final power = prev * prev + older * older - _coefficient * prev * older;
        _amplitude = 2 * sqrt(max(0, power)) / window;
        if (_frequency == 360) {
          final other =
              prev2 * prev2 +
              older2 * older2 -
              _otherCoefficient * prev2 * older2;
          final amp2 = 2 * sqrt(max(0, other)) / window;
          if (_amplitude > 300 && amp2 > 300) {
            _mixedPower.add(sqrt(_amplitude * _amplitude + amp2 * amp2));
          }
        }
        _purity = energy == 0 ? 0 : 2 * power / (window * energy);
        _consecutive = _purity > 0.85 && _amplitude > 40 ? _consecutive + 1 : 0;
        _silent = peak < 8 ? _silent + 1 : 0;
      }
      if (_offset > 96000) {
        _samples.removeRange(0, _offset);
        _offset = 0;
      }
    });
    _capture.stderr.transform(utf8.decoder).listen(stderr.write);
  }

  static Future<_Capture> start() async {
    _check(
      Platform.environment['PULSE_SINK'] == 'vinylqa',
      'Need private sink',
    );
    return _Capture(
      await Process.start('parec', [
        '--raw',
        '--device=vinylqa.monitor',
        '--format=s16le',
        '--channels=1',
        '--rate=48000',
        '--latency-msec=30',
      ]),
    );
  }

  Future<double> tone(int hz) async {
    _frequency = hz;
    _coefficient = 2 * cos(2 * pi * hz / 48000);
    _consecutive = 0;
    final elapsed = Stopwatch()..start();
    while (_consecutive < 2) {
      if (elapsed.elapsed > const Duration(seconds: 4)) {
        throw StateError('No $_frequency Hz PCM: peak $_peak purity $_purity');
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return _amplitude;
  }

  Future<void> silent() async {
    _silent = 0;
    final elapsed = Stopwatch()..start();
    while (_silent < 2) {
      _check(elapsed.elapsed < _wait, 'No silence detected, peak $_peak');
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
  }

  Future<void> stop() async {
    _capture.kill();
    await _capture.exitCode.timeout(_wait);
  }
}

final AudioEngine _engine = NativeAudioEngine();
PlaybackFrame get _frame => _engine.current;
String get _detail =>
    '${_frame.phase} index=${_frame.index} '
    'playing=${_frame.playing} position=${_frame.position} '
    'duration=${_frame.duration} error=${_frame.error}';

Future<void> _until(String name, bool Function(PlaybackFrame) condition) async {
  final elapsed = Stopwatch()..start();
  while (!condition(_frame)) {
    if (elapsed.elapsed > _wait || _frame.phase == PlaybackPhase.error) {
      throw StateError('$name: $_detail');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

late _Capture _sink;
late List<_Tone> _tones;
List<Track> get _shortList => _tones.take(3).map((v) => v.track).toList();

Future<void> _load(
  List<Track> tracks, {
  int index = 0,
  Duration position = Duration.zero,
}) async {
  await _engine.load(tracks, index: index, position: position);
  await _until(
    'ready but paused',
    (f) =>
        f.index == index &&
        !f.playing &&
        f.phase == PlaybackPhase.ready &&
        (f.duration.inMilliseconds - 6000).abs() < 600,
  );
}

Future<void> _playing(int index) => _until(
  'playback advancing on track $index',
  (f) =>
      f.playing &&
      !f.buffering &&
      f.index == index &&
      f.position.inMilliseconds > 100,
);

Future<void> _verifyTransport() async {
  await _load(_shortList, index: 1, position: const Duration(seconds: 1));
  await _until(
    'initial offset',
    (f) => (f.position.inMilliseconds - 1000).abs() < 200,
  );
  await _engine.play();
  await _playing(1);
  await _sink.tone(_tones[1].hz);
  await _engine.pause();
  await _until('pause', (f) => !f.playing);
  await _sink.silent();
  final paused = _frame.position;
  await Future<void>.delayed(const Duration(milliseconds: 220));
  _check(
    (_frame.position - paused).abs().inMilliseconds < 100,
    'Position moved after pause',
  );
  await _engine.seek(const Duration(seconds: 3));
  await _until(
    'seek',
    (f) => (f.position.inMilliseconds - 3000).abs() < 200 && !f.playing,
  );
  await _engine.resume();
  await _until('resume', (f) => f.playing && f.position.inMilliseconds > 3120);
  await _sink.tone(_tones[1].hz);
  await _engine.next();
  await _playing(2);
  await _sink.tone(_tones[2].hz);
  await _engine.previous();
  await _playing(1);
  await _sink.tone(_tones[1].hz);
  await _engine.stop();
  await _until('stop', (f) => !f.playing);
  await _sink.silent();
}

Future<void> _verifyDsp() async {
  await _load([_tones.last.track]);
  await _engine.play();
  await _playing(0);
  final reference = await _sink.tone(_tones.last.hz);
  await _engine.setVolume(.5);
  await _until('volume', (f) => f.volume == .5);
  await Future<void>.delayed(const Duration(milliseconds: 400));
  final quieter = await _sink.tone(_tones.last.hz);
  _check(
    quieter < .8 * reference && quieter > .05 * reference,
    'Volume did not reduce amplitude: $quieter/$reference',
  );
  _check(_engine.supportsEqualizer, 'EQ unavailable');
  final bands = await _engine.equalizerFrequencies();
  final i = bands.indexWhere((v) => (v - _tones.last.hz).abs() < 120);
  _check(i >= 0, 'No EQ band near test frequency: $bands');
  await _engine.setEqualizerBand(i, -8);
  await Future<void>.delayed(const Duration(milliseconds: 400));
  final filtered = await _sink.tone(_tones.last.hz);
  _check(
    filtered < quieter * .75,
    'EQ signal attenuation too small: $filtered/$quieter',
  );
  stdout.writeln(
    'PCM amplitudes ${_tones.last.hz} Hz: ${reference.round()} -> ${quieter.round()} -> ${filtered.round()}',
  );
  await _engine.setEqualizerBand(i, 0);
  await _engine.setVolume(1);
  await _engine.seek(Duration.zero);
  await _engine.setPlaybackSpeed(1.5);
  await _until(
    'rate',
    (f) => f.speed == 1.5 && f.position.inMilliseconds < 700,
  );
  final elapsed = Stopwatch()..start();
  final start = _frame.position;
  await Future<void>.delayed(const Duration(milliseconds: 1300));
  final speed =
      (_frame.position - start).inMilliseconds / elapsed.elapsedMilliseconds;
  _check((speed - 1.5).abs() < .35, 'Playback speed $speed vs 1.5');
  await _engine.setPlaybackSpeed(1);
}

Future<void> _verifyCrossfade() async {
  final mixer = _engine as CrossfadeControl;
  _check(mixer.supportsCrossfade, 'No crossfade on Linux');
  await _engine.stop();
  await mixer.setCrossfade(const Duration(seconds: 2));
  try {
    await _load([_tones[1].track, _tones[2].track]);
    await _engine.play();
    await _playing(0);
    final amplitude = await _sink.tone(360);
    _sink._mixedPower.clear();
    await Future<void>.delayed(const Duration(seconds: 2));
    await _until('crossfade handover', (f) => f.index == 1 && f.playing);
    final at = _frame.position;
    await _sink.tone(420);
    final windows = _sink._mixedPower;
    _check(
      at.inMilliseconds > 600 && windows.length >= 4,
      'No actual overlapping audio: ${windows.length} mixed windows, handover at $at',
    );
    final powers = windows.map((a) => a / amplitude);
    stdout.writeln(
      'Crossfade 360/420 Hz: ${windows.length} mixed 100ms windows; '
      'relative amplitude ${powers.reduce(min).toStringAsFixed(2)}'
      '–${powers.reduce(max).toStringAsFixed(2)}; handover at ${at.inMilliseconds}ms',
    );
    // A naive sine/cosine envelope on a cubic volume knob dips to 50%.
    _check(powers.reduce(min) > 0.7, 'Excessive dip during overlap');
  } finally {
    await _engine.stop();
    await mixer.setCrossfade(Duration.zero);
  }
}

Future<void> _verifyOrder() async {
  await _load(_shortList, index: 1);
  await _engine.setShuffle(true);
  await _engine.play();
  await _playing(1);
  final seen = {1};
  for (var i = 0; i < 2; i++) {
    await _engine.next();
    await _until(
      'next unique shuffled index',
      (f) => f.playing && f.index != null && !seen.contains(f.index),
    );
    seen.add(_frame.index!);
    await _sink.tone(_tones[_frame.index!].hz);
  }
  _check(seen.length == 3, 'Invalid shuffle permutation');
  await _engine.setShuffle(false);
  await _load(_shortList, index: 2);
  await _engine.setRepeat(RepeatMode.one);
  await _engine.seek(const Duration(milliseconds: 5300));
  await _until('near end', (f) => f.position.inSeconds >= 5);
  await _engine.play();
  await _until(
    'repeat one',
    (f) => f.playing && f.position.inMilliseconds < 1200 && f.index == 2,
  );
  await _sink.tone(_tones[2].hz);
  await _engine.setRepeat(RepeatMode.all);
  await _engine.seek(const Duration(milliseconds: 5300));
  await _until('repeat all', (f) => f.playing && f.index == 0);
  await _sink.tone(_tones[0].hz);
  await _engine.setRepeat(RepeatMode.off);
  await _engine.seek(const Duration(milliseconds: 5300), index: 2);
  await _until(
    'completed',
    (f) => !f.playing && f.phase == PlaybackPhase.completed,
  );
}

Future<void> _verifyBus() async {
  await _load(_shortList);
  final client = DBusClient.session();
  try {
    const iface = 'org.mpris.MediaPlayer2.Player';
    final name = 'org.mpris.MediaPlayer2.Vinyl.instance$pid';
    _check(
      (await client.listNames()).contains(name),
      'No MPRIS bus registration',
    );
    final player = DBusRemoteObject(
      client,
      name: name,
      path: DBusObjectPath('/org/mpris/MediaPlayer2'),
    );
    final props = await player.getAllProperties(iface);
    final metadata = props['Metadata']!.asStringVariantDict();
    _check(
      metadata['xesam:title']!.asString() == _tones.first.track.title,
      'Bad MPRIS title',
    );
    _check(
      !metadata.containsKey('xesam:url'),
      'Unexpected file URL in MPRIS data',
    );
    await player.callMethod(iface, 'Play', []);
    await _playing(0);
    await _sink.tone(_tones.first.hz);
    _check(
      (await player.getProperty(iface, 'PlaybackStatus')).asString() ==
          'Playing',
      'Bad playing status',
    );
    await player.callMethod(iface, 'Pause', []);
    await _until('bus pause', (f) => !f.playing);
    await player.callMethod(iface, 'SetPosition', [
      metadata['mpris:trackid']!,
      const DBusInt64(2200000),
    ]);
    await _until(
      'bus seek',
      (f) => (f.position.inMilliseconds - 2200).abs() < 180,
    );
    await player.callMethod(iface, 'PlayPause', []);
    await _playing(0);
    await player.callMethod(iface, 'Next', []);
    await _playing(1);
    await _sink.tone(_tones[1].hz);
    await player.callMethod(iface, 'Previous', []);
    await _playing(0);
    await player.callMethod(iface, 'Stop', []);
    await _until(
      'bus stop',
      (f) => !f.playing && f.index == 0 && f.position.inMilliseconds < 200,
    );
    final stopped = await player.getAllProperties(iface);
    _check(
      stopped['PlaybackStatus']!.asString() == 'Stopped' &&
          stopped['Metadata']!
                  .asStringVariantDict()['xesam:title']!
                  .asString() ==
              _tones.first.track.title,
      'Bad MPRIS stop status or retained title',
    );
    await player.callMethod(iface, 'Play', []);
    await _playing(0);
    await _sink.tone(_tones.first.hz);
    await player.callMethod(iface, 'Pause', []);
    await _until('pause after restart', (f) => !f.playing);
    await player.callMethod(iface, 'Next', []);
    await _until('next while paused', (f) => f.index == 1 && !f.playing);
    await _sink.silent();
    await player.callMethod(iface, 'Previous', []);
    await _until('previous while paused', (f) => f.index == 0 && !f.playing);
    await _sink.silent();
  } finally {
    await client.close();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  var failures = 0;
  var checks = 0;
  Future<void> check(String label, Future<void> Function() task) async {
    checks++;
    try {
      await task().timeout(const Duration(seconds: 24));
      stdout.writeln('PASS $label');
    } catch (error, trace) {
      failures++;
      stderr.writeln('FAIL $label: $error; $_detail\n$trace');
      await _engine.stop();
    }
  }

  try {
    final dir = Platform.environment['VINYL_FIXTURES']!;
    final entries =
        jsonDecode(await File('$dir/manifest.json').readAsString()) as List;
    _tones = entries.map((row) {
      final file = row['file'] as String;
      final hz = row['hz'] as int;
      final uri = File('$dir/$file').uri.toString();
      return (
        track: Track(
          id: file,
          uri: uri,
          title: 'Probe $hz Hz',
          artist: 'Vinyl QA',
        ),
        hz: hz,
        codec: row['codec'] as String,
      );
    }).toList();
    _check(_tones.length == 10, 'Incomplete fixtures');
    _sink = await _Capture.start();
    try {
      await _engine.initialize().timeout(const Duration(seconds: 12));
      for (final test in _tones) {
        await check(
          '${test.codec} (${test.track.id}) / ${test.hz} Hz',
          () async {
            await _load([test.track]);
            await _engine.play();
            await _playing(0);
            await _sink.tone(test.hz);
            await _engine.pause();
          },
        );
      }
      await check(
        'initial offset, pause/silence, seek, resume, next/previous, stop',
        _verifyTransport,
      );
      await check(
        'shuffle, repeat-one, repeat-all, end-of-queue',
        _verifyOrder,
      );
      await check('MPRIS registration, metadata, transport, seek', _verifyBus);
      await check('volume, equalizer and speed', _verifyDsp);
      await check('crossfade mixed PCM and handover', _verifyCrossfade);
      for (final bad in ['missing.mp3', 'corrupt.mp3']) {
        await check('$bad reports an error and recovers', () async {
          await _engine.load([
            Track(id: bad, uri: File('$dir/$bad').uri.toString(), title: bad),
          ]);
          await _until(
            'error state',
            (f) =>
                f.phase == PlaybackPhase.error && f.error != null && !f.playing,
          );
          await _load([_tones[1].track]);
          await _engine.play();
          await _playing(0);
          await _sink.tone(_tones[1].hz);
        });
      }
    } finally {
      await _engine.dispose().timeout(_wait);
      await _sink.stop();
    }
    stdout.writeln('${checks - failures}/$checks native Linux checks passed');
    exit(failures == 0 ? 0 : 1);
  } catch (error, trace) {
    stderr.writeln('Probe setup/teardown failed: $error\n$trace');
    exit(2);
  }
}
