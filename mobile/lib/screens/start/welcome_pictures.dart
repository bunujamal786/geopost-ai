import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/geopost_tokens.dart';

/// The three Welcome pictures (FLOW.md "Welcome pictures"): House ID card
/// with QR, house with pin, delivery route to the pin. They change every
/// 3 seconds; auto-change stops when the user taps a dot or when the system
/// "reduce motion" (disable animations) setting is on.
class WelcomePictures extends StatefulWidget {
  const WelcomePictures({super.key, this.interval = const Duration(seconds: 3)});

  final Duration interval;

  static const labels = [
    'A Digital House ID card with a QR code and a pin badge',
    'A house with a dotted path from the lane to its gate and a pin at the entrance',
    "A delivery partner's route ending at the entrance pin",
  ];

  @override
  State<WelcomePictures> createState() => _WelcomePicturesState();
}

class _WelcomePicturesState extends State<WelcomePictures> {
  int _index = 0;
  bool _userPaused = false;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  void _syncTimer() {
    final shouldRun = !_userPaused && !_reduceMotion;
    if (!shouldRun) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(widget.interval, (_) {
        if (mounted) setState(() => _index = (_index + 1) % 3);
      });
    }
  }

  void _pick(int i) {
    setState(() {
      _index = i;
      _userPaused = true;
    });
    _syncTimer();
  }

  @override
  Widget build(BuildContext context) {
    final painter = switch (_index) {
      0 => const _IdCardPainter(),
      1 => const _HousePainter(),
      _ => const _RoutePainter(),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 130,
          child: Center(
            child: AspectRatio(
              aspectRatio: 342 / 250,
              child: Semantics(
                image: true,
                label: WelcomePictures.labels[_index],
                excludeSemantics: true,
                child: AnimatedSwitcher(
                  duration: _reduceMotion ? Duration.zero : const Duration(milliseconds: 300),
                  child: CustomPaint(
                    key: ValueKey(_index),
                    painter: painter,
                    size: Size.infinite,
                  ),
                ),
              ),
            ),
          ),
        ),
        Semantics(
          label: 'Pictures',
          container: true,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 3; i++)
                Semantics(
                  button: true,
                  selected: i == _index,
                  label: 'Picture ${i + 1}',
                  excludeSemantics: true,
                  onTap: () => _pick(i),
                  child: InkResponse(
                    onTap: () => _pick(i),
                    radius: 24,
                    child: SizedBox.square(
                      dimension: GeoSizes.minTouchTarget,
                      child: Center(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: i == _index ? 22 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: i == _index ? GeoColors.ink : GeoColors.dashed,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Paint _stroke(Color c, double w) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

/// Draws the shared rounded frame and scales the 342 x 250 design box.
abstract class _FramePainter extends CustomPainter {
  const _FramePainter();

  void paintScene(Canvas canvas);

  static final frame = RRect.fromRectAndRadius(
    const Rect.fromLTWH(0.5, 0.5, 341, 249),
    const Radius.circular(GeoRadii.card),
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 342, size.height / 250);
    canvas.drawRRect(frame, Paint()..color = GeoColors.sand);
    canvas.save();
    canvas.clipRRect(frame);
    paintScene(canvas);
    canvas.restore();
    canvas.drawRRect(frame, _stroke(GeoColors.stone, 1));
    canvas.restore();
  }

  void dotted(Canvas canvas, Path path, double radius) {
    final dot = Paint()..color = GeoColors.ink;
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d <= metric.length; d += 8.5) {
        canvas.drawCircle(metric.getTangentForOffset(d)!.position, radius, dot);
      }
    }
  }

  void road(Canvas canvas, Path path) {
    canvas.drawPath(path, _stroke(GeoColors.stone, 17));
    canvas.drawPath(path, _stroke(GeoColors.card, 14));
  }

  void pin(Canvas canvas, Offset c, double halo, double r) {
    canvas.drawCircle(c, halo, Paint()..color = GeoColors.coral.withValues(alpha: 0.16));
    canvas.drawCircle(c, r, Paint()..color = GeoColors.coral);
    canvas.drawCircle(c, r, _stroke(GeoColors.card, 3));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Picture 1: ID card with a decorative QR pattern (not a real code).
class _IdCardPainter extends _FramePainter {
  const _IdCardPainter();

  @override
  void paintScene(Canvas canvas) {
    canvas.save();
    canvas.translate(96, 48);
    canvas.rotate(-0.07);
    final card = RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 150, 160), const Radius.circular(18));
    canvas.drawRRect(card.shift(const Offset(6, 10)), Paint()..color = GeoColors.ink.withValues(alpha: 0.08));
    canvas.drawRRect(card, Paint()..color = GeoColors.card);
    canvas.drawRRect(card, _stroke(GeoColors.stone, 1.5));
    canvas.drawCircle(const Offset(18, 20), 3.5, Paint()..color = GeoColors.coral);
    final ink = Paint()..color = GeoColors.ink;
    // Finder squares and a fixed decorative module pattern.
    for (final o in const [Offset(43, 36), Offset(85, 36), Offset(43, 78)]) {
      canvas.drawRRect(RRect.fromRectAndRadius(o & const Size(21, 21), const Radius.circular(3)), _stroke(GeoColors.ink, 3));
      canvas.drawRect((o + const Offset(7, 7)) & const Size(7, 7), ink);
    }
    const modules = [
      [28, 0], [28, 7], [28, 14], [0, 21], [14, 21], [21, 21], [35, 21], [21, 28],
      [42, 28], [49, 28], [7, 35], [21, 35], [35, 35], [56, 35], [21, 42], [35, 42],
      [42, 42], [56, 42], [28, 49], [42, 49], [35, 56], [56, 56],
    ];
    for (final m in modules) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(43.0 + m[0], 36.0 + m[1], 6, 6), const Radius.circular(1)),
        ink,
      );
    }
    final bar = Paint()..color = GeoColors.stone;
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(35, 112, 80, 9), const Radius.circular(4)), bar);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(45, 132, 60, 7), const Radius.circular(3)), bar);
    canvas.restore();
    pin(canvas, const Offset(258, 62), 22, 9);
  }
}

/// Picture 2: house with a dotted path and the entrance pin.
class _HousePainter extends _FramePainter {
  const _HousePainter();

  @override
  void paintScene(Canvas canvas) {
    road(canvas, Path()
      ..moveTo(-10, 196)
      ..cubicTo(80, 176, 170, 188, 352, 150));
    dotted(canvas, Path()
      ..moveTo(118, 183)
      ..cubicTo(130, 160, 160, 150, 190, 142), 1.5);
    final house = Path()
      ..moveTo(150, 128)
      ..lineTo(150, 74)
      ..lineTo(214, 36)
      ..lineTo(278, 74)
      ..lineTo(278, 128)
      ..close();
    canvas.drawPath(house, Paint()..color = GeoColors.card);
    final line = _stroke(GeoColors.text, 2);
    canvas.drawPath(house, line);
    for (final r in const [
      Rect.fromLTWH(198, 94, 32, 34),
      Rect.fromLTWH(164, 88, 20, 18),
      Rect.fromLTWH(244, 88, 20, 18),
    ]) {
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(3));
      canvas.drawRRect(rr, Paint()..color = GeoColors.sand);
      canvas.drawRRect(rr, line);
    }
    pin(canvas, const Offset(190, 142), 20, 8);
    canvas.drawCircle(const Offset(118, 183), 6, Paint()..color = GeoColors.ink);
    canvas.drawCircle(const Offset(118, 183), 6, _stroke(GeoColors.card, 3));
  }
}

/// Picture 3: a delivery route ending at the entrance pin.
class _RoutePainter extends _FramePainter {
  const _RoutePainter();

  @override
  void paintScene(Canvas canvas) {
    final block = Paint()..color = const Color(0xFFE6E1D5);
    for (final r in const [
      Rect.fromLTWH(24, 30, 90, 62),
      Rect.fromLTWH(226, 34, 86, 58),
      Rect.fromLTWH(40, 150, 110, 70),
    ]) {
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(10)), block);
    }
    road(canvas, Path()
      ..moveTo(-10, 190)
      ..cubicTo(80, 170, 170, 190, 352, 150));
    road(canvas, Path()
      ..moveTo(170, -10)
      ..cubicTo(176, 80, 164, 150, 172, 260));
    dotted(canvas, Path()
      ..moveTo(30, 196)
      ..cubicTo(90, 182, 140, 178, 170, 174)
      ..cubicTo(171, 120, 172, 80, 200, 64)
      ..cubicTo(228, 56, 250, 56, 272, 56), 1.75);
    canvas.drawCircle(const Offset(30, 196), 7, Paint()..color = GeoColors.ink);
    canvas.drawCircle(const Offset(30, 196), 7, _stroke(GeoColors.card, 3));
    pin(canvas, const Offset(272, 56), 22, 10);
  }
}
