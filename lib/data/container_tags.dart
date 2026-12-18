import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Complement the generic desktop reader with bounded, read-only probes of
/// ASF headers, ADTS frame lengths and the ALAC sample description. These
/// probes never interpret references to other files or modify the source.
void supplementTags(File file, String extension, Map<String, Object?> tags) {
  if (extension != '.aac' &&
      extension != '.wma' &&
      !(tags['sampleRate'] == null &&
          const {'.alac', '.m4a', '.m4b', '.mp4'}.contains(extension))) {
    return;
  }
  final input = file.openSync();
  try {
    switch (extension) {
      case '.wma':
        _asf(input, tags);
      case '.aac':
        _adts(input, tags);
      default:
        tags['sampleRate'] = _alac(input);
    }
  } on Object {
    // Malformed or unfamiliar metadata must not disable the filename fallback.
  } finally {
    input.closeSync();
  }
}

void _asf(RandomAccessFile input, Map<String, Object?> tags) {
  const le = Endian.little;
  final header = ByteData.sublistView(input.readSync(30));
  if (header.getUint32(0, le) != 0x75b22630) return;
  final n = header.getUint64(16, le);
  if (n < 30 || n > 8 * 1024 * 1024 || n > input.lengthSync()) return;
  final bytes = input.readSync(n - 30);
  final data = ByteData.sublistView(bytes);
  var pos = 0;
  final count = math.min(header.getUint32(24, le), 2048);
  for (var i = 0; i < count && pos + 24 <= bytes.length; i++) {
    final type = data.getUint32(pos, le);
    final length = data.getUint64(pos + 16, le);
    if (length < 24 || length > bytes.length - pos) return;
    final item = ByteData.sublistView(bytes, pos + 24, pos + length);
    pos += length;
    switch (type) {
      case 0x8cabdca1 when item.lengthInBytes >= 80: // File Properties
        tags['duration'] =
            item.getUint64(40, le) ~/ 10000 - item.getUint64(56, le);
      case 0xb7dc0791 when item.lengthInBytes >= 66: // Audio WAVEFORMATEX
        if (item.getUint32(0, le) == 0xf8699e40) {
          tags['sampleRate'] = item.getUint32(58, le);
          tags['bitrate'] = item.getUint32(62, le) * 8;
        }
      case 0x75b22633 when item.lengthInBytes >= 10: // Content Description
        final text = item.getUint16(0, le);
        tags['title'] = _wide(item, 10, text);
        tags['artist'] = _wide(item, 10 + text, item.getUint16(2, le));
      case 0xd2d0a440 when item.lengthInBytes >= 2:
        _extendedContent(item, tags);
    }
  }
}

String _wide(ByteData input, int pos, int n) {
  if (n.isOdd || n > 8192 || pos + n > input.lengthInBytes) return '';
  final text = StringBuffer();
  for (var i = pos; i < pos + n; i += 2) {
    final c = input.getUint16(i, Endian.little);
    if (c == 0) break;
    text.writeCharCode(c);
  }
  return text.toString();
}

void _extendedContent(ByteData item, Map<String, Object?> tags) {
  const le = Endian.little;
  const fields = {
    'title': 'title',
    'author': 'artist',
    'wm/albumtitle': 'album',
    'wm/genre': 'genre',
    'wm/year': 'year',
    'date': 'year',
  };
  var pos = 2;
  final count = math.min(item.getUint16(0, le), 512);
  for (var i = 0; i < count && pos + 6 <= item.lengthInBytes; i++) {
    final nameLength = item.getUint16(pos, le);
    final name = _wide(item, pos + 2, nameLength).toLowerCase();
    pos += 2 + nameLength;
    if (pos + 4 > item.lengthInBytes) return;
    final type = item.getUint16(pos, le);
    final n = item.getUint16(pos + 2, le);
    pos += 4;
    if (pos + n > item.lengthInBytes) return;
    final field = fields[name];
    if (type == 0 && field != null) tags[field] = _wide(item, pos, n);
    if (type == 1 && name == 'wm/picture' && n >= 9) {
      final size = item.getUint32(pos + 1, le);
      if (size > 0 && size <= n - 9) {
        tags['art'] = Uint8List.sublistView(item, pos + n - size, pos + n);
      }
    }
    pos += n;
  }
}

void _adts(RandomAccessFile input, Map<String, Object?> tags) {
  const rates = [
    96000,
    88200,
    64000,
    48000,
    44100,
    32000,
    24000,
    22050,
    16000,
    12000,
    11025,
    8000,
    7350,
  ];
  final size = input.lengthSync();
  var pos = 0, samples = 0, rate = 0, frames = 0;
  final start = input.readSync(10);
  if (start.length == 10 && String.fromCharCodes(start, 0, 3) == 'ID3') {
    var length = 0;
    for (final b in start.skip(6)) {
      if (b > 127) return;
      length = (length << 7) | b;
    }
    pos = 10 + length;
  }
  final first = pos;
  while (pos + 7 <= size && frames < 1000000) {
    input.setPositionSync(pos);
    final b = input.readSync(math.min(65536, size - pos));
    if (b.length < 7) return;
    var k = 0;
    while (k + 7 <= b.length) {
      if (b[k] != 0xff || (b[k + 1] & 0xf6) != 0xf0) return;
      final idx = (b[k + 2] >> 2) & 15;
      if (idx >= rates.length || (rate != 0 && rate != rates[idx])) return;
      final length = ((b[k + 3] & 3) << 11) | (b[k + 4] << 3) | (b[k + 5] >> 5);
      if (length < 7 || length > size - pos - k) return;
      rate = rates[idx];
      samples += 1024 * (1 + (b[k + 6] & 3));
      k += length;
      frames++;
    }
    pos += k;
  }
  if (rate > 0 && pos == size) {
    tags['sampleRate'] = rate;
    tags['duration'] = (samples * 1000 / rate).round();
    tags['bitrate'] = ((pos - first) * 8 * rate / samples).round();
  }
}

int? _alac(RandomAccessFile input) {
  const levels = ['moov', 'trak', 'mdia', 'minf', 'stbl', 'stsd'];
  var budget = 2048;
  int? inspect(int start, int limit, int depth) {
    while (start + 8 <= limit && --budget >= 0) {
      input.setPositionSync(start);
      final bytes = input.readSync(8);
      final size = ByteData.sublistView(bytes).getUint32(0);
      if (size < 8 || size > limit - start) return null;
      if (String.fromCharCodes(bytes, 4) == levels[depth]) {
        if (depth + 1 < levels.length) {
          final rate = inspect(start + 8, start + size, depth + 1);
          if (rate != null) return rate;
        } else if (size >= 52) {
          input.setPositionSync(start + 16); // first audio sample description
          final box = input.readSync(math.min(72, size - 16));
          final data = ByteData.sublistView(box);
          if (String.fromCharCodes(box, 4, 8) == 'alac' &&
              data.getUint32(0) >= 36) {
            if (box.length >= 72 &&
                String.fromCharCodes(box, 40, 44) == 'alac') {
              return data.getUint32(68); // ALACSpecificConfig.sampleRate
            }
            return data.getUint16(32);
          }
        }
      }
      start += size;
    }
    return null;
  }

  return inspect(0, input.lengthSync(), 0);
}
