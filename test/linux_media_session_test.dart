import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinyl_audio_player/contracts.dart';
import 'package:vinyl_audio_player/platform/audio/linux_media_session.dart';

const _root = 'org.mpris.MediaPlayer2';
const _player = '$_root.Player';
const _queue = [
  Track(
    id: 'record/1',
    uri: 'file:///private/one.flac',
    title: 'A\x00side',
    artist: 'İsmet',
    album: 'Зима',
    artworkPath: '/cache/front cover.jpg',
    duration: Duration(seconds: 30),
  ),
  Track(id: 'record/2', uri: 'file:///private/two.wav', title: 'B side'),
];

class _Controls extends Fake implements AudioEngine {
  final calls = <String>[];
  bool fail = false;
  @override
  Future<void> play() async {
    if (fail) throw StateError('Do not share /private/one.flac');
    calls.add('play');
  }

  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> next() async => calls.add('next');
  @override
  Future<void> previous() async => calls.add('previous');
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> seek(Duration position, {int? index}) async =>
      calls.add('seek:${position.inMicroseconds}');
  @override
  Future<void> setVolume(double volume) async => calls.add('volume:$volume');
  @override
  Future<void> setPlaybackSpeed(double speed) async =>
      calls.add('speed:$speed');
}

void main() {
  late _Controls engine;
  late Mpris session;
  setUp(() {
    engine = _Controls();
    session = Mpris(engine);
  });
  tearDown(() => session.dispose());

  Future<Map<String, DBusValue>> props([String interface = _player]) async =>
      (await session.getAllProperties(
        interface,
      )).returnValues.single.asStringVariantDict();
  Future<DBusMethodResponse> invoke(
    String name, [
    List<DBusValue> args = const [],
  ]) => session.handleMethodCall(
    DBusMethodCall(
      sender: ':1.23',
      interface: _player,
      name: name,
      values: args,
    ),
  );
  void load({
    bool playing = false,
    int index = 0,
    PlaybackPhase phase = PlaybackPhase.ready,
  }) {
    session.publish(
      _queue,
      PlaybackFrame(
        index: index,
        playing: playing,
        phase: phase,
        position: const Duration(seconds: 4),
        duration: const Duration(seconds: 32),
        speed: 1.25,
        volume: .7,
      ),
      RepeatMode.all,
      true,
    );
  }

  test('empty state does not expose library, URI or play capability', () async {
    final root = await props(_root);
    expect(root['SupportedUriSchemes']!.asStringArray(), isEmpty);
    expect(root['CanQuit']!.asBoolean(), isFalse);
    expect(root['CanRaise']!.asBoolean(), isFalse);
    final values = await props();
    expect(values['CanPlay']!.asBoolean(), isFalse);
    expect(values['CanSeek']!.asBoolean(), isFalse);
    expect(values['Metadata']!.asStringVariantDict(), isEmpty);
    expect(await invoke('PlayPause'), isA<DBusMethodErrorResponse>());
    expect(
      await invoke('OpenUri', [const DBusString('file:///tmp/x')]),
      isA<DBusMethodErrorResponse>(),
    );
    await invoke('Play');
    await invoke('Next');
    expect(engine.calls, isEmpty);
  });

  test(
    'introspection declares only implemented methods and writable controls',
    () {
      final info = session.introspect().singleWhere((i) => i.name == _player);
      final methods = {
        for (final m in info.methods) m.name: m.inputSignature.value,
      };
      expect(methods['Seek'], 'x');
      expect(methods['SetPosition'], 'ox');
      expect(methods, isNot(contains('OpenUri')));
      expect(info.signals.single.signature.value, 'x');
      final writes = info.properties
          .where((p) => p.access == DBusPropertyAccess.readwrite)
          .map((p) => p.name);
      expect(writes, unorderedEquals(['Volume', 'Rate']));
    },
  );

  test(
    'typed metadata strips NULs, uses actual length and opaque IDs',
    () async {
      load(playing: true);
      final values = await props();
      final meta = values['Metadata']!.asStringVariantDict();
      expect(meta['mpris:trackid']!.signature.value, 'o');
      expect(meta['mpris:length']!.asInt64(), 32000000);
      expect(meta['xesam:title']!.asString(), 'Aside');
      expect(meta['xesam:artist']!.asStringArray(), ['İsmet']);
      expect(meta['xesam:album']!.asString(), 'Зима');
      expect(
        meta['mpris:artUrl']!.asString(),
        'file:///cache/front%20cover.jpg',
      );
      expect(meta.toString(), isNot(contains('private')));
      expect(values['PlaybackStatus']!.asString(), 'Playing');
      expect(values['LoopStatus']!.asString(), 'Playlist');
      expect(values['Shuffle']!.asBoolean(), isTrue);
      expect(values['Position']!.asInt64(), 4000000);
      expect(values['Rate']!.asDouble(), 1.25);
      expect(values['Volume']!.asDouble(), .7);
    },
  );

  test(
    'Play/Pause are idempotent; toggle, next/previous and stop dispatch',
    () async {
      load();
      await invoke('Pause');
      await invoke('Play');
      await invoke('PlayPause');
      load(playing: true);
      for (final command in [
        'Play',
        'Pause',
        'PlayPause',
        'Next',
        'Previous',
        'Stop',
      ]) {
        await invoke(command);
      }
      load(phase: PlaybackPhase.completed);
      await invoke('Stop');
      await invoke('Play');
      expect(engine.calls, [
        'play',
        'play',
        'pause',
        'pause',
        'next',
        'previous',
        'stop',
        'play',
      ]);
    },
  );

  test(
    'relative seek supports negatives, overflow and past-end Next',
    () async {
      load(playing: true);
      await invoke('Seek', [const DBusInt64(-1000000)]);
      await invoke('Seek', [const DBusInt64(-6000000)]);
      await invoke('Seek', [const DBusInt64(2000000)]);
      await invoke('Seek', [const DBusInt64(0x7fffffffffffffff)]);
      expect(engine.calls, ['seek:3000000', 'seek:0', 'seek:6000000', 'next']);
    },
  );

  test(
    'SetPosition rejects stale track, invalid offset and malformed calls',
    () async {
      load();
      final id = (await props())['Metadata']!
          .asStringVariantDict()['mpris:trackid']!;
      await invoke('SetPosition', [id, const DBusInt64(12000000)]);
      await invoke('SetPosition', [id, const DBusInt64(-1)]);
      await invoke('SetPosition', [id, const DBusInt64(32000001)]);
      load(index: 1);
      await invoke('SetPosition', [id, const DBusInt64(3000)]);
      expect(
        await invoke('SetPosition', [const DBusString('x')]),
        isA<DBusMethodErrorResponse>(),
      );
      expect(
        await invoke('Play', [const DBusInt64(1)]),
        isA<DBusMethodErrorResponse>(),
      );
      expect(engine.calls, ['seek:12000000']);
    },
  );

  test(
    'rejects non-finite or invalid writes, bounds volume, rate 0 pauses',
    () async {
      Future<DBusMethodResponse> write(String key, double value) =>
          session.setProperty(_player, key, DBusDouble(value));
      load(playing: true);
      await write('Volume', -1);
      await write('Volume', 5);
      await write('Rate', 1.5);
      await write('Rate', 0);
      for (final invalid in [
        write('Rate', 4),
        write('Volume', double.nan),
        write('Rate', double.infinity),
        write('Metadata', 1),
        write('LoopStatus', 1),
        write('Shuffle', 1),
        write('NoSuchProperty', 1),
      ]) {
        expect(await invalid, isA<DBusMethodErrorResponse>());
      }
      expect(engine.calls, ['volume:0.0', 'volume:1.0', 'speed:1.5', 'pause']);
    },
  );

  test(
    'does not disclose private error text or dispatch after disposal',
    () async {
      engine.fail = true;
      load();
      final error = await invoke('Play');
      expect(error, isA<DBusMethodErrorResponse>());
      expect(error.toString(), isNot(contains('private')));
      await session.dispose();
      expect(await invoke('Next'), isA<DBusMethodErrorResponse>());
      expect(engine.calls, isEmpty);
    },
  );

  test(
    'MPRIS Stop retains track and Next preserves stopped/paused state',
    () async {
      await session.dispose();
      session = Mpris(
        engine,
        step: (delta) async {
          engine.calls.add('step:$delta');
          load(index: delta == 1 ? 1 : 0);
        },
        stop: () async {
          engine.calls.add('rewind');
          load();
        },
      );
      load(playing: true);
      await invoke('Stop');
      await invoke('Stop');
      final stopped = await props();
      expect(stopped['PlaybackStatus']!.asString(), 'Stopped');
      expect(stopped['Position']!.asInt64(), 0);
      expect(stopped['CanPlay']!.asBoolean(), isTrue);
      expect(stopped['CanSeek']!.asBoolean(), isFalse);
      await invoke('Next');
      expect((await props())['PlaybackStatus']!.asString(), 'Stopped');
      await invoke('Play');
      load(index: 1, playing: true);
      expect((await props())['PlaybackStatus']!.asString(), 'Playing');
      load(index: 1);
      await invoke('Previous');
      expect((await props())['PlaybackStatus']!.asString(), 'Paused');
      expect(engine.calls, ['rewind', 'step:1', 'play', 'step:-1']);
    },
  );
}
