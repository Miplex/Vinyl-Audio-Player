part of 'vinyl_shell.dart';

class _MusicLibrary extends StatelessWidget {
  const _MusicLibrary({required this.toRecord, required this.dual});
  final VoidCallback toRecord;
  final bool dual;

  @override
  Widget build(BuildContext context) {
    final v = context.vinyl;
    return BlocBuilder<VinylCubit, VinylState>(
      buildWhen: (a, b) =>
          a.library != b.library ||
          a.busy != b.busy ||
          a.view != b.view ||
          a.playlistId != b.playlistId ||
          a.sort != b.sort ||
          a.query != b.query ||
          a.genre != b.genre ||
          a.track?.id != b.track?.id ||
          a.playback.playing != b.playback.playing,
      builder: (context, s) {
        final tracks = s.visibleTracks;
        final hasFilters = s.query.isNotEmpty || s.genre.isNotEmpty;
        final playlist = s.library.playlists
            .where((p) => p.id == s.playlistId)
            .firstOrNull;
        final title = switch (s.view) {
          LibraryView.all => 'Music Library',
          LibraryView.favorites => 'Favorites',
          LibraryView.history => 'History',
          LibraryView.recent => 'Recently added',
          LibraryView.playlist => playlist?.name ?? 'Playlist',
        };
        final c = context.colors;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
              child: Row(
                children: [
                  if (s.view != LibraryView.all)
                    _Glyph(
                      Icons.chevron_left_rounded,
                      'All tracks',
                      () => v.setView(LibraryView.all),
                    ),
                  Expanded(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        minimumSize: const Size(0, 44),
                        alignment: Alignment.centerLeft,
                        foregroundColor: c.ink,
                      ),
                      onPressed: () => _collections(context),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: _Text(
                              title,
                              size: 18,
                              weight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 3),
                          Icon(
                            Icons.expand_more_rounded,
                            size: 17,
                            color: c.faint,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (s.library.tracks.isNotEmpty)
                    _Glyph(
                      Icons.search_rounded,
                      'Search and filter',
                      () => _search(context),
                      active: hasFilters,
                    ),
                  _Glyph(
                    Icons.add_rounded,
                    'Add music',
                    s.busy ? null : () => _sources(context),
                    size: 24,
                  ),
                  _Glyph(
                    Icons.tune_rounded,
                    'Settings',
                    () => _settings(context),
                    size: 20,
                  ),
                ],
              ),
            ),
            if (s.busy)
              LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: c.wash,
                color: c.faint,
              ),
            if (hasFilters)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: _Text(
                        [
                          s.query,
                          s.genre,
                          '${tracks.length} matches',
                        ].where((e) => e.isNotEmpty).join(' · '),
                        color: c.soft,
                      ),
                    ),
                    _Glyph(Icons.close_rounded, 'Clear search', () {
                      v.setGenre('');
                      v.setQuery('');
                    }, size: 19),
                  ],
                ),
              ),
            Expanded(
              child: tracks.isEmpty
                  ? _NoTracks(
                      view: s.view,
                      empty: s.library.tracks.isEmpty,
                      filtered: hasFilters,
                      busy: s.busy,
                    )
                  : _RecordWheel(
                      key: ValueKey((
                        s.view,
                        s.playlistId,
                        s.query,
                        s.genre,
                        s.sort,
                      )),
                      tracks: tracks,
                      track: s.track,
                      playing: s.playback.playing,
                      onPlay: (t) {
                        if (s.track?.id == t.id) {
                          v.togglePlay();
                        } else {
                          v.selectTrack(t);
                        }
                        toRecord();
                      },
                      onDetails: (t) => _trackMenu(context, t),
                    ),
            ),
            if (!dual && s.track != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13),
                child: Material(
                  color: c.paper,
                  shape: StadiumBorder(side: BorderSide(color: c.edge)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: toRecord,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        left: 9,
                        top: 4,
                        bottom: 4,
                        right: 5,
                      ),
                      child: Row(
                        children: [
                          _Sleeve(s.track!, size: 34),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _Text(
                              s.track!.title,
                              weight: FontWeight.w600,
                            ),
                          ),
                          _Glyph(
                            s.playback.playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            s.playback.playing ? 'Pause' : 'Play',
                            v.togglePlay,
                          ),
                          _Glyph(Icons.skip_next_rounded, 'Next', v.next),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [c.surface, c.paper],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _Glyph(
                      Icons.library_music_outlined,
                      'Library and playlists',
                      () => _collections(context),
                      size: 21,
                    ),
                    Semantics(
                      button: true,
                      label: dual ? 'Play queue' : 'Now playing',
                      child: Tooltip(
                        message: dual ? 'Play queue' : 'Now playing',
                        child: InkResponse(
                          radius: 23,
                          onTap: dual ? () => _queue(context) : toRecord,
                          child: SizedBox.square(
                            dimension: 46,
                            child: CustomPaint(painter: _OrbitMark(c.ink)),
                          ),
                        ),
                      ),
                    ),
                    _Glyph(
                      s.view == LibraryView.favorites
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      'Favorites',
                      () => v.setView(
                        s.view == LibraryView.favorites
                            ? LibraryView.all
                            : LibraryView.favorites,
                      ),
                      size: 22,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _OrbitMark extends CustomPainter {
  const _OrbitMark(this.ink);
  final Color ink;
  @override
  void paint(Canvas c, Size size) {
    c.translate(size.width / 2, size.height / 2);
    c.rotate(-.5);
    c.drawCircle(Offset.zero, 9, Paint()..color = ink);
    final orbit = Rect.fromCenter(center: Offset.zero, width: 26, height: 8);
    c.drawOval(
      orbit,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    c.drawArc(
      orbit,
      .83,
      1.5,
      false,
      Paint()
        ..color = ink.computeLuminance() > .5 ? Colors.black : Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(_OrbitMark old) => old.ink != ink;
}

class _NoTracks extends StatelessWidget {
  const _NoTracks({
    required this.empty,
    required this.filtered,
    required this.busy,
    required this.view,
  });
  final bool empty, filtered, busy;
  final LibraryView view;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = context.vinyl;
    final message = filtered
        ? 'No matches'
        : empty
        ? 'Your music, on vinyl'
        : switch (view) {
            LibraryView.favorites => 'No favorites yet',
            LibraryView.history => 'No plays yet',
            LibraryView.playlist => 'This playlist is empty',
            _ => 'Your library is empty',
          };
    final hint = filtered
        ? 'Try a different search or genre.'
        : empty
        ? 'Open local tracks or add a music folder.'
        : switch (view) {
            LibraryView.favorites =>
              'Tap the heart in Now playing to save a record here.',
            LibraryView.history => 'Tracks appear here when you play them.',
            LibraryView.playlist =>
              'Open a track’s menu to add it to this playlist.',
            _ => 'Open a track to get started.',
          };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 97,
              child: CustomPaint(painter: _EmptyArt(c)),
            ),
            const SizedBox(height: 24),
            _Text(
              message,
              size: 22,
              weight: FontWeight.w600,
              max: 2,
              center: true,
            ),
            const SizedBox(height: 8),
            _Text(hint, size: 14, color: c.soft, max: 4, center: true),
            const SizedBox(height: 24),
            if (empty && !filtered)
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 9,
                runSpacing: 8,
                children: [
                  _Pill(
                    'Open files',
                    busy ? null : v.importFiles,
                    icon: Icons.add_rounded,
                    solid: true,
                  ),
                  _Pill(
                    'Add folder',
                    busy ? null : v.addFolder,
                    icon: Icons.create_new_folder_outlined,
                  ),
                ],
              )
            else
              _Pill(filtered ? 'Clear filters' : 'All tracks', () {
                if (filtered) {
                  v.setQuery('');
                  v.setGenre('');
                } else {
                  v.setView(LibraryView.all);
                }
              }),
          ],
        ),
      ),
    );
  }
}

class _EmptyArt extends CustomPainter {
  const _EmptyArt(this.c);
  final _Ink c;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(42, 49);
    canvas.rotate(-.18);
    const center = Offset(23, 3);
    canvas.drawCircle(center, 36, Paint()..color = const Color(0xff15151d));
    for (double r = 17; r < 36; r += 3) {
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = const Color(0x50b2b9d2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .55,
      );
    }
    canvas.drawCircle(center, 13, Paint()..color = const Color(0xffb7bdcc));
    const bounds = Rect.fromLTWH(-41, -36, 74, 74);
    final sleeve = RRect.fromRectAndRadius(bounds, const Radius.circular(6));
    canvas.drawRRect(
      sleeve.shift(const Offset(2, 5)),
      Paint()
        ..color = c.shade
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawRRect(
      sleeve,
      Paint()
        ..shader = LinearGradient(
          colors: [c.paper, c.halo],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(bounds),
    );
    canvas.drawRRect(
      sleeve,
      Paint()
        ..color = c.glint
        ..style = PaintingStyle.stroke,
    );
    canvas.translate(-27, -22);
    _OrbitMark(c.ink).paint(canvas, const Size.square(46));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EmptyArt old) => old.c.dark != c.dark;
}

/// Continuous vertical scrolling remains native; a transform on only the
/// visible items describes the tangent of a record crate as the user browses.
class _RecordWheel extends StatefulWidget {
  const _RecordWheel({
    super.key,
    required this.tracks,
    required this.track,
    required this.playing,
    required this.onPlay,
    required this.onDetails,
  });
  final List<Track> tracks;
  final Track? track;
  final bool playing;
  final ValueChanged<Track> onPlay, onDetails;

  @override
  State<_RecordWheel> createState() => _RecordWheelState();
}

class _RecordWheelState extends State<_RecordWheel> {
  ScrollController? _scroll;
  double _extent = 0;
  int? _hovered;

  @override
  void didUpdateWidget(_RecordWheel old) {
    super.didUpdateWidget(old);
    if (widget.track?.id != old.track?.id && widget.track != null) {
      final i = widget.tracks.indexWhere((e) => e.id == widget.track?.id);
      if (i >= 0) _focus(i);
    }
  }

  void _focus(int i) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(_scroll?.hasClients ?? false)) return;
      final target = (i * _extent).clamp(
        0.0,
        _scroll!.position.maxScrollExtent,
      );
      if (MediaQuery.disableAnimationsOf(context) ||
          (target - _scroll!.offset).abs() > _extent * 10) {
        _scroll!.jumpTo(target);
      } else {
        _scroll!.animateTo(
          target,
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final h = box.maxHeight, w = box.maxWidth;
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final extent = math.max((w * .285).clamp(87.0, 129.0), 64 * scale);
      final pad = math.max(0.0, (h - extent) / 2);
      final oldExtent = _extent;
      _extent = extent;
      if (_scroll == null) {
        final active = widget.tracks.indexWhere(
          (t) => t.id == widget.track?.id,
        );
        final first = active >= 0
            ? active
            : math.min(widget.tracks.length ~/ 2, (h / extent / 2).floor());
        _scroll = ScrollController(
          initialScrollOffset: first * extent,
          keepScrollOffset: false,
        );
      } else if (oldExtent != extent && _scroll!.hasClients) {
        _focus((_scroll!.offset / oldExtent).round());
      }
      final controller = _scroll!;
      final c = context.colors;
      final recordSize = math.min(extent * .739, w * .238).clamp(43.0, 100.0);
      final tight = w < 320 || scale > 1.22;
      return Stack(
        children: [
          Positioned.fill(
            child: ListView.builder(
              controller: controller,
              padding: EdgeInsets.symmetric(vertical: pad),
              itemExtent: extent,
              itemCount: widget.tracks.length,
              itemBuilder: (context, i) {
                final t = widget.tracks[i];
                final active = t.id == widget.track?.id;
                final live = active && widget.playing;
                final hovered = _hovered == i;
                return AnimatedBuilder(
                  animation: controller,
                  child: _Sleeve(t, size: recordSize),
                  builder: (context, cover) {
                    final offset = controller.hasClients
                        ? controller.offset
                        : controller.initialScrollOffset;
                    final distance = i - offset / extent;
                    final away = distance.abs();
                    final focus = away < .50 || hovered;
                    final show = focus || active;
                    final tilt = (distance * -.212).clamp(-.57, .57);
                    final mayCurve =
                        w >= 300 && scale <= 1.20 && h > extent * 2.1;
                    final dx = mayCurve
                        ? math.min(w * .252, distance * distance * w * .046)
                        : 0.0;
                    final margin = w * .045;
                    return MouseRegion(
                      onEnter: (_) => setState(() => _hovered = i),
                      onExit: (_) {
                        if (_hovered == i) setState(() => _hovered = null);
                      },
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: margin + dx,
                          right: margin,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Transform.rotate(
                            alignment: Alignment.centerLeft,
                            origin: Offset(recordSize * .5, 0),
                            angle: mayCurve ? tilt : 0,
                            child: Opacity(
                              opacity: active || hovered
                                  ? 1
                                  : (1.22 - away * .26).clamp(.4, 1.0),
                              child: Semantics(
                                selected: active,
                                customSemanticsActions: {
                                  const CustomSemanticsAction(
                                    label: 'Track options',
                                  ): () =>
                                      widget.onDetails(t),
                                },
                                child: GestureDetector(
                                  onSecondaryTap: () => widget.onDetails(t),
                                  onLongPress: () => widget.onDetails(t),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    padding: EdgeInsets.only(
                                      right: show ? 6 : 0,
                                    ),
                                    decoration: BoxDecoration(
                                      color: show
                                          ? c.paper
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(72),
                                      border: Border.all(
                                        color: show
                                            ? c.glint
                                            : Colors.transparent,
                                      ),
                                      boxShadow: show
                                          ? [
                                              BoxShadow(
                                                color: c.shade,
                                                blurRadius: 11,
                                                offset: const Offset(0, 4),
                                              ),
                                            ]
                                          : const [],
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: InkWell(
                                            onTap: () {
                                              _focus(i);
                                              widget.onPlay(t);
                                            },
                                            borderRadius: BorderRadius.circular(
                                              68,
                                            ),
                                            child: Row(
                                              children: [
                                                DecoratedBox(
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: c.wash,
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: c.shade,
                                                        blurRadius: 8,
                                                        offset: const Offset(
                                                          0,
                                                          3,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  child: cover,
                                                ),
                                                SizedBox(width: tight ? 8 : 14),
                                                Expanded(
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      _Text(
                                                        t.title,
                                                        size: tight ? 15 : 17,
                                                        weight: active || focus
                                                            ? FontWeight.w700
                                                            : FontWeight.w500,
                                                      ),
                                                      const SizedBox(height: 4),
                                                      _Text(
                                                        _artist(t),
                                                        size: tight ? 12 : 14,
                                                        color: c.soft,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if (show && away < 1.75) ...[
                                          if (tight || w - dx < 330)
                                            _Glyph(
                                              live
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              live ? 'Pause' : 'Play',
                                              () => widget.onPlay(t),
                                            )
                                          else
                                            TextButton(
                                              style: TextButton.styleFrom(
                                                minimumSize: const Size(52, 36),
                                                backgroundColor: c.wash,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 11,
                                                    ),
                                                foregroundColor: c.ink,
                                              ),
                                              onPressed: () => widget.onPlay(t),
                                              child: _Text(
                                                live ? 'Pause' : 'Play',
                                                size: 13,
                                                weight: FontWeight.w600,
                                              ),
                                            ),
                                          _Glyph(
                                            Icons.more_horiz_rounded,
                                            'Track options',
                                            () => widget.onDetails(t),
                                            size: 18,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          for (final top in [true, false])
            Positioned(
              left: 0,
              right: 0,
              top: top ? 0 : null,
              bottom: top ? null : 0,
              height: h * .11,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                      end: top ? Alignment.bottomCenter : Alignment.topCenter,
                      colors: [c.surface, c.surface.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
