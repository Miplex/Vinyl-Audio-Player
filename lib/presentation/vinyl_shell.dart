import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../application/vinyl_cubit.dart';
import '../contracts.dart';
import 'vinyl_record.dart';

part 'design.dart';
part 'library.dart';
part 'player.dart';
part 'collection.dart';
part 'settings.dart';

/// The shell owns transient navigation only: the queue survives both page
/// changes and resizing because the Cubit and AudioEngine live above it.
class VinylShell extends StatelessWidget {
  const VinylShell({super.key, this.player = false});
  final bool player;

  @override
  Widget build(BuildContext context) {
    final v = context.read<VinylCubit>();
    final compact = context.select((VinylCubit b) => b.state.compact);
    final mobile = Theme.of(context).platform == TargetPlatform.android;
    void nudge(int seconds) {
      final s = v.state;
      final duration = _duration(s);
      if (duration > Duration.zero) {
        final ms = s.playback.position.inMilliseconds + seconds * 1000;
        v.seek(Duration(milliseconds: ms.clamp(0, duration.inMilliseconds)));
      }
    }

    void volume(double delta) =>
        v.setVolume((v.state.playback.volume + delta).clamp(0.0, 1.0));

    return Scaffold(
      // The editable controls live in dialogs with their own view insets.
      // Keep the wheel stable while the software keyboard is visible.
      resizeToAvoidBottomInset: false,
      backgroundColor: context.colors.wall,
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.space): () => v.togglePlay(),
          const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () =>
              v.togglePlay(),
          const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () =>
              v.previous(),
          const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () =>
              v.next(),
          const SingleActivator(
            LogicalKeyboardKey.arrowLeft,
            control: true,
          ): () =>
              v.previous(),
          const SingleActivator(
            LogicalKeyboardKey.arrowRight,
            control: true,
          ): () =>
              v.next(),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => nudge(-10),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => nudge(10),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => volume(.05),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              volume(-.05),
          const SingleActivator(LogicalKeyboardKey.keyO, control: true): () =>
              v.importFiles(),
          const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
              _settings(context),
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
              _search(context),
          const SingleActivator(LogicalKeyboardKey.keyQ, control: true): () =>
              _queue(context),
        },
        child: Focus(
          autofocus: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  context.colors.halo,
                  context.colors.wall,
                  context.colors.halo,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final width = bounds.maxWidth;
                  final height = bounds.maxHeight;
                  final dual =
                      !mobile && !compact && width >= 750 && height >= 490;
                  final inset = mobile || width < 490 || height < 450
                      ? 6.0
                      : height < 595
                      ? 12.0
                      : 24.0;
                  final maxWidth = dual
                      ? 1150.0
                      : width > height && height < 530 && player
                      ? 880.0
                      : 570.0;
                  void toRecord() {
                    if (!dual && !player) context.go('/player');
                  }

                  void toLibrary() {
                    if (dual) v.setCompact(true);
                    if (player) context.go('/');
                  }

                  final library = _Panel(
                    child: _MusicLibrary(toRecord: toRecord, dual: dual),
                  );
                  final deck = _Panel(
                    child: _Player(onBack: toLibrary, dual: dual),
                  );
                  return PopScope(
                    canPop: !player,
                    onPopInvokedWithResult: (popped, _) {
                      if (!popped && context.mounted) context.go('/');
                    },
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: maxWidth,
                          maxHeight: 1030,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(inset),
                          child: dual
                              ? Row(
                                  children: [
                                    Expanded(flex: 49, child: library),
                                    SizedBox(
                                      width: (width * .034).clamp(20.0, 52.0),
                                    ),
                                    Expanded(flex: 51, child: deck),
                                  ],
                                )
                              : player
                              ? deck
                              : library,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
