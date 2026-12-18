import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../contracts.dart';
import 'wav_envelope.dart';
import 'container_tags.dart';

const audioExtensions = {
  'mp3',
  'wav',
  'flac',
  'aac',
  'm4a',
  'ogg',
  'opus',
  'wma',
  'aif',
  'aiff',
  'alac',
  'm4b',
  'oga',
  'mp4',
  'webm',
  'ape',
  'aifc',
};

bool supportedName(String name) {
  final ext = p.extension(name);
  return ext.isNotEmpty &&
      audioExtensions.contains(ext.substring(1).toLowerCase());
}

String digestOf(String text) => sha256.convert(utf8.encode(text)).toString();

/// Common candidate across filesystem enumeration and persisted SAF grants.
/// `identity` on Android is provider + document ID, independent of tree root.
class MediaEntry {
  MediaEntry(this.uri, this.name, this.size, this.modified, {this.identity});

  factory MediaEntry.android(Map<Object?, Object?> item) {
    final uri = item['uri'] as String;
    if (!uri.startsWith('content://')) {
      throw const FormatException('Expected a document provider URI');
    }
    return MediaEntry(
      uri,
      item['name'] as String,
      (item['size'] as num?)?.toInt() ?? -1,
      (item['modified'] as num?)?.toInt() ?? 0,
      identity: item['identity'] as String? ?? uri,
    );
  }
  final String uri, name;
  final int size, modified;
  final String? identity;
}

String _text(Object? value) {
  final text = (value?.toString() ?? '')
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ')
      .trim();
  return text.length > 512 ? String.fromCharCodes(text.runes.take(512)) : text;
}

int? _positive(Object? value, [int max = 1000000000]) {
  final number = int.tryParse(value?.toString() ?? '');
  return number != null && number > 0 && number <= max ? number : null;
}

String? _thumbnail(Uint8List? src, String covers) {
  // Only persist one bounded, orientation-corrected JPEG per unique image.
  if (src == null || src.length < 8 || src.length > 8 * 1024 * 1024) {
    return null;
  }
  try {
    final target = File(p.join(covers, '${sha256.convert(src)}.jpg'));
    if (target.existsSync() && target.lengthSync() > 0) return target.path;
    final img.Decoder? decoder = switch (src[0]) {
      0xff => img.JpegDecoder(),
      0x89 => img.PngDecoder(),
      0x52 => img.WebPDecoder(),
      _ => null,
    };
    if (decoder == null) return null;
    final info = decoder.startDecode(src);
    if (info == null ||
        info.width <= 0 ||
        info.height <= 0 ||
        info.width > 8192 ||
        info.height > 8192 ||
        info.width * info.height > 16000000) {
      return null;
    }
    final first = decoder.decodeFrame(0);
    if (first == null) return null;
    var image = img.bakeOrientation(first);
    if (image.width > 320 || image.height > 320) {
      image = img.copyResize(
        image,
        width: image.width >= image.height ? 320 : null,
        height: image.width < image.height ? 320 : null,
        interpolation: img.Interpolation.linear,
      );
    }
    image.exif.clear();
    final partial = File('${target.path}.tmp');
    partial.writeAsBytesSync(img.encodeJpg(image, quality: 85));
    partial.renameSync(target.path);
    return target.path;
  } on Object {
    // A malformed or enormous cover must not prevent audio playback.
    return null;
  }
}

/// Native metadata is already read on an Android executor. Keep thumbnail
/// and text normalization in the same isolate path as desktop imports.
Track _fromTags(
  MediaEntry file,
  String fingerprint,
  Map<Object?, Object?> tags,
  String covers,
) {
  final title = _text(tags['title']);
  final rawWave = tags['waveform'];
  final wave = rawWave is List
      ? [
          for (final num v in rawWave.whereType<num>().take(256))
            if (v.isFinite) v.clamp(0, 1).toDouble(),
        ]
      : const <double>[];
  return Track(
    id: fingerprint,
    uri: file.uri,
    title: title.isEmpty ? p.basenameWithoutExtension(file.name) : title,
    artist: _text(tags['artist']),
    album: _text(tags['album']),
    genre: _text(tags['genre']),
    year: _positive(tags['year'], 9999),
    duration: Duration(
      milliseconds: _positive(tags['duration'], 31536000000) ?? 0,
    ),
    bitrate: _positive(tags['bitrate']),
    sampleRate: _positive(tags['sampleRate'], 4000000),
    artworkPath: _thumbnail(tags['art'] as Uint8List?, covers),
    waveform: wave,
  );
}

Map<String, Object?> _desktopTags(File file, MediaEntry entry) {
  final ext = p.extension(file.path).toLowerCase();
  final tags = <String, Object?>{};
  if (ext == '.wav') {
    try {
      tags['waveform'] = wavEnvelope(file);
    } on Object {
      // Metadata and playback may still succeed on a non-PCM container.
    }
  }
  try {
    final data = readMetadata(file, getImage: true);
    tags['title'] = data.title;
    tags['artist'] = data.artist ?? data.albumArtist;
    tags['album'] = data.album;
    tags['genre'] = data.genres.firstOrNull;
    tags['year'] = data.year?.year;
    tags['duration'] = data.duration?.inMilliseconds;
    tags['sampleRate'] = data.sampleRate;
    if (data.pictures.isNotEmpty) {
      tags['art'] =
          (data.pictures
                      .where(
                        (picture) =>
                            picture.pictureType == PictureType.coverFront,
                      )
                      .firstOrNull ??
                  data.pictures.first)
              .bytes;
    }
    // FLAC headers describe raw PCM, not the compressed bitrate. Opus and
    // Vorbis headers don't reliably contain an actual rate. Prefer file
    // average for these variable-rate containers when duration is known.
    if (const {
      '.flac',
      '.ogg',
      '.opus',
      '.oga',
      '.m4a',
      '.alac',
      '.m4b',
    }.contains(ext)) {
      final ms = data.duration?.inMilliseconds ?? 0;
      if (ms > 0) tags['bitrate'] = (entry.size * 8000 / ms).round();
    } else {
      tags['bitrate'] = data.bitrate;
    }
  } on Object {
    // Untagged tracks, raw AAC, WMA and malformed tags get a filename
    // fallback. Only the playback backend can assert decodability.
  }
  supplementTags(file, ext, tags);
  return tags;
}

typedef WorkItem = ({MediaEntry entry, Map<Object?, Object?>? androidTags});

/// Blocking tag parsers, thumbnails and full streaming hashes never run
/// on Flutter's main isolate. No audio bytes cross the isolate boundary.
Future<List<Track?>> analyzeBatch(List<WorkItem> batch, String covers) =>
    Isolate.run(() async {
      final result = <Track?>[];
      for (final item in batch) {
        final e = item.entry;
        try {
          if (e.identity != null) {
            result.add(
              _fromTags(
                e,
                digestOf('saf:${e.identity}'),
                item.androidTags ?? const {},
                covers,
              ),
            );
          } else {
            final file = File.fromUri(Uri.parse(e.uri));
            final digest = await sha256.bind(file.openRead()).single;
            final tags = _desktopTags(file, e);
            final after = file.statSync();
            if (after.size != e.size ||
                after.modified.microsecondsSinceEpoch != e.modified) {
              // A concurrent write invalidated our metadata and hash. Retry on
              // the next scan instead of overwriting a valid prior record.
              result.add(null);
            } else {
              result.add(_fromTags(e, digest.toString(), tags, covers));
            }
          }
        } on Object {
          result.add(null);
        }
      }
      return result;
    }, debugName: 'vinyl-index');
