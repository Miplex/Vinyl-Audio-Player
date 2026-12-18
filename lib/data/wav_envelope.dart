import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// A bounded *sampled* energy envelope. We seek to the centre of each time
/// interval; no full PCM buffer, fades, generated waves or synthetic peaks.
List<double> wavEnvelope(File file) {
  final input = file.openSync();
  try {
    final size = input.lengthSync();
    if (size < 44) return const [];
    final header = input.readSync(12);
    if (String.fromCharCodes(header, 0, 4) != 'RIFF' ||
        String.fromCharCodes(header, 8, 12) != 'WAVE') {
      return const [];
    }

    int? format, channels, bits, frameSize, offset, length;
    var cursor = 12;
    for (var i = 0; cursor <= size - 8 && i < 1024; i++) {
      input.setPositionSync(cursor);
      final chunk = input.readSync(8);
      final count = ByteData.sublistView(chunk).getUint32(4, Endian.little);
      cursor += 8;
      if (count > size - cursor) return const [];
      switch (String.fromCharCodes(chunk, 0, 4)) {
        case 'fmt ':
          if (count < 16) return const [];
          final f = ByteData.sublistView(input.readSync(math.min(count, 40)));
          format = f.getUint16(0, Endian.little);
          if (format == 0xfffe && count >= 40) {
            format = f.getUint16(24, Endian.little);
          }
          channels = f.getUint16(2, Endian.little);
          frameSize = f.getUint16(12, Endian.little);
          bits = f.getUint16(14, Endian.little);
        case 'data':
          offset = cursor;
          length = count;
      }
      if (length != null && bits != null) break;
      cursor += count + (count & 1);
    }
    if (offset == null ||
        length == null ||
        channels == null ||
        bits == null ||
        channels < 1 ||
        channels > 32 ||
        frameSize == null ||
        frameSize != channels * (bits ~/ 8) ||
        !(format == 1 && const [8, 16, 24, 32].contains(bits) ||
            format == 3 && bits == 32)) {
      return const [];
    }
    final frames = length ~/ frameSize;
    final bins = math.min(96, frames);
    if (bins == 0) return const [];
    final count = math.min(384, frames ~/ bins);
    final result = <double>[];
    for (var i = 0; i < bins; i++) {
      final start = ((i + .5) * frames / bins - count / 2).round();
      input.setPositionSync(offset + start * frameSize);
      final data = ByteData.sublistView(input.readSync(frameSize * count));
      var energy = 0.0;
      for (var p = 0; p < data.lengthInBytes; p += bits ~/ 8) {
        final v = switch (bits) {
          8 => (data.getUint8(p) - 128) / 128,
          16 => data.getInt16(p, Endian.little) / 32768,
          24 =>
            (data.getUint16(p, Endian.little) + (data.getInt8(p + 2) << 16)) /
                8388608,
          _ =>
            format == 3
                ? data.getFloat32(p, Endian.little)
                : data.getInt32(p, Endian.little) / 2147483648,
        };
        if (v.isFinite) energy += v * v;
      }
      result.add(math.sqrt(energy / (count * channels)).clamp(0, 1).toDouble());
    }
    final peak = result.reduce(math.max);
    return peak > 0 ? [for (final value in result) value / peak] : result;
  } finally {
    input.closeSync();
  }
}
