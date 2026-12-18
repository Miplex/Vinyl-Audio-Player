import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../../contracts.dart';

/// Native indices are in playback order. [PlaybackOrder] maps them back to
/// stable UI positions (including when the same song occurs more than once).
class PlaybackOrder {
  PlaybackOrder(int length, int anchor, bool shuffle, {Random? random}) {
    if (anchor < 0 || anchor >= length) {
      throw RangeError.index(anchor, this, 'anchor', null, length);
    }
    final slots = List.generate(length, (index) => index);
    if (shuffle) {
      slots.removeAt(anchor);
      slots.shuffle(random);
      slots.insert(0, anchor);
    }
    original = List.unmodifiable(slots);
    _native = List.filled(length, 0);
    for (var i = 0; i < length; i++) {
      _native[slots[i]] = i;
    }
  }
  late final List<int> original, _native;
  int native(int slot) => _native[slot];
  int step(int slot, int amount) =>
      original[(native(slot) + amount) % original.length];
}

/// Never turn a saved media identifier into an arbitrary URL, network share or
/// a multiline native path.
Uri localSource(String value, {required bool allowContent}) {
  final uri = Uri.tryParse(value);
  if (uri != null) {
    if (allowContent && uri.isScheme('content') && uri.host.isNotEmpty) {
      return uri;
    }
    if (uri.isScheme('file') &&
        uri.authority.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment) {
      final file = File.fromUri(uri);
      if (file.isAbsolute &&
          !file.path.contains(RegExp(r'[\r\n\x00]')) &&
          !file.path.startsWith('//') &&
          !file.path.startsWith(r'\\')) {
        return file.uri;
      }
    }
  }
  throw const FormatException('Not a local audio file');
}

Duration boundedPosition(Duration value, Duration length) {
  if (value.isNegative) return Duration.zero;
  return length > Duration.zero && value > length ? length : value;
}

class AudioFailure implements Exception {
  const AudioFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A transport owns a bounded number of decoders, not one per track.
abstract class AudioTransport {
  final List<StreamSubscription<dynamic>> subscriptions = [];
  void Function()? changed;
  void Function(Object)? failed;
  PlaybackFrame get snapshot;
  List<double> get frequencies;
  Future<void> initialize();
  Future<void> open(List<Uri> sources, int index, Duration position);
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> volume(double value);
  Future<void> speed(double value);
  Future<void> repeat(RepeatMode mode);
  Future<void> gain(int band, double db);

  Future<void> dispose() async {
    changed = null;
    failed = null;
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    subscriptions.clear();
  }
}
