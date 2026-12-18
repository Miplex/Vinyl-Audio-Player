part of 'vinyl_shell.dart';

class _Choices<T> extends StatelessWidget {
  const _Choices(this.current, this.labels, this.onChange);
  final T current;
  final Map<T, String> labels;
  final void Function(T) onChange;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 5,
    children: [
      for (final e in labels.entries)
        Semantics(
          selected: e.key == current,
          child: _Pill(e.value, () => onChange(e.key), solid: e.key == current),
        ),
    ],
  );
}

class _Adjuster extends StatefulWidget {
  const _Adjuster(
    this.label,
    this.value,
    this.update,
    this.format, {
    this.min = 0,
    this.max = 1,
    this.divisions = 100,
  });
  final String label;
  final double value, min, max;
  final int divisions;
  final ValueChanged<double> update;
  final String Function(double) format;
  @override
  State<_Adjuster> createState() => _AdjusterState();
}

class _AdjusterState extends State<_Adjuster> {
  double? _local;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final value = (_local ?? widget.value).clamp(widget.min, widget.max);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(9, 10, 9, 0),
          child: Row(
            children: [
              Expanded(child: _Text(widget.label, weight: FontWeight.w500)),
              _Text(widget.format(value), color: c.soft, tabular: true),
            ],
          ),
        ),
        Semantics(
          label: widget.label,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              tickMarkShape: SliderTickMarkShape.noTickMark,
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
              trackHeight: 3,
              activeTrackColor: c.ink,
              inactiveTrackColor: c.edge,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              thumbColor: c.ink,
              overlayColor: c.edge,
            ),
            child: Slider(
              min: widget.min,
              max: widget.max,
              value: value,
              divisions: widget.divisions,
              semanticFormatterCallback: widget.format,
              onChanged: (x) => setState(() => _local = x),
              onChangeEnd: (x) {
                widget.update(x);
                setState(() => _local = null);
              },
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> _playerMenu(BuildContext context) async {
  final v = context.vinyl;
  final action = await _sheet<String>(context, 'Now playing', (ctx) {
    ctx.select((VinylCubit v) {
      final s = v.state;
      return (
        s.playback.volume,
        s.playback.speed,
        s.track,
        s.queue.isNotEmpty,
        s.shuffle,
        s.repeat,
      );
    });
    final s = ctx.vinyl.state;
    return _scrolled([
      _Adjuster(
        'Volume',
        s.playback.volume,
        v.setVolume,
        (n) => '${(100 * n).round()}%',
      ),
      _Adjuster(
        'Playback speed',
        s.playback.speed,
        v.setSpeed,
        (n) => '${n.toStringAsFixed(2)}×',
        min: .5,
        max: 2,
        divisions: 30,
      ),
      if (s.track != null) ...[
        _Option(
          Icons.info_outline_rounded,
          'Track options',
          () => Navigator.pop(ctx, 'track'),
          hint: s.track!.title,
        ),
        _Option(
          Icons.playlist_add_rounded,
          'Add to playlist',
          () => Navigator.pop(ctx, 'playlist'),
        ),
      ],
      _Option(
        Icons.queue_music_rounded,
        'Play queue',
        () => Navigator.pop(ctx, 'queue'),
      ),
      _Option(
        Icons.shuffle_rounded,
        'Shuffle',
        v.toggleShuffle,
        chosen: s.shuffle,
      ),
      _Option(
        s.repeat == RepeatMode.one
            ? Icons.repeat_one_rounded
            : Icons.repeat_rounded,
        'Repeat: ${s.repeat.name}',
        v.cycleRepeat,
        chosen: s.repeat != RepeatMode.off,
      ),
      if (s.queue.isNotEmpty)
        _Option(Icons.stop_rounded, 'Stop', () => Navigator.pop(ctx, 'stop')),
      _Option(
        Icons.add_rounded,
        'Add music',
        () => Navigator.pop(ctx, 'sources'),
      ),
      _Option(
        Icons.tune_rounded,
        'Settings',
        () => Navigator.pop(ctx, 'settings'),
        hint: 'Sleep timer, sound and appearance',
      ),
    ]);
  });
  if (!context.mounted) return;
  final t = v.state.track;
  switch (action) {
    case 'track':
      if (t != null) await _trackMenu(context, t);
    case 'playlist':
      if (t != null) await _playlistPicker(context, t);
    case 'queue':
      await _queue(context);
    case 'stop':
      await v.stop();
    case 'sources':
      await _sources(context);
    case 'settings':
      await _settings(context);
  }
}

Future<void> _settings(
  BuildContext context,
) => _sheet<void>(context, 'Settings', (ctx) {
  final v = ctx.vinyl;
  ctx.select((VinylCubit v) {
    final s = v.state;
    return (
      s.sleepUntil,
      s.theme,
      s.fontScale,
      s.compact,
      s.reduceMotion,
      s.rpm,
      s.playback.volume,
      s.playback.speed,
      s.crossfadeAvailable,
      s.crossfadeSeconds,
      s.eqFrequencies,
      s.eqGains,
    );
  });
  final s = ctx.vinyl.state;
  final alarm = s.sleepUntil;
  final timer = alarm == null
      ? 'Sleep timer'
      : 'Pause at ${TimeOfDay.fromDateTime(alarm).format(ctx)}';
  return _scrolled([
    const _Section('Appearance'),
    _Choices<ThemeMode>(s.theme, const {
      ThemeMode.light: 'Light',
      ThemeMode.dark: 'Dark',
      ThemeMode.system: 'System',
    }, v.setTheme),
    _Adjuster(
      'Text size',
      s.fontScale,
      v.setFontScale,
      (x) => '${(x * 100).round()}%',
      min: .85,
      max: 1.35,
      divisions: 10,
    ),
    if (ctx.desktop)
      _Option(
        Icons.view_sidebar_outlined,
        'Compact layout',
        () => v.setCompact(!s.compact),
        chosen: s.compact,
        hint: 'Show one panel at a time, even in a wide window.',
      ),
    _Option(
      Icons.motion_photos_off_outlined,
      'Reduce motion',
      () => v.setReduceMotion(!s.reduceMotion),
      chosen: s.reduceMotion,
    ),
    const _Section('Record speed · RPM'),
    _Choices<double>(s.rpm, {
      16.666: '16⅔',
      33.333: '33⅓',
      45: '45',
      78: '78',
    }, v.setRpm),
    _Section(timer),
    _Choices<int>(alarm == null ? 0 : -1, const {
      0: 'Off',
      15: '15 min',
      30: '30 min',
      45: '45 min',
      60: '1 hour',
      90: '90 min',
    }, (n) => v.setSleep(n == 0 ? null : Duration(minutes: n))),
    const _Section('Sound'),
    _Adjuster(
      'Volume',
      s.playback.volume,
      v.setVolume,
      (n) => '${(100 * n).round()}%',
    ),
    _Adjuster(
      'Playback speed',
      s.playback.speed,
      v.setSpeed,
      (n) => '${n.toStringAsFixed(2)}×',
      min: .5,
      max: 2,
      divisions: 30,
    ),
    if (s.crossfadeAvailable)
      _Adjuster(
        'Crossfade',
        s.crossfadeSeconds.toDouble(),
        (x) => v.setCrossfade(x.round()),
        (x) => x == 0 ? 'Off' : '${x.round()} s',
        max: 8,
        divisions: 8,
      ),
    if (s.eqFrequencies.isNotEmpty) ...[
      const _Section('Equalizer'),
      for (
        var i = 0;
        i < math.min(s.eqGains.length, s.eqFrequencies.length);
        i++
      )
        _Adjuster(
          '${s.eqFrequencies[i].round()} Hz',
          s.eqGains[i],
          (x) => v.setEqBand(i, x),
          (v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)} dB',
          min: -10,
          max: 10,
          divisions: 40,
        ),
      _Pill('Reset equalizer', () {
        for (var i = 0; i < s.eqGains.length; i++) {
          if (s.eqGains[i] != 0) v.setEqBand(i, 0);
        }
      }),
    ],
    const _Section('Library'),
    _Option(Icons.folder_open_rounded, 'Music folders', () => _sources(ctx)),
    if (ctx.desktop)
      _Option(
        Icons.keyboard_outlined,
        'Keyboard shortcuts',
        () => _shortcuts(ctx),
      ),
    _Option(
      Icons.info_outline_rounded,
      'Open-source licenses',
      () =>
          showLicensePage(context: ctx, applicationName: 'Vinyl Audio Player'),
    ),
  ]);
});

Future<void> _shortcuts(BuildContext context) => _sheet<void>(
  context,
  'Keyboard shortcuts',
  (ctx) => _scrolled([
    for (final e in const {
      'Space': 'Play / pause',
      '← / →': 'Seek by ten seconds',
      'Ctrl + ← / →': 'Previous / next track',
      '↑ / ↓': 'Volume',
      'Ctrl + O': 'Open files',
      'Ctrl + F': 'Search and filter',
      'Ctrl + Q': 'Play queue',
      'Ctrl + ,': 'Settings',
    }.entries)
      _Option(Icons.keyboard_arrow_right_rounded, e.value, null, hint: e.key),
  ]),
);
