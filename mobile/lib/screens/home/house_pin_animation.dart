import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/geopost_tokens.dart';

/// Small decorative picture on the Home "Your house" card: a house with the
/// orange entrance pin that drops onto the gate, then a gentle pulse about
/// every 4 seconds. No coordinates, no package. Hidden from screen readers.
/// With the system "reduce motion" setting on, it shows the final picture
/// (pin on the gate) and nothing moves.
class HousePinAnimation extends StatefulWidget {
  const HousePinAnimation({
    super.key,
    this.size = const Size(72, 60),
    this.pulseEvery = const Duration(seconds: 4),
  });

  final Size size;
  final Duration pulseEvery;

  @override
  State<HousePinAnimation> createState() => _HousePinAnimationState();
}

class _HousePinAnimationState extends State<HousePinAnimation>
    with TickerProviderStateMixin {
  late final AnimationController _drop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late final Animation<double> _dropCurve = CurvedAnimation(
    parent: _drop,
    curve: Curves.bounceOut,
  );

  // A timer (not a repeating controller) starts each pulse, so the screen
  // is idle between pulses.
  Timer? _timer;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _timer?.cancel();
      _timer = null;
      _drop.value = 1;
      _pulse.value = 0;
      _pulse.stop();
      return;
    }
    if (!_started) {
      _started = true;
      _drop.forward(from: 0);
    }
    _timer ??= Timer.periodic(widget.pulseEvery, (_) {
      if (mounted) _pulse.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _drop.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.fromSize(
        size: widget.size,
        child: AnimatedBuilder(
          animation: Listenable.merge([_drop, _pulse]),
          builder: (context, _) => CustomPaint(
            painter: HousePinPainter(
              drop: _dropCurve.value,
              pulse: _pulse.isAnimating ? _pulse.value : 0,
            ),
          ),
        ),
      ),
    );
  }
}

/// [drop]: 0 = pin above the house, 1 = pin on the gate.
/// [pulse]: 0 = no ring, 0..1 = ring growing and fading.
class HousePinPainter extends CustomPainter {
  const HousePinPainter({required this.drop, required this.pulse});

  final double drop;
  final double pulse;

  // Design box 72 x 60, scaled to the given size.
  static const _w = 72.0;
  static const _h = 60.0;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / _w, size.height / _h);
    canvas.save();
    canvas.translate((size.width - _w * s) / 2, (size.height - _h * s) / 2);
    canvas.scale(s);

    final line = Paint()
      ..color = GeoColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    // Ground.
    canvas.drawLine(const Offset(4, 54), const Offset(68, 54), line..color = GeoColors.stone);
    line.color = GeoColors.ink;

    // House: walls, roof, window.
    final walls = RRect.fromLTRBR(14, 30, 46, 54, const Radius.circular(2));
    canvas.drawRRect(walls, Paint()..color = GeoColors.sand);
    canvas.drawRRect(walls, line);
    final roof = Path()
      ..moveTo(10, 32)
      ..lineTo(30, 16)
      ..lineTo(50, 32);
    canvas.drawPath(roof, line);
    canvas.drawRect(const Rect.fromLTWH(20, 36, 8, 7), line..strokeWidth = 1.2);
    line.strokeWidth = 1.6;
    // Door.
    canvas.drawRect(const Rect.fromLTWH(33, 40, 8, 14), line..strokeWidth = 1.2);
    line.strokeWidth = 1.6;

    // Fence with the gate gap at x 54..62.
    const gate = Offset(58, 54);
    for (final x in [48.0, 52.0, 64.0, 68.0]) {
      canvas.drawLine(Offset(x, 54), Offset(x, 46), line..strokeWidth = 1.2);
    }
    canvas.drawLine(const Offset(46, 48), const Offset(53, 48), line);
    canvas.drawLine(const Offset(63, 48), const Offset(70, 48), line);
    line.strokeWidth = 1.6;

    // Pulse ring at the gate.
    if (pulse > 0 && pulse < 1) {
      canvas.drawCircle(
        gate,
        3 + 9 * pulse,
        Paint()
          ..color = GeoColors.coral.withValues(alpha: 0.45 * (1 - pulse))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    // Entrance pin: tip at the gate when drop == 1, high above at 0.
    final tip = Offset(gate.dx, gate.dy - (1 - drop) * 40);
    if (drop > 0.98) {
      canvas.drawOval(
        Rect.fromCenter(center: gate, width: 8, height: 2.5),
        Paint()..color = GeoColors.ink.withValues(alpha: 0.18),
      );
    }
    final head = Offset(tip.dx, tip.dy - 13);
    final pin = Path()
      ..moveTo(tip.dx, tip.dy)
      ..quadraticBezierTo(tip.dx - 6.5, tip.dy - 7, head.dx - 6, head.dy)
      ..arcToPoint(Offset(head.dx + 6, head.dy), radius: const Radius.circular(6))
      ..quadraticBezierTo(tip.dx + 6.5, tip.dy - 7, tip.dx, tip.dy)
      ..close();
    canvas.drawPath(pin, Paint()..color = GeoColors.coral);
    canvas.drawCircle(head, 2.3, Paint()..color = GeoColors.card);

    canvas.restore();
  }

  @override
  bool shouldRepaint(HousePinPainter old) => old.drop != drop || old.pulse != pulse;
}
