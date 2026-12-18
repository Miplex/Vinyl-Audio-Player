import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinyl_audio_player/application/vinyl_cubit.dart';
import 'package:vinyl_audio_player/contracts.dart';
import 'package:vinyl_audio_player/main.dart';
import 'package:vinyl_audio_player/presentation/vinyl_record.dart';

import 'support/fakes.dart';

final _recordings = List.generate(
  12,
  (i) => Track(
    id: 'track$i',
    uri: 'file:///album/sample$i.wav',
    title: 'Recording ${i.toString().padLeft(2, '0')}',
    artist: 'Test artist',
    genre: i.isOdd ? 'Jazz' : 'Ambient',
    duration: const Duration(seconds: 90),
    waveform: i.isOdd ? const [.1, .3, .8, .6, .7, .1] : const [],
  ),
);

Future<VinylCubit> _open(
  WidgetTester tester, {
  bool desktop = false,
  bool empty = false,
  Size? size,
}) async {
  debugDefaultTargetPlatformOverride = desktop
      ? TargetPlatform.linux
      : TargetPlatform.android;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize =
      size ?? (desktop ? const Size(1050, 830) : const Size(390, 844));
  final v = VinylCubit(
    MemoryLibrary(tracks: empty ? [] : _recordings),
    MemoryEngine(),
  );
  await v.initialize();
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    debugDefaultTargetPlatformOverride = null;
  });
  await tester.pumpWidget(VinylApp(cubit: v));
  await tester.pumpAndSettle();
  return v;
}

Future<void> _tick(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 120));
}

// The broadcast stream's cancellation uses a real event-loop turn, while
// WidgetsBinding pumps animation frames with fake time.
Future<void> _finish(WidgetTester t, VinylCubit v) async {
  await t.pumpWidget(const SizedBox());
  final closing = v.close();
  await t.pump();
  await t.runAsync(() => Future<void>.delayed(Duration.zero));
  await t.pump();
  expect(v.isClosed, isTrue);
  await closing;
  debugDefaultTargetPlatformOverride = null;
}

void main() {
  testWidgets('Record spins up, coasts to rest and respects reduced motion', (
    t,
  ) async {
    Widget record(bool playing, {bool reduced = false}) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Center(
        child: SizedBox.square(
          dimension: 300,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: VinylRecord(playing: playing, rpm: 45, progress: .32),
          ),
        ),
      ),
    );
    double rotation() => t
        .widget<Transform>(
          find.descendant(
            of: find.byType(VinylRecord),
            matching: find.byType(Transform),
          ),
        )
        .transform
        .entry(1, 0);

    await t.pumpWidget(record(false));
    expect(rotation(), 0);
    await t.pumpWidget(record(true));
    await t.pump();
    await t.pump(const Duration(milliseconds: 45));
    final first = rotation();
    expect(first, greaterThan(0));
    await t.pump(const Duration(milliseconds: 45));
    expect(rotation(), greaterThan(first));
    await t.pumpWidget(record(false));
    await t.pumpAndSettle();
    final stopped = rotation();
    await t.pump(const Duration(milliseconds: 300));
    expect(rotation(), stopped);
    await t.pumpWidget(record(true, reduced: true));
    await t.pumpAndSettle();
    expect(rotation(), stopped);
  });

  testWidgets(
    'First launch is empty, import routes are reachable and never animate a fake signal',
    (t) async {
      final v = await _open(t, empty: true, size: const Size(320, 568));
      expect(find.text('Open files'), findsOneWidget);
      expect(find.text('Add folder'), findsOneWidget);
      await t.tap(find.byTooltip('Now playing'));
      await t.pumpAndSettle();
      expect(t.widget<VinylRecord>(find.byType(VinylRecord)).playing, isFalse);
      expect(find.bySemanticsLabel('Audio waveform'), findsNothing);
      await t.tap(find.byTooltip('Back to library'));
      await t.pumpAndSettle();
      expect(find.text('Open files'), findsOneWidget);
      await _finish(t, v);
    },
  );

  testWidgets(
    'Compact player uses engine state, seek, favorite, repeat, shuffle and back',
    (t) async {
      final v = await _open(t);
      await t.tap(find.text('Recording 03'));
      await _tick(t);
      expect(v.state.track?.id, 'track3');
      expect(t.widget<VinylRecord>(find.byType(VinylRecord)).playing, isTrue);
      await t.tap(find.byTooltip('Pause'));
      await t.pumpAndSettle();
      expect(v.state.playback.playing, isFalse);
      expect(t.widget<VinylRecord>(find.byType(VinylRecord)).playing, isFalse);
      await t.tap(find.byTooltip('Add to favorites'));
      await t.pumpAndSettle();
      expect(v.state.library.favorites, contains('track3'));
      await t.tap(find.byKey(const ValueKey('seek')));
      await t.pumpAndSettle();
      expect(v.state.playback.position.inSeconds, inInclusiveRange(44, 46));
      await t.tap(find.byTooltip('Shuffle'));
      await t.tap(find.byTooltip('Repeat: off'));
      await t.pumpAndSettle();
      expect(v.state.shuffle, isTrue);
      expect(v.state.repeat, RepeatMode.all);
      await t.tap(find.byTooltip('Next track'));
      await t.pumpAndSettle();
      expect(v.state.track?.id, 'track4');
      await t.tap(find.byTooltip('Previous track'));
      await t.pumpAndSettle();
      expect(v.state.track?.id, 'track3');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Music Library'), findsOneWidget);
      await _finish(t, v);
    },
  );

  testWidgets(
    'Desktop keyboard, dual view, search, genres and visual options',
    (t) async {
      final v = await _open(t, desktop: true);
      expect(find.byType(VinylRecord), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await _tick(t);
      expect(v.state.playback.playing, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _tick(t);
      expect(v.state.playback.position.inSeconds, 10);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Search and filter'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Recording 0');
      await t.tap(find.text('Jazz'));
      await t.pumpAndSettle();
      expect(v.state.visibleTracks.length, 5);
      await t.tap(find.text('Show 5 tracks'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Dark'));
      await t.pumpAndSettle();
      await t.tap(find.text('45'));
      await t.tap(find.text('Reduce motion'));
      await t.pumpAndSettle();
      expect(v.state.rpm, 45);
      expect(v.state.theme, ThemeMode.dark);
      expect(v.state.reduceMotion, isTrue);
      await t.tap(find.text('Compact layout'));
      await t.pumpAndSettle();
      expect(v.state.compact, isTrue);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(find.byType(VinylRecord), findsNothing);
      await _finish(t, v);
    },
  );

  testWidgets(
    'Resizing and accessible font scale retain selected track and position',
    (t) async {
      final v = await _open(t, desktop: true);
      await v.selectTrack(_recordings[5]);
      await v.seek(const Duration(seconds: 17));
      await v.togglePlay();
      await t.pumpAndSettle();
      for (final scale in [1.0, 1.35]) {
        v.setFontScale(scale);
        for (final size in [
          const Size(750, 490),
          const Size(1280, 720),
          const Size(320, 568),
          const Size(568, 320),
          const Size(390, 844),
          const Size(1024, 600),
        ]) {
          t.view.physicalSize = size;
          await t.pumpAndSettle();
          if (find.byTooltip('Now playing').evaluate().isNotEmpty) {
            await t.tap(find.byTooltip('Now playing'));
            await t.pumpAndSettle();
          }
          expect(find.byType(VinylRecord), findsOneWidget);
          expect(t.takeException(), isNull);
          expect(v.state.track?.id, 'track5');
          expect(v.state.playback.position.inSeconds, 17);
        }
      }
      await _finish(t, v);
    },
  );

  testWidgets(
    'Actual track menu creates a playlist, exposes information and queue',
    (t) async {
      final v = await _open(t, desktop: true);
      await t.longPress(find.text('Recording 02'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add to playlist'));
      await t.pumpAndSettle();
      await t.tap(find.text('New playlist'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Evening');
      await t.pumpAndSettle();
      await t.tap(find.text('Create playlist'));
      await t.pumpAndSettle();
      expect(v.state.library.playlists.single.trackIds, ['track2']);
      await t.tap(find.byTooltip('Track options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Track information'));
      await t.pumpAndSettle();
      expect(
        find.text('/album/sample2.wav', findRichText: true),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Track options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add to queue'));
      await t.pumpAndSettle();
      expect(v.state.queue.single.id, 'track2');
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Play queue'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Remove from queue'));
      await t.pumpAndSettle();
      expect(v.state.queue, isEmpty);
      await _finish(t, v);
    },
  );
}
