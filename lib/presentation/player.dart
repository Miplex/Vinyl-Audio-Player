part of 'vinyl_shell.dart';

class _Player extends StatelessWidget {
  const _Player({required this.onBack, required this.dual});
  final VoidCallback onBack;
  final bool dual;

  @override
  Widget build(BuildContext context) => BlocBuilder<VinylCubit, VinylState>(
    builder: (context, s) {
      final v = context.vinyl;
      final t = s.track;
      final c = context.colors;
      final f = s.playback;
      final length = _duration(s);
      final progress = length.inMilliseconds > 0
          ? (f.position.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0)
          : 0.0;
      final favorite = t != null && s.library.favorites.contains(t.id);
      final hasCover =
          t != null &&
          (t.artwork?.isNotEmpty == true || t.artworkPath?.isNotEmpty == true);
      final spinning =
          f.playing && !f.buffering && f.phase == PlaybackPhase.ready;
      final waveform = s.waveform.isNotEmpty
          ? s.waveform
          : t?.waveform ?? const <double>[];
      final error = f.error;
      final top = Padding(
        padding: const EdgeInsets.fromLTRB(9, 5, 10, 4),
        child: Row(
          children: [
            _Glyph(
              Icons.chevron_left_rounded,
              dual ? 'Focus library' : 'Back to library',
              onBack,
              size: 26,
            ),
            const Spacer(),
            if (s.sleepUntil != null)
              _Glyph(
                Icons.bedtime_outlined,
                'Sleep timer',
                () => _settings(context),
                size: 19,
                active: true,
              ),
            if (t != null)
              _Glyph(
                favorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                favorite ? 'Remove from favorites' : 'Add to favorites',
                () => v.toggleFavorite(t),
                size: 19,
              ),
            _Glyph(
              Icons.more_horiz_rounded,
              'Player menu',
              () => _playerMenu(context),
              size: 23,
            ),
          ],
        ),
      );
      final title = Semantics(
        label: t == null ? null : 'Track information',
        button: t != null,
        child: InkWell(
          onTap: t == null ? null : () => _details(context, t),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Text(
                  t?.title ?? 'Vinyl Audio Player',
                  size: 22,
                  weight: FontWeight.w700,
                  center: true,
                ),
                const SizedBox(height: 5),
                _Text(
                  t == null
                      ? (s.library.tracks.isEmpty
                            ? 'Open local music to start'
                            : 'Pick a record or press play')
                      : _artist(t),
                  size: 15,
                  color: c.soft,
                  center: true,
                ),
              ],
            ),
          ),
        ),
      );
      final deck = VinylRecord(
        rpm: s.rpm,
        playing: spinning,
        progress: progress,
        label: hasCover ? _Sleeve(t, size: 125) : null,
      );
      Widget controls(bool short) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          title,
          if (error != null && error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Tooltip(
                message: error,
                child: _Text(
                  error,
                  size: 12,
                  max: 2,
                  color: c.alert,
                  center: true,
                ),
              ),
            ),
          SizedBox(height: short ? 4 : 16),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [c.wash, c.surface],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: const BorderRadius.vertical(
                top: Radius.elliptical(260, 58),
              ),
            ),
            child: Column(
              children: [
                SizedBox(height: short ? 8 : 18),
                if (waveform.isNotEmpty)
                  Semantics(
                    label: 'Audio waveform',
                    image: true,
                    child: SizedBox(
                      width: 129,
                      height: short ? 22 : 37,
                      child: CustomPaint(
                        painter: _Signal(waveform, progress, c),
                      ),
                    ),
                  )
                else if (f.buffering || f.phase == PlaybackPhase.loading)
                  SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.faint,
                    ),
                  )
                else if (!short)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: _Text(
                      '${s.rpm == 33.333
                          ? '33⅓'
                          : s.rpm == 16.666
                          ? '16⅔'
                          : s.rpm.round()} RPM',
                      size: 12,
                      weight: FontWeight.w600,
                      color: c.soft,
                    ),
                  ),
                SizedBox(height: short ? 5 : 11),
                _ScrubBar(
                  position: f.position,
                  duration: length,
                  track: t,
                  onSeek: v.seek,
                ),
                SizedBox(height: short ? 0 : 10),
                _Transport(state: s),
                SizedBox(height: short ? 10 : 21),
              ],
            ),
          ),
        ],
      );
      return LayoutBuilder(
        builder: (context, b) {
          final w = b.maxWidth, h = b.maxHeight;
          final landscape = w > h * 1.15 && w > 480;
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final short = h < 650;
          final size = landscape
              ? math.min(w * .43, h - 68).clamp(118.0, 422.0).toDouble()
              : math
                    .min(
                      w * .902,
                      (h - (short ? 269.0 : 362.0) - (scale - 1) * 90),
                    )
                    .clamp(math.min(w * .76, 150.0), 540.0)
                    .toDouble();
          if (landscape) {
            return Column(
              children: [
                top,
                Expanded(
                  child: Row(
                    children: [
                      SizedBox(
                        width: w * .46,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: size,
                              maxHeight: size,
                            ),
                            child: deck,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(child: controls(true)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: h),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  top,
                  SizedBox.square(dimension: size, child: deck),
                  Padding(
                    padding: EdgeInsets.only(top: short ? 9 : 18),
                    child: controls(short),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _Signal extends CustomPainter {
  const _Signal(this.values, this.progress, this.ink);
  final List<double> values;
  final double progress;
  final _Ink ink;

  @override
  void paint(Canvas canvas, Size size) {
    final count = math.min(values.length, 31);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5;
    for (var i = 0; i < count; i++) {
      final start = i * values.length ~/ count;
      final end = (i + 1) * values.length ~/ count;
      var peak = 0.0;
      for (var j = start; j < end; j++) {
        if (values[j].isFinite) peak = math.max(peak, values[j].abs());
      }
      final amplitude = math.max(1.0, (size.height - 3) / 2 * peak.clamp(0, 1));
      final x = (i + .5) * size.width / count;
      paint.color = i / count <= progress
          ? ink.ink
          : ink.faint.withValues(alpha: .62);
      canvas.drawLine(
        Offset(x, size.height / 2 - amplitude),
        Offset(x, size.height / 2 + amplitude),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Signal old) =>
      old.values != values ||
      old.progress != progress ||
      old.ink.dark != ink.dark;
}

class _ScrubBar extends StatefulWidget {
  const _ScrubBar({
    required this.position,
    required this.duration,
    required this.track,
    required this.onSeek,
  });
  final Duration position, duration;
  final Track? track;
  final ValueChanged<Duration> onSeek;
  @override
  State<_ScrubBar> createState() => _ScrubBarState();
}

class _ScrubBarState extends State<_ScrubBar> {
  double? _drag;
  String? _dragTrack;
  @override
  void didUpdateWidget(_ScrubBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track?.id != widget.track?.id) _drag = null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final total = widget.duration.inMilliseconds;
    final enabled = total > 0 && widget.track != null;
    final max = math.max(1, total).toDouble();
    final current = (_drag ?? widget.position.inMilliseconds.toDouble()).clamp(
      0.0,
      max,
    );
    return Column(
      children: [
        _Text(
          '${_time(Duration(milliseconds: current.round()))} / ${_time(widget.duration)}',
          size: 16,
          center: true,
          weight: FontWeight.w600,
          tabular: true,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Semantics(
            label: 'Track position',
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: c.ink,
                inactiveTrackColor: c.faint.withValues(alpha: .27),
                trackHeight: 2.5,
                thumbColor: c.ink,
                overlayColor: c.edge,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 5,
                  disabledThumbRadius: 0,
                ),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 19),
                trackShape: const RoundedRectSliderTrackShape(),
              ),
              child: Slider(
                key: const ValueKey('seek'),
                value: current,
                max: max,
                semanticFormatterCallback: (ms) =>
                    _time(Duration(milliseconds: ms.round())),
                onChangeStart: (_) => _dragTrack = widget.track?.id,
                onChanged: enabled ? (ms) => setState(() => _drag = ms) : null,
                onChangeEnd: (ms) {
                  if (widget.track?.id == _dragTrack && enabled) {
                    widget.onSeek(Duration(milliseconds: ms.round()));
                  }
                  setState(() => _drag = null);
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Transport extends StatelessWidget {
  const _Transport({required this.state});
  final VinylState state;
  @override
  Widget build(BuildContext context) {
    final v = context.vinyl;
    final s = state;
    final f = s.playback;
    final loaded = s.queue.isNotEmpty;
    final needsMusic = !loaded && s.library.tracks.isEmpty;
    final emptyCollection = !loaded && !needsMusic && s.visibleTracks.isEmpty;
    return LayoutBuilder(
      builder: (context, b) {
        final w = b.maxWidth;
        final narrow = w < 365;
        final diameter = (w * .19).clamp(57.0, 86.0);
        final side = (w * .227).clamp(50.0, 106.0);
        final showModes = w > 295;
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            if (showModes)
              _Glyph(
                Icons.shuffle_rounded,
                'Shuffle',
                v.toggleShuffle,
                active: s.shuffle,
                size: narrow ? 18 : 21,
              ),
            _Keycap(
              icon: Icons.skip_previous_rounded,
              caption: 'Previous track',
              onTap: loaded ? v.previous : null,
              width: side,
              height: diameter * .685,
            ),
            _Keycap(
              icon: f.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              caption: f.playing
                  ? 'Pause'
                  : needsMusic
                  ? 'Open files'
                  : emptyCollection
                  ? 'Choose collection'
                  : 'Play',
              primary: true,
              onTap: needsMusic
                  ? (s.busy ? null : v.importFiles)
                  : emptyCollection
                  ? () => _collections(context)
                  : v.togglePlay,
              width: diameter,
              height: diameter,
            ),
            _Keycap(
              icon: Icons.skip_next_rounded,
              caption: 'Next track',
              onTap: loaded ? v.next : null,
              width: side,
              height: diameter * .685,
            ),
            if (showModes)
              _Glyph(
                s.repeat == RepeatMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                'Repeat: ${s.repeat.name}',
                v.cycleRepeat,
                active: s.repeat != RepeatMode.off,
                size: narrow ? 18 : 21,
              ),
          ],
        );
      },
    );
  }
}

/// A double-bevel hardware control. Ink response, hover and focus remain
/// native, but the profile, highlights and depth are drawn by the design kit.
class _Keycap extends StatelessWidget {
  const _Keycap({
    required this.icon,
    required this.caption,
    required this.onTap,
    required this.width,
    required this.height,
    this.primary = false,
  });
  final IconData icon;
  final String caption;
  final VoidCallback? onTap;
  final double width, height;
  final bool primary;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(82);
    return Semantics(
      label: caption,
      button: true,
      enabled: onTap != null,
      child: Tooltip(
        message: caption,
        excludeFromSemantics: true,
        child: Container(
          width: width,
          height: math.max(46, height),
          padding: const EdgeInsets.all(3.7),
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              colors: [c.shade, c.glint],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            boxShadow: [
              BoxShadow(
                color: c.glint,
                offset: const Offset(-2, -3),
                blurRadius: 5,
              ),
              BoxShadow(
                color: c.shade,
                offset: const Offset(0, 4),
                blurRadius: 5,
              ),
            ],
            border: Border.all(color: c.glint, width: 1.1),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: c.glint, width: 1.1),
              gradient: LinearGradient(
                colors: [c.wash, c.paper],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              boxShadow: [
                BoxShadow(
                  color: c.shade,
                  offset: const Offset(0, 2),
                  blurRadius: 4,
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: radius,
                child: Icon(
                  icon,
                  color: onTap == null
                      ? c.faint.withValues(alpha: .46)
                      : primary
                      ? c.ink
                      : c.soft,
                  size: primary ? height * .46 : 24,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
