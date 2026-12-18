import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';

import '../../contracts.dart';

/// Optional local desktop controls. No CWD changes, URL loading, external
/// playlists or access to the library. A broken bus cannot prevent playback.
final class Mpris extends DBusObject {
  Mpris(
    this._engine, {
    Future<void> Function(int)? step,
    Future<void> Function()? stop,
  }) : _stepKeepingPause = step,
       _stopKeepingQueue = stop,
       super(DBusObjectPath('/org/mpris/MediaPlayer2'));

  static const _root = 'org.mpris.MediaPlayer2';
  static const _player = '$_root.Player';
  static const _timeout = Duration(seconds: 2);
  static const _commands = <String, String>{
    'Next': '',
    'Previous': '',
    'PlayPause': '',
    'Play': '',
    'Pause': '',
    'Stop': '',
    'Seek': 'x',
    'SetPosition': 'ox',
  };

  final AudioEngine _engine;
  // Native UI Next is allowed to start playback. Desktop controls must
  // preserve Pause, and Stop must rewind without deleting the user's queue.
  final Future<void> Function(int)? _stepKeepingPause;
  final Future<void> Function()? _stopKeepingQueue;
  bool _stopped = false;
  String get busName => '$_root.Vinyl.instance$pid';
  bool _connected = false;
  bool _disposed = false;
  bool get available => _connected;
  PlaybackFrame _frame = const PlaybackFrame();
  Track? _track;
  int _generation = 0;
  int _lengthUs = 0;
  bool _multiple = false;
  RepeatMode _repeat = RepeatMode.off;
  bool _shuffle = false;
  final _elapsed = Stopwatch();
  int _lastSeek = 0;
  DBusDict _metadata = DBusDict.stringVariant({});
  DBusObjectPath get _trackId =>
      DBusObjectPath('${path.value}/Track/t$_generation');

  Future<void> initialize() async {
    if (!Platform.isLinux || _disposed || client != null) return;
    final address = Platform.environment['DBUS_SESSION_BUS_ADDRESS'];
    try {
      if (address != null && !address.startsWith('unix:')) {
        // A debug-only transport for isolated integration tests on Linux CI
        // hosts without AF_UNIX. Never enabled on release builds.
        const testBus =
            !bool.fromEnvironment('dart.vm.product') &&
            bool.fromEnvironment('VINYL_MPRIS_TEST_LOOPBACK');
        final parsed = DBusAddress(address);
        if (!testBus ||
            parsed.transport != 'tcp' ||
            parsed.properties['host'] != '127.0.0.1') {
          return;
        }
      }
      final bus = DBusClient.session();
      await bus.registerObject(this).timeout(_timeout);
      if (_disposed) return;
      final result = await bus
          .requestName(busName, flags: {DBusRequestNameFlag.doNotQueue})
          .timeout(_timeout);
      if (result == DBusRequestNameReply.primaryOwner && !_disposed) {
        _connected = true;
      } else {
        await _disconnect();
      }
    } catch (_) {
      // e.g. minimal desktop and headless sessions without a user bus.
      await _disconnect();
    }
  }

  Future<void> _disconnect() async {
    _connected = false;
    final bus = client;
    if (bus == null) return;
    try {
      await bus.unregisterObject(this).timeout(_timeout);
    } catch (_) {
      // Already removed or the socket disappeared.
    }
    try {
      await bus.close().timeout(_timeout);
    } catch (_) {
      // A disconnected session must not block app shutdown.
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _disconnect();
  }

  // Track paths deliberately contain no filesystem information. Avoid sending
  // raw local URLs to system controls. They may see album art in the app cache.
  DBusDict _describe(Track? track) {
    if (track == null) return DBusDict.stringVariant({});
    String clean(String value) =>
        String.fromCharCodes(value.runes.where((c) => c != 0).take(1024));
    final art = track.artworkPath;
    return DBusDict.stringVariant({
      'mpris:trackid': _trackId,
      if (_lengthUs > 0) 'mpris:length': DBusInt64(_lengthUs),
      if (art != null && art.startsWith('/') && !art.contains('\x00'))
        'mpris:artUrl': DBusString(Uri.file(art).toString()),
      'xesam:title': DBusString(clean(track.title)),
      if (track.artist.isNotEmpty)
        'xesam:artist': DBusArray.string([clean(track.artist)]),
      if (track.album.isNotEmpty) 'xesam:album': DBusString(clean(track.album)),
      if (track.genre.isNotEmpty)
        'xesam:genre': DBusArray.string([clean(track.genre)]),
    });
  }

  String get _status {
    if (_stopped ||
        _track == null ||
        _frame.phase == PlaybackPhase.idle ||
        _frame.phase == PlaybackPhase.error ||
        _frame.phase == PlaybackPhase.completed) {
      return 'Stopped';
    }
    return _frame.playing ? 'Playing' : 'Paused';
  }

  bool get _canPlay => _track != null && _frame.phase != PlaybackPhase.error;
  bool get _canSeek =>
      !_stopped &&
      _track != null &&
      _lengthUs > 0 &&
      _frame.phase == PlaybackPhase.ready;
  int get _positionUs =>
      _stopped ? 0 : _frame.position.inMicroseconds.clamp(0, _lengthUs);
  static final _identity = <String, DBusValue>{
    'CanQuit': const DBusBoolean(false),
    'CanRaise': const DBusBoolean(false),
    'HasTrackList': const DBusBoolean(false),
    'Identity': const DBusString('Vinyl Audio Player'),
    'SupportedUriSchemes': DBusArray.string([]),
    'SupportedMimeTypes': DBusArray.string([]),
  };

  // Position is polled, never broadcast via PropertiesChanged (MPRIS 2.2).
  // Shuffle and repeat are app-owned modes. Deliberately read-only here.
  Map<String, DBusValue> get _snapshot => {
    'PlaybackStatus': DBusString(_status),
    'LoopStatus': DBusString(switch (_repeat) {
      RepeatMode.off => 'None',
      RepeatMode.all => 'Playlist',
      RepeatMode.one => 'Track',
    }),
    'Shuffle': DBusBoolean(_shuffle),
    'Rate': DBusDouble(_frame.speed),
    'Volume': DBusDouble(_frame.volume),
    'Metadata': _metadata,
    'CanGoNext': DBusBoolean(_multiple),
    'CanGoPrevious': DBusBoolean(_multiple),
    'CanPlay': DBusBoolean(_canPlay),
    'CanPause': DBusBoolean(_canPlay),
    'CanSeek': DBusBoolean(_canSeek),
  };

  Map<String, DBusValue>? _properties(String interface) => switch (interface) {
    _root => _identity,
    _player => {
      ..._snapshot,
      'Position': DBusInt64(_positionUs),
      'MinimumRate': const DBusDouble(0.5),
      'MaximumRate': const DBusDouble(2),
      'CanControl': const DBusBoolean(true),
    },
    _ => null,
  };

  void _send(Future<void> event) {
    unawaited(event.catchError((Object _) => _disconnect()));
  }

  void _seeked(int position) {
    _lastSeek++;
    if (_connected) _send(emitSignal(_player, 'Seeked', [DBusInt64(position)]));
  }

  /// Only send changes in coarse state, not a property broadcast on each tick.
  void publish(
    List<Track> queue,
    PlaybackFrame frame,
    RepeatMode repeat,
    bool shuffle,
  ) {
    if (_disposed) return;
    final index = frame.index;
    final track = index != null && index >= 0 && index < queue.length
        ? queue[index]
        : null;
    final length = track == null
        ? 0
        : (frame.duration > Duration.zero ? frame.duration : track.duration)
              .inMicroseconds;
    final changed = _track?.id != track?.id || index != _frame.index;
    final metaChanged = changed || _track != track || _lengthUs != length;
    final multiple = track != null && queue.length > 1;
    final refresh =
        metaChanged ||
        _multiple != multiple ||
        _repeat != repeat ||
        _shuffle != shuffle ||
        _frame.playing != frame.playing ||
        _frame.phase != frame.phase ||
        _frame.speed != frame.speed ||
        _frame.volume != frame.volume;
    final previous = refresh && _connected ? _snapshot : null;
    final ready = _frame.phase == PlaybackPhase.ready;
    final expected =
        _positionUs +
        (_frame.playing && !_frame.buffering
            ? (_elapsed.elapsedMicroseconds * _frame.speed).round()
            : 0);
    _elapsed
      ..reset()
      ..start();
    if (changed) _generation++;
    if (changed || frame.playing || frame.phase == PlaybackPhase.error) {
      _stopped = false;
    }
    _lengthUs = length < 0 ? 0 : length;
    _frame = frame;
    _track = track;
    _multiple = multiple;
    _repeat = repeat;
    _shuffle = shuffle;
    if (metaChanged) _metadata = _describe(track);
    if (previous != null) _notify(previous);
    // Account for seeks from the application as well as D-Bus clients.
    if (!changed &&
        ready &&
        _canSeek &&
        (_positionUs - expected).abs() > 500000) {
      _seeked(_positionUs);
    }
  }

  void _notify(Map<String, DBusValue> previous) {
    final diff = _snapshot..removeWhere((key, value) => previous[key] == value);
    if (diff.isNotEmpty) {
      _send(emitPropertiesChanged(_player, changedProperties: diff));
    }
  }

  void _markStopped() {
    if (_disposed || !_canPlay || _frame.playing || _stopped) return;
    final previous = _snapshot;
    _stopped = true;
    if (_connected) _notify(previous);
  }

  Future<void> _step(int delta) async {
    if (!_multiple) return;
    final wasStopped = _stopped;
    if (_stepKeepingPause != null) {
      await _stepKeepingPause(delta);
    } else if (delta > 0) {
      await _engine.next();
    } else {
      await _engine.previous();
    }
    if (wasStopped) _markStopped();
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async {
    final values = _properties(interface);
    return values == null
        ? DBusMethodErrorResponse.unknownInterface()
        : DBusGetAllPropertiesResponse(values);
  }

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async {
    final values = _properties(interface);
    if (values == null) return DBusMethodErrorResponse.unknownInterface();
    final value = values[name];
    return value == null
        ? DBusMethodErrorResponse.unknownProperty()
        : DBusGetPropertyResponse(value);
  }

  Future<DBusMethodResponse> _run(Future<void> Function() command) async {
    if (_disposed) return DBusMethodErrorResponse.unknownObject();
    try {
      await command();
      return DBusMethodSuccessResponse();
    } catch (_) {
      return DBusMethodErrorResponse.failed('Playback command failed.');
    }
  }

  @override
  Future<DBusMethodResponse> setProperty(
    String interface,
    String name,
    DBusValue value,
  ) async {
    final values = _properties(interface);
    if (values == null) return DBusMethodErrorResponse.unknownInterface();
    if (!values.containsKey(name)) {
      return DBusMethodErrorResponse.unknownProperty();
    }
    if (name != 'Volume' && name != 'Rate') {
      return DBusMethodErrorResponse.propertyReadOnly();
    }
    if (value is! DBusDouble || !value.value.isFinite) {
      return DBusMethodErrorResponse.invalidArgs();
    }
    final v = value.value;
    if (name == 'Volume') {
      return _run(() => _engine.setVolume(v.clamp(0.0, 1.0)));
    }
    if (v == 0) return _run(_engine.pause);
    if (v < 0.5 || v > 2) return DBusMethodErrorResponse.invalidArgs();
    return _run(() => _engine.setPlaybackSpeed(v));
  }

  Future<void> _seek(int target) async {
    final generation = _generation;
    final previous = _lastSeek;
    await _engine.seek(Duration(microseconds: target));
    if (!_disposed && generation == _generation && previous == _lastSeek) {
      _seeked(target);
    }
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    if (methodCall.interface == _root) {
      return const {'Raise', 'Quit'}.contains(methodCall.name)
          ? DBusMethodErrorResponse.notSupported()
          : DBusMethodErrorResponse.unknownMethod();
    }
    if (methodCall.interface != _player) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    final sig = _commands[methodCall.name];
    if (sig == null) return DBusMethodErrorResponse.unknownMethod();
    if (sig != methodCall.signature.value) {
      return DBusMethodErrorResponse.invalidArgs();
    }
    if (methodCall.name == 'PlayPause' && !_canPlay) {
      return DBusMethodErrorResponse.notSupported();
    }
    return _run(() async {
      switch (methodCall.name) {
        case 'Play':
          if (_canPlay && _status != 'Playing') await _engine.play();
        case 'Pause':
          if (_status == 'Playing') await _engine.pause();
        case 'PlayPause':
          if (_status == 'Playing') {
            await _engine.pause();
          } else {
            await _engine.play();
          }
        case 'Stop':
          if (_status == 'Stopped') return;
          final generation = _generation;
          await (_stopKeepingQueue ?? _engine.stop)();
          if (generation == _generation) _markStopped();
        case 'Next':
          await _step(1);
        case 'Previous':
          await _step(-1);
        case 'Seek':
          if (!_canSeek) return;
          final offset = methodCall.values.single.asInt64();
          // Compare before adding: even a maximal signed D-Bus offset must
          // advance to Next, never overflow into a negative seek.
          if (offset > _lengthUs - _positionUs) {
            await _step(1);
          } else {
            await _seek(offset < -_positionUs ? 0 : _positionUs + offset);
          }
        case 'SetPosition':
          if (!_canSeek || methodCall.values.first != _trackId) return;
          final target = methodCall.values.last.asInt64();
          if (target >= 0 && target <= _lengthUs) await _seek(target);
      }
    });
  }

  @override
  List<DBusIntrospectInterface> introspect() {
    List<DBusIntrospectProperty> describe(String interface) => [
      for (final entry in _properties(interface)!.entries)
        DBusIntrospectProperty(
          entry.key,
          entry.value.signature,
          access: const {'Rate', 'Volume'}.contains(entry.key)
              ? DBusPropertyAccess.readwrite
              : DBusPropertyAccess.read,
          annotations: [
            if (entry.key == 'Position' || entry.key == 'CanControl')
              DBusIntrospectAnnotation(
                'org.freedesktop.DBus.Property.EmitsChangedSignal',
                'false',
              ),
          ],
        ),
    ];
    return [
      DBusIntrospectInterface(_root, properties: describe(_root)),
      DBusIntrospectInterface(
        _player,
        properties: describe(_player),
        methods: [
          for (final entry in _commands.entries)
            DBusIntrospectMethod(
              entry.key,
              args: [
                for (final type in DBusSignature(entry.value).split())
                  DBusIntrospectArgument(type, DBusArgumentDirection.in_),
              ],
            ),
        ],
        signals: [
          DBusIntrospectSignal(
            'Seeked',
            args: [
              DBusIntrospectArgument(
                DBusSignature('x'),
                DBusArgumentDirection.out,
                name: 'Position',
              ),
            ],
          ),
        ],
      ),
    ];
  }
}
