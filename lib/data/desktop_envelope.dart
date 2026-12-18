import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'wav_envelope.dart';

// Single active request. A quick change of song supersedes an in-flight
// decoder; the player itself never waits for the visualization.
Process? _decoder;
int _generation = 0;

void cancelDesktopEnvelope() {
  _generation++;
  _decoder?.kill(ProcessSignal.sigkill);
  _decoder = null;
}

Future<String?> _executable() async {
  // Never let Windows search the current working directory for a binary.
  final path = Platform.environment['PATH'] ?? '';
  for (final dir in path.split(Platform.isWindows ? ';' : ':')) {
    if (!p.isAbsolute(dir) || p.equals(dir, Directory.current.path)) continue;
    final executable = File(
      p.join(dir, Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg'),
    );
    if (await executable.exists()) return executable.path;
  }
  return null;
}

const _demuxer = {
  '.mp3': 'mp3',
  '.flac': 'flac',
  '.wav': 'wav',
  '.aif': 'aiff',
  '.aiff': 'aiff',
  '.aifc': 'aiff',
  '.ogg': 'ogg',
  '.oga': 'ogg',
  '.opus': 'ogg',
  '.aac': 'aac',
  '.m4a': 'mov',
  '.mp4': 'mov',
  '.m4b': 'mov',
  '.alac': 'mov',
  '.ape': 'ape',
  '.wma': 'asf',
  '.webm': 'matroska',
};

/// Optional real-wave extraction for the *currently selected* local file.
/// Clear fallback if FFmpeg isn't installed or the analysis exceeds its
/// budget; the UI still offers its ordinary seek slider. No shell, URLs,
/// external playlists, private file uploads, or bundled FFmpeg.
Future<List<double>> desktopEnvelope(String uri) async {
  cancelDesktopEnvelope();
  final generation = _generation;
  if (!Platform.isLinux && !Platform.isWindows) return const [];
  Process? process;
  Timer? timeout;
  try {
    final location = Uri.parse(uri);
    if (!location.isScheme('file') || location.host.isNotEmpty) return const [];
    final file = File.fromUri(location);
    final ext = p.extension(file.path).toLowerCase();
    final demux = _demuxer[ext];
    if (!p.isAbsolute(file.path) || demux == null) return const [];
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file || stat.size <= 0) {
      return const [];
    }
    if (ext == '.wav') {
      final sampled = await _pcm(file);
      if (sampled.isNotEmpty) return sampled;
    }
    if (stat.size > 256 * 1024 * 1024) return const [];
    await Future<void>.delayed(const Duration(milliseconds: 240));
    if (generation != _generation) return const [];
    final binary = await _executable();
    if (binary == null || generation != _generation) return const [];
    process = await Process.start(binary, [
      '-nostdin', '-v', 'error', '-threads', '1', '-filter_threads', '1',
      '-max_alloc',
      '16777216',
      '-probesize',
      '2M',
      '-analyzeduration',
      '3000000',
      '-protocol_whitelist', 'file', '-f', demux,
      if (demux == 'mov') ...['-enable_drefs', '0', '-use_absolute_path', '0'],
      '-i', file.path, '-map', '0:a:0', '-vn', '-sn', '-dn',
      // Rectify *before* downsampling, so high notes contribute energy too.
      '-af', 'aformat=channel_layouts=mono,aeval=abs(val(0)),aresample=400',
      '-f', 's16le', '-c:a', 'pcm_s16le', 'pipe:1',
    ], runInShell: false);
    if (generation != _generation) return const [];
    _decoder = process;
    final active = process;
    timeout = Timer(
      const Duration(seconds: 8),
      () => active.kill(ProcessSignal.sigkill),
    );
    final errors = process.stderr.drain<void>();
    final samples = BytesBuilder(copy: false);
    await for (final bytes in process.stdout) {
      if (samples.length + bytes.length > 30 * 60 * 400 * 2) return const [];
      samples.add(bytes);
    }
    await errors;
    if (await process.exitCode != 0 || generation != _generation) {
      return const [];
    }
    process = null;
    return _bins(samples.takeBytes());
  } on Object {
    return const [];
  } finally {
    timeout?.cancel();
    process?.kill(ProcessSignal.sigkill);
    if (generation == _generation) _decoder = null;
  }
}

Future<List<double>> _pcm(File file) => Isolate.run(() => wavEnvelope(file));

Future<List<double>> _bins(Uint8List bytes) => Isolate.run(() {
  final values = ByteData.sublistView(bytes);
  final samples = bytes.length ~/ 2;
  final bins = math.min(samples, 96);
  if (bins == 0) return const <double>[];
  final peaks = <double>[];
  for (var i = 0; i < bins; i++) {
    var peak = 0;
    final stop = (i + 1) * samples ~/ bins;
    for (var j = i * samples ~/ bins; j < stop; j++) {
      peak = math.max(peak, values.getInt16(j * 2, Endian.little).abs());
    }
    peaks.add(peak.toDouble());
  }
  final highest = peaks.reduce(math.max);
  return highest > 0 ? [for (final value in peaks) value / highest] : peaks;
}, debugName: 'vinyl-envelope');
