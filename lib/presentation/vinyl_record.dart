import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// A physical dial, not a time source. Only the player's confirmed playing
/// flag moves it. The stationary highlights stay fixed relative to the light.
class VinylRecord extends StatefulWidget {
  final Widget? label;
  final bool playing;
  final double rpm;
  final double progress;

  const VinylRecord({
    super.key,
    this.label,
    required this.playing,
    required this.rpm,
    required this.progress,
  });

  @override
  State<VinylRecord> createState() => _VinylRecordState();
}

class _VinylRecordState extends State<VinylRecord>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_turn);
  }

  final ValueNotifier<double> _angle = ValueNotifier(0);
  Duration _previous = Duration.zero;
  double _speed = 0;
  bool _reduceMotion = false;

  double get _target => widget.playing && !_reduceMotion ? widget.rpm / 60 : 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(covariant VinylRecord oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rpm != widget.rpm || oldWidget.playing != widget.playing) {
      _sync();
    }
  }

  void _sync() {
    if (_reduceMotion) {
      _ticker.stop();
      _speed = 0;
    } else if (_speed != _target && !_ticker.isActive) {
      _previous = Duration.zero;
      _ticker.start();
    }
  }

  void _turn(Duration elapsed) {
    // Clamp the first frame after resuming a hidden window.
    final dt = ((elapsed - _previous).inMicroseconds / 1e6).clamp(0.0, .06);
    _previous = elapsed;
    final step = math.max(.42, widget.rpm / 60) * dt * 2.3;
    _speed += (_target - _speed).clamp(-step, step);
    _angle.value = (_angle.value + _speed * dt * math.pi * 2) % (math.pi * 2);
    if (_target == 0 && _speed.abs() < .00001) {
      _speed = 0;
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _angle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final engaged = widget.playing;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(
            builder: (context, size) {
              final d = size.biggest.shortestSide;
              return Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(child: CustomPaint(painter: _Deck(dark))),
                  Center(
                    child: SizedBox.square(
                      dimension: d * .764,
                      child: ValueListenableBuilder<double>(
                        valueListenable: _angle,
                        builder: (context, angle, disc) =>
                            Transform.rotate(angle: angle, child: disc),
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: const _Grooves(),
                            child: Center(
                              child: SizedBox.square(
                                dimension: d * .257,
                                child: ClipOval(
                                  child:
                                      widget.label ??
                                      const DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              Color(0xffececea),
                                              Color(0xffcfceca),
                                            ],
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                          ),
                                        ),
                                      ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const RepaintBoundary(
                    child: CustomPaint(painter: _Reflections()),
                  ),
                  RepaintBoundary(
                    child: TweenAnimationBuilder<double>(
                      duration: Duration(milliseconds: _reduceMotion ? 0 : 530),
                      curve: Curves.easeInOutCubic,
                      tween: Tween(
                        end: engaged
                            ? .245 + widget.progress.clamp(0, 1) * .345
                            : 0,
                      ),
                      builder: (_, tilt, _) =>
                          CustomPaint(painter: _ToneArm(tilt)),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

abstract class _SquarePainter extends CustomPainter {
  const _SquarePainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    final scale = size.shortestSide / 1000;
    canvas.scale(scale);
    draw(canvas);
    canvas.restore();
  }

  void draw(Canvas canvas);
  Paint ink(int argb) => Paint()..color = Color(argb);
  Paint pen(int argb, double width) => ink(argb)
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;
  Paint shadow(double blur, int color) =>
      ink(color)..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);

  Paint gradient(Rect rect, List<int> colors, {bool vertical = false}) =>
      Paint()
        ..shader = LinearGradient(
          begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
          end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
          colors: colors.map(Color.new).toList(),
        ).createShader(rect);

  static const spindle = Offset(500, 500);
}

class _Deck extends _SquarePainter {
  final bool dark;
  const _Deck(this.dark);

  @override
  void draw(Canvas c) {
    const bounds = Rect.fromLTWH(4, 4, 992, 992);
    final frame = RRect.fromRectAndRadius(bounds, const Radius.circular(44));
    c.drawRRect(
      frame,
      gradient(
        bounds,
        dark
            ? [0xff414653, 0xff303441, 0xff383b43]
            : [0xffe9edf2, 0xffdce1e9, 0xffe7ecf2],
        vertical: true,
      ),
    );
    c.drawRRect(frame.deflate(4), pen(dark ? 0x20ffffff : 0xafffffff, 4));
    c.drawRRect(frame, pen(dark ? 0xff191b24 : 0xffb1b7bc, 2));
    c.drawCircle(const Offset(493, 517), 389, shadow(24, 0x480f151b));
    c.drawCircle(const Offset(496, 505), 384, shadow(6, 0x660b1220));
    c.drawCircle(_SquarePainter.spindle, 386, ink(0xff9fa3ac));
    c.drawCircle(_SquarePainter.spindle, 383, pen(0xff252630, 3.5));

    for (final x in [113.0, 883.0]) {
      final center = Offset(x, 882);
      final area = Rect.fromCircle(center: center, radius: 65);
      c.drawCircle(center + const Offset(0, 5), 62, shadow(4, 0x453d4850));
      c.drawCircle(center, 64, ink(0xff6b717e));
      c.drawCircle(
        center,
        61,
        gradient(
          area,
          dark ? [0xff303443, 0xff616775] : [0xfff9fbfc, 0xffd6dce4],
          vertical: true,
        ),
      );
      c.drawCircle(center, 59, pen(0x66ffffff, 3));
      if (x < 500) {
        for (var i = 0; i < 3; i++) {
          c.drawLine(
            center,
            center +
                Offset.fromDirection(math.pi / 2 + 2 * math.pi * i / 3, 61),
            pen(dark ? 0xff1f222e : 0xff727983, 2.4),
          );
        }
      } else {
        c.drawLine(
          center + const Offset(0, -52),
          center + const Offset(0, -34),
          pen(0xff747985, 3),
        );
      }
    }
    // Pivot base and arm rest.
    final plinth = Path()
      ..moveTo(905, 42)
      ..lineTo(795, 42)
      ..cubicTo(689, 42, 687, 129, 754, 161)
      ..lineTo(844, 224)
      ..lineTo(884, 327)
      ..quadraticBezierTo(950, 365, 956, 307)
      ..lineTo(956, 106)
      ..quadraticBezierTo(956, 46, 905, 42)
      ..close();
    c.drawPath(plinth, pen(dark ? 0xff202838 : 0xffb6bdc6, 2.3));
    c.drawPath(plinth.shift(const Offset(2, 3)), pen(0x76ffffff, 2));
    c.drawCircle(const Offset(772, 88), 11, ink(0xffa8afb9));
    c.drawCircle(const Offset(772, 88), 6, ink(0xff272e38));
    c.drawLine(
      const Offset(850, 284),
      const Offset(972, 284),
      pen(0xff515660, 6),
    );
    c.drawLine(
      const Offset(942, 279),
      const Offset(981, 279),
      pen(0xffebebed, 4),
    );
    c.drawRect(const Rect.fromLTWH(903, 269, 13, 31), ink(0xff242a30));
    c.drawRect(const Rect.fromLTWH(916, 272, 6, 21), ink(0xffb8c0c8));
  }

  @override
  bool shouldRepaint(_Deck oldDelegate) => oldDelegate.dark != dark;
}

class _Grooves extends _SquarePainter {
  const _Grooves();

  @override
  void draw(Canvas c) {
    const mid = _SquarePainter.spindle;
    c.drawCircle(mid, 500, ink(0xff06070b));
    for (var i = 0; i < 114; i++) {
      final radius = 493 - i * 2.6;
      final a = (11 + 7 * math.sin(i * .54) + 5 * math.sin(i * 1.3)).round();
      c.drawCircle(
        mid,
        radius,
        pen((a << 24) | 0x00b6bed2, i % 29 == 0 ? 2.9 : 1.25),
      );
    }
    for (final r in [193.0, 196.0, 253.0, 329.0, 423.0, 480.0, 498.0]) {
      c.drawCircle(mid, r, pen(0x5a000005, 3));
      c.drawCircle(mid, r - 1.7, pen(0x28a3a9be, 1.2));
    }
    c.drawCircle(mid, 169, pen(0x6a969598, 2));
    final mark = Rect.fromCircle(center: mid, radius: 184);
    c.drawArc(mark, math.pi * .7, .25, false, pen(0x7fd4d1cb, 2.4));
    c.drawArc(mark, math.pi * .8, .045, false, pen(0x8fd4d1cb, 2.4));
  }

  @override
  bool shouldRepaint(_Grooves oldDelegate) => false;
}

class _Reflections extends _SquarePainter {
  const _Reflections();

  @override
  void draw(Canvas c) {
    const mid = _SquarePainter.spindle;
    const area = Rect.fromLTWH(118, 118, 764, 764);
    final ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(area)
      ..addOval(Rect.fromCircle(center: mid, radius: 132));
    c.save();
    c.clipPath(ring);
    final sheen = Paint()
      ..shader = const SweepGradient(
        transform: GradientRotation(-.75),
        stops: [
          0,
          .015,
          .038,
          .07,
          .16,
          .265,
          .34,
          .413,
          .46,
          .485,
          .5,
          .52,
          .56,
          .68,
          .75,
          .8,
          .86,
          .92,
          .963,
          .99,
          1,
        ],
        colors: [
          Color(0x82e5eaff),
          Color(0x51d6dff6),
          Color(0x229fa5c8),
          Color(0x071b1f25),
          Color(0x00000000),
          Color(0x20a1afc5),
          Color(0x01000000),
          Color(0x00000000),
          Color(0x2c9eabbe),
          Color(0x53bfc8d4),
          Color(0x61bac6cf),
          Color(0x42c7cdda),
          Color(0x0bc2c9da),
          Color(0x02000000),
          Color(0x1a9aa8b0),
          Color(0x0b677181),
          Color(0x01000000),
          Color(0x038995a2),
          Color(0x2bd5dbe8),
          Color(0x73dbe2f3),
          Color(0x82e5eaff),
        ],
      ).createShader(area);
    c.drawCircle(mid, 382, sheen);
    c.drawCircle(
      mid,
      382,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xdf06070b),
            Color(0xc006070b),
            Color(0x1d090a0f),
            Color(0x00000000),
            Color(0x8e040509),
          ],
          stops: [0, .44, .64, .85, 1],
        ).createShader(area),
    );
    for (var r = 212.0; r < 381; r += 3.1) {
      c.drawCircle(mid, r, pen(0x2300010a, 1.4));
    }
    c.restore();
    c.drawCircle(mid, 10, ink(0x6a000000));
    c.drawCircle(
      mid,
      7.7,
      gradient(Rect.fromCircle(center: mid, radius: 8), [
        0xffa0a4a9,
        0xfff4f8f8,
        0xffbdbec2,
      ]),
    );
  }

  @override
  bool shouldRepaint(_Reflections oldDelegate) => false;
}

class _ToneArm extends _SquarePainter {
  final double tilt;
  const _ToneArm(this.tilt);

  @override
  void draw(Canvas c) {
    c.translate(908, 164);
    c.rotate(tilt - .055);
    final rail = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-13, -126, 26, 628),
      const Radius.circular(6),
    );
    c.drawRRect(rail.shift(const Offset(-9, 7)), shadow(9, 0x4e000000));
    c.drawRRect(
      rail,
      gradient(rail.outerRect, [
        0xff101522,
        0xff56606a,
        0xff10121d,
        0xff070a11,
      ]),
    );
    c.drawLine(
      const Offset(-14, 48),
      const Offset(-14, 470),
      pen(0x77ffffff, 1),
    );
    c.drawRect(const Rect.fromLTWH(-16, 328, 32, 24), ink(0xff911920));
    c.drawRect(const Rect.fromLTWH(-9, 328, 20, 24), ink(0xff2a141c));
    const weight = Rect.fromLTWH(-42, -150, 84, 58);
    c.drawRect(weight.shift(const Offset(-5, 6)), shadow(9, 0x44000000));
    c.drawRect(
      weight,
      gradient(weight, [
        0xff363d49,
        0xffb9c1c8,
        0xffedf1f4,
        0xff9ba0a4,
        0xff545866,
      ]),
    );
    c.drawCircle(const Offset(0, -128), 6, ink(0xff19222c));
    c.drawCircle(const Offset(-4, 5), 65, shadow(8, 0x40000000));
    c.drawCircle(Offset.zero, 65, ink(0xffb7bcc7));
    c.drawCircle(
      Offset.zero,
      62,
      gradient(Rect.fromCircle(center: Offset.zero, radius: 62), [
        0xffc6cfd7,
        0xfff8fbff,
        0xffd2d8de,
      ]),
    );
    c.drawCircle(Offset.zero, 53, ink(0xffeeeff0));
    c.drawCircle(Offset.zero, 52, pen(0xd8ffffff, 2));
    c.translate(0, 482);
    c.rotate(.30);
    const head = Rect.fromLTWH(-22, 0, 44, 95);
    c.drawRect(head.shift(const Offset(-5, 5)), shadow(6, 0x51000000));
    c.drawRect(head, gradient(head, [0xff11141c, 0xff434b57, 0xff171b24]));
    c.drawRect(const Rect.fromLTWH(-24, 0, 48, 5), ink(0xffb3b4b7));
    for (final y in [51.0, 76.0]) {
      c.drawCircle(Offset(0, y), 4, ink(0xfff8fbff));
    }
    c.drawPath(
      Path()
        ..moveTo(22, 62)
        ..lineTo(47, 67)
        ..lineTo(71, 94),
      pen(0xff232630, 4),
    );
  }

  @override
  bool shouldRepaint(_ToneArm oldDelegate) => oldDelegate.tilt != tilt;
}
