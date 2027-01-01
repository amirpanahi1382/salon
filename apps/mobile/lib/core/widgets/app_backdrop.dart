import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// App-wide Silk Flow canvas, shared by every route and navigation shell.
class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const Positioned.fill(
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: CustomPaint(painter: _SilkFlowPainter()),
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

class _SilkFlowPainter extends CustomPainter {
  const _SilkFlowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = AppTokens.bg);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0.9, -0.85),
          radius: 1.15,
          colors: [Color(0xFF282035), AppTokens.bg],
        ).createShader(rect),
    );

    // A fixed design canvas keeps the folds stable when the keyboard opens.
    canvas.save();
    canvas.scale(size.width / 400, size.height / 880);
    final upper = Path()
      ..moveTo(430, -30)
      ..cubicTo(420, 88, 339, 110, 269, 143)
      ..cubicTo(207, 172, 173, 211, 158, 269)
      ..cubicTo(202, 212, 252, 203, 313, 184)
      ..cubicTo(386, 162, 426, 110, 450, 64)
      ..close();
    final upperRim = Path()
      ..moveTo(430, 10)
      ..cubicTo(396, 130, 212, 114, 158, 269);
    _fold(canvas, upper, upperRim, const Rect.fromLTWH(150, 0, 300, 280));

    final lower = Path()
      ..moveTo(-35, 598)
      ..cubicTo(60, 609, 71, 713, 175, 739)
      ..cubicTo(282, 769, 363, 696, 429, 651)
      ..lineTo(439, 723)
      ..cubicTo(341, 758, 310, 839, 192, 817)
      ..cubicTo(81, 797, 56, 703, -35, 703)
      ..close();
    final lowerRim = Path()
      ..moveTo(-35, 625)
      ..cubicTo(62, 642, 95, 748, 192, 775)
      ..cubicTo(287, 800, 360, 717, 429, 688);
    _fold(canvas, lower, lowerRim, const Rect.fromLTWH(-35, 595, 475, 230));
    canvas.restore();
  }

  void _fold(Canvas canvas, Path fold, Path rim, Rect bounds) {
    canvas.drawPath(
      fold,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0x00211B2B),
            Color(0x553D2E4C),
            Color(0x704D3A54),
            Color(0x453A2331),
            Color(0x00211B2B),
          ],
          stops: [0, 0.32, 0.49, 0.65, 1],
        ).createShader(bounds),
    );
    canvas.drawPath(
      rim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = const LinearGradient(
          colors: [
            Color(0x00827CB6),
            Color(0x70827CB6),
            Color(0x99D39362),
            Color(0x00D39362),
          ],
          stops: [0, 0.35, 0.73, 1],
        ).createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(covariant _SilkFlowPainter oldDelegate) => false;
}
