import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'application/vinyl_cubit.dart';
import 'data/drift_library_repository.dart';
import 'data/desktop_envelope.dart';
import 'platform/audio/native_audio_engine.dart';
import 'presentation/vinyl_shell.dart';

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(VinylBootstrap(args: args));
}

class VinylBootstrap extends StatefulWidget {
  const VinylBootstrap({super.key, this.args = const []});
  final List<String> args;
  @override
  State<VinylBootstrap> createState() => _VinylBootstrapState();
}

class _VinylBootstrapState extends State<VinylBootstrap> {
  VinylCubit? _cubit;
  String? _error;
  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final store = await DriftLibraryRepository.open();
      if (!mounted) {
        await store.close();
        return;
      }
      final c = VinylCubit(
        store,
        NativeAudioEngine(),
        desktopWaveform: (Platform.isLinux || Platform.isWindows)
            ? desktopEnvelope
            : null,
      );
      setState(() {
        _cubit = c;
        _error = null;
      });
      unawaited(_initialize(c, store));
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'The music library could not be opened.\n$e');
      }
    }
  }

  Future<void> _initialize(VinylCubit c, DriftLibraryRepository store) async {
    await c.initialize();
    if (!mounted) return;
    if ((Platform.isLinux || Platform.isWindows) && widget.args.isNotEmpty) {
      final files = <String>[];
      final folders = <String>[];
      final args = widget.args.take(256).toList();
      for (var i = 0; i + 1 < args.length; i++) {
        switch (args[i]) {
          case '--import':
            files.add(args[++i]);
          case '--folder':
            folders.add(args[++i]);
        }
      }
      if (files.isNotEmpty) {
        await c.importDesktop(() => store.importPaths(files));
      }
      for (final f in folders) {
        await c.importDesktop(() => store.addDirectory(f));
      }
    }
    if (mounted && c.state.library.folders.isNotEmpty) {
      await c.scanFolders(silent: true);
    }
  }

  @override
  void dispose() {
    final c = _cubit;
    cancelDesktopEnvelope();
    if (c != null) unawaited(c.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _cubit;
    if (c != null) return VinylApp(cubit: c);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Vinyl Audio Player',
      home: Scaffold(
        backgroundColor: const Color(0xFFF1F0F8),
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator.adaptive()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () {
                          setState(() => _error = null);
                          unawaited(_open());
                        },
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class VinylApp extends StatefulWidget {
  const VinylApp({super.key, required this.cubit});
  final VinylCubit cubit;
  @override
  State<VinylApp> createState() => _VinylAppState();
}

class _VinylAppState extends State<VinylApp> with WidgetsBindingObserver {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  late final _router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const VinylShell(),
        routes: [
          GoRoute(
            path: 'player',
            builder: (context, state) => const VinylShell(player: true),
          ),
        ],
      ),
    ],
  );
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    widget.cubit.setForeground(s == AppLifecycleState.resumed);
  }

  ThemeData _theme(Brightness b) {
    final dark = b == Brightness.dark;
    final colors = ColorScheme.fromSeed(
      seedColor: const Color(0xFF726B95),
      brightness: b,
      surface: dark ? const Color(0xFF20212A) : const Color(0xFFF8F9FE),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: colors,
      scaffoldBackgroundColor: dark
          ? const Color(0xFF181923)
          : const Color(0xFFE3E0F0),
      visualDensity: VisualDensity.standard,
    );
  }

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: widget.cubit,
    child: BlocConsumer<VinylCubit, VinylState>(
      listenWhen: (a, b) => a.notice != b.notice && b.notice != null,
      listener: (context, s) {
        _messenger.currentState?.hideCurrentSnackBar();
        _messenger.currentState?.showSnackBar(
          SnackBar(
            content: Text(s.notice!),
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 106),
            duration: const Duration(seconds: 2),
          ),
        );
        context.read<VinylCubit>().clearNotice();
      },
      buildWhen: (a, b) =>
          a.theme != b.theme ||
          a.fontScale != b.fontScale ||
          a.reduceMotion != b.reduceMotion,
      builder: (context, s) => MaterialApp.router(
        title: 'Vinyl Audio Player',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: _messenger,
        routerConfig: _router,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: s.theme,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
              textScaler: _ScaledText(mq.textScaler, s.fontScale),
              disableAnimations: mq.disableAnimations || s.reduceMotion,
            ),
            child: child ?? const SizedBox.shrink(),
          );
        },
      ),
    ),
  );
}

class _ScaledText extends TextScaler {
  const _ScaledText(this.system, this.factor);
  final TextScaler system;
  final double factor;
  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;
  @override
  double get textScaleFactor => scale(16) / 16;
  @override
  bool operator ==(Object other) =>
      other is _ScaledText && other.system == system && other.factor == factor;
  @override
  int get hashCode => Object.hash(system, factor);
}
