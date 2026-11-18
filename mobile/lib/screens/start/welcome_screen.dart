import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';

/// Welcome (docs/design/screens/Welcome.dc.html).
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          const WelcomeIllustration(),
          const SizedBox(height: 26),
          Text('POSTAL ADDRESS INTELLIGENCE', style: GeoText.eyebrow),
          const SizedBox(height: 10),
          Semantics(
            header: true,
            child: Text(
              'Every home, found at the right door.',
              style: GeoText.display,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Register your house once. Delivery partners reach your entrance, '
            'and your location stays private.',
            style: GeoText.bodyGrey,
          ),
          const Spacer(),
          const SizedBox(height: 24),
          PrimaryPillButton(
            label: 'Register your home',
            onPressed: () => context.push(AppRoutes.regAddress),
          ),
          const SizedBox(height: 12),
          OutlinePillButton(
            label: 'Log in',
            onPressed: () => context.push(AppRoutes.login),
          ),
          const SizedBox(height: 16),
          Text(
            'Pilot area · Mongam, Manjeri, Malappuram',
            textAlign: TextAlign.center,
            style: GeoText.note,
          ),
        ],
      ),
    );
  }
}

/// House with a dotted path from the lane to its gate and a pin at the
/// entrance, redrawn from the Welcome design's SVG (342 x 250 view box).
class WelcomeIllustration extends StatelessWidget {
  const WelcomeIllustration({super.key});

  static const semanticLabel =
      'Illustration of a house with a dotted path from the lane to its gate '
      'and a pin at the entrance';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: const AspectRatio(
        aspectRatio: 342 / 250,
        child: CustomPaint(painter: _WelcomePainter()),
      ),
    );
  }
}

class _WelcomePainter extends CustomPainter {
  const _WelcomePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 342;
    canvas.save();
    canvas.scale(scale);

    final frame = RRect.fromRectAndRadius(
      const Rect.fromLTWH(0.5, 0.5, 341, 249),
      const Radius.circular(GeoRadii.card),
    );
    canvas.drawRRect(frame, Paint()..color = GeoColors.sand);
    canvas.save();
    canvas.clipRRect(frame);

    Paint stroke(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Lane.
    final lane = Path()
      ..moveTo(-10, 196)
      ..cubicTo(80, 176, 170, 188, 352, 150);
    canvas.drawPath(lane, stroke(GeoColors.stone, 17));
    canvas.drawPath(lane, stroke(GeoColors.card, 14));

    // Dotted path from the lane to the gate.
    final walk = Path()
      ..moveTo(118, 183)
      ..cubicTo(130, 160, 160, 150, 190, 142);
    final dot = Paint()..color = GeoColors.ink;
    for (final metric in walk.computeMetrics()) {
      for (double d = 0; d <= metric.length; d += 8.5) {
        final pos = metric.getTangentForOffset(d)!.position;
        canvas.drawCircle(pos, 1.5, dot);
      }
    }
    canvas.restore();
    canvas.drawRRect(frame, stroke(GeoColors.stone, 1));

    // House.
    final house = Path()
      ..moveTo(150, 128)
      ..lineTo(150, 74)
      ..lineTo(214, 36)
      ..lineTo(278, 74)
      ..lineTo(278, 128)
      ..close();
    canvas.drawPath(house, Paint()..color = GeoColors.card);
    final line = stroke(GeoColors.text, 2);
    canvas.drawPath(house, line);

    void box(double x, double y, double w, double h, double r) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(r),
      );
      canvas.drawRRect(rect, Paint()..color = GeoColors.sand);
      canvas.drawRRect(rect, line);
    }

    box(198, 94, 32, 34, 4); // door
    box(164, 88, 20, 18, 3); // windows
    box(244, 88, 20, 18, 3);

    // Entrance pin.
    canvas.drawCircle(
      const Offset(190, 142),
      20,
      Paint()..color = GeoColors.coral.withValues(alpha: 0.16),
    );
    canvas.drawCircle(const Offset(190, 142), 8, Paint()..color = GeoColors.coral);
    canvas.drawCircle(const Offset(190, 142), 8, stroke(GeoColors.card, 3));

    // Start of the walk, on the lane.
    canvas.drawCircle(const Offset(118, 183), 6, Paint()..color = GeoColors.ink);
    canvas.drawCircle(const Offset(118, 183), 6, stroke(GeoColors.card, 3));

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
