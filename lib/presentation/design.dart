part of 'vinyl_shell.dart';

/// Restrained warm silver surfaces, graphite text and a cool wall.
class _Ink {
  const _Ink(this.dark);
  final bool dark;
  Color get wall => dark ? const Color(0xff171721) : const Color(0xffd5d3e9);
  Color get halo => dark ? const Color(0xff252533) : const Color(0xffe5e5f3);
  Color get surface => dark ? const Color(0xff252732) : const Color(0xfff5f7fe);
  Color get paper => dark ? const Color(0xff323541) : const Color(0xfffdfdff);
  Color get wash => dark ? const Color(0xff303341) : const Color(0xffeaedf7);
  Color get ink => dark ? const Color(0xfff6f6fc) : const Color(0xff12131a);
  Color get soft => dark ? const Color(0xffbcc0d0) : const Color(0xff505664);
  Color get faint => dark ? const Color(0xffa5abba) : const Color(0xff787f90);
  Color get edge => dark ? const Color(0x25ffffff) : const Color(0x16868ba0);
  Color get glint => dark ? const Color(0x24ffffff) : const Color(0xfaffffff);
  Color get shade => dark ? const Color(0x45000000) : const Color(0x197886a1);
  Color get alert => dark ? const Color(0xffffb8ae) : const Color(0xff96372a);
}

extension _VinylContext on BuildContext {
  _Ink get colors => _Ink(Theme.of(this).brightness == Brightness.dark);
  VinylCubit get vinyl => read<VinylCubit>();
  bool get desktop => Theme.of(this).platform != TargetPlatform.android;
}

String _time(Duration d) {
  final s = math.max(0, d.inSeconds);
  final h = s ~/ 3600;
  final minutes = (s ~/ 60 % 60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final seconds = (s % 60).toString().padLeft(2, '0');
  return h == 0 ? '$minutes:$seconds' : '$h:$minutes:$seconds';
}

Duration _duration(VinylState state) => state.playback.duration > Duration.zero
    ? state.playback.duration
    : state.track?.duration ?? Duration.zero;

String _artist(Track t) =>
    t.artist.trim().isEmpty ? 'Unknown artist' : t.artist;

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(
      MediaQuery.sizeOf(context).width < 490 ? 24 : 31,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [
          BoxShadow(
            color: context.colors.shade,
            offset: const Offset(0, 13),
            blurRadius: 25,
          ),
        ],
      ),
      child: Material(
        color: context.colors.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: r,
        child: child,
      ),
    );
  }
}

class _Glyph extends StatelessWidget {
  const _Glyph(
    this.icon,
    this.caption,
    this.onTap, {
    this.active = false,
    this.size = 22,
  });
  final IconData icon;
  final String caption;
  final VoidCallback? onTap;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return IconButton(
      tooltip: caption,
      iconSize: size,
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: active ? c.wash : null,
        foregroundColor: active ? c.ink : c.soft,
        disabledForegroundColor: c.faint.withValues(alpha: .45),
        hoverColor: c.edge,
      ),
      icon: Icon(icon),
      onPressed: onTap,
    );
  }
}

class _Text extends StatelessWidget {
  const _Text(
    this.label, {
    this.size = 14,
    this.weight = FontWeight.w400,
    this.color,
    this.max = 1,
    this.center = false,
    this.tabular = false,
  });
  final String label;
  final double size;
  final FontWeight weight;
  final Color? color;
  final int max;
  final bool center;
  final bool tabular;

  @override
  Widget build(BuildContext context) => Text(
    label,
    maxLines: max,
    textAlign: center ? TextAlign.center : TextAlign.start,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size,
      fontWeight: weight,
      height: 1.25,
      letterSpacing: size >= 18 ? -.6 : -.18,
      color: color ?? context.colors.ink,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill(this.caption, this.onTap, {this.icon, this.solid = false});
  final String caption;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool solid;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: solid ? c.surface : c.ink,
        backgroundColor: solid ? c.ink : c.paper,
        disabledForegroundColor: c.faint,
        padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 12),
        minimumSize: const Size(50, 44),
        shape: StadiumBorder(side: BorderSide(color: c.edge)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 19), const SizedBox(width: 7)],
          Flexible(
            child: Text(
              caption,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// Thumbnail cache is bounded at decode time; full-resolution artwork never
/// participates in row layout. A missing/corrupt image gets an original sleeve.
class _Sleeve extends StatelessWidget {
  const _Sleeve(this.track, {this.size = 70});
  final Track track;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = CustomPaint(
      painter: _SleeveInk(
        (track.album.isEmpty ? track.title : track.album).hashCode,
      ),
    );
    final px = (size * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(
      64,
      256,
    );
    final image = track.artwork;
    final path = track.artworkPath;
    Widget error(BuildContext context, Object error, StackTrace? trace) =>
        fallback;
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: image != null && image.isNotEmpty
            ? Image.memory(
                image,
                fit: BoxFit.cover,
                cacheWidth: px,
                errorBuilder: error,
              )
            : path != null && path.isNotEmpty
            ? Image.file(
                File(path),
                fit: BoxFit.cover,
                cacheWidth: px,
                errorBuilder: error,
              )
            : fallback,
      ),
    );
  }
}

class _SleeveInk extends CustomPainter {
  const _SleeveInk(this.hash);
  final int hash;

  static const _colors = [
    [0xff222631, 0xffe2dacb, 0xff996654],
    [0xffdddfd9, 0xff20272c, 0xffb0ac72],
    [0xffc4b7a6, 0xff623931, 0xffd5dadc],
    [0xffccd6dc, 0xff263b49, 0xffefb976],
    [0xff1d1b20, 0xfff5ede6, 0xffb48186],
    [0xffdcd6ef, 0xff494460, 0xfffcfbfe],
    [0xffd9ddcd, 0xff344844, 0xffd39f78],
    [0xff191b1f, 0xffc6d3eb, 0xffbfc1b3],
  ];

  @override
  void paint(Canvas c, Size size) {
    final set = _colors[hash % _colors.length];
    final s = size.shortestSide;
    c.save();
    c.scale(s / 100);
    c.drawPaint(Paint()..color = Color(set[0]));
    c.translate(50, 50);
    c.rotate((hash % 19) * math.pi / 19);
    final fg = Paint()..color = Color(set[1]);
    final acc = Paint()..color = Color(set[2]);
    switch ((hash >> 4) % 4) {
      case 0:
        for (var i = -4; i <= 4; i++) {
          c.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(i * 13, -40, 8, 80),
              const Radius.circular(4),
            ),
            i == 1 ? acc : fg,
          );
        }
      case 1:
        c.drawCircle(const Offset(0, -16), 24, acc);
        for (var i = 0; i < 14; i++) {
          final j = i * 4.0;
          c.drawRect(Rect.fromLTRB(-58, j, 58, j + 3), fg);
        }
      case 2:
        c.drawPath(
          Path()
            ..moveTo(-65, 35)
            ..lineTo(0, -46)
            ..lineTo(65, 35)
            ..close(),
          fg,
        );
        c.drawCircle(const Offset(-16, 8), 23, acc);
      default:
        for (var i = 2; i < 11; i++) {
          c.drawCircle(
            const Offset(-12, -8),
            i * 5.0,
            fg
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3,
          );
        }
        c.drawCircle(const Offset(-12, -8), 7, acc);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_SleeveInk oldDelegate) => hash != oldDelegate.hash;
}
