import 'package:flutter/material.dart';

const brandAccent = Color(0xFFFF7A45);
const brandAccentDeep = Color(0xFFD9481F);
const brandBackground = Color(0xFF191210);

const _artboard = 108.0;
const _barXs = [32.0, 43.0, 54.0, 65.0, 76.0];
const _barHalfHeights = [9.0, 17.0, 24.0, 17.0, 9.0];
const _barY = 54.0;
const _barStroke = 6.0;

class AuxLogoPainter extends CustomPainter {
  const AuxLogoPainter({this.background = true, this.cornerRatio = 0.22, this.barColor = Colors.white, this.inset = 0});

  final bool background;
  final double cornerRatio;
  final Color barColor;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final rect = Rect.fromLTWH(inset * side, inset * side, side * (1 - 2 * inset), side * (1 - 2 * inset));
    if (background) {
      final paint = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [brandAccent, brandAccentDeep],
        ).createShader(rect);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(rect.width * cornerRatio)), paint);
    }
    final scale = rect.width / _artboard;
    final bars = Paint()
      ..color = barColor
      ..strokeWidth = _barStroke * scale
      ..strokeCap = StrokeCap.round;
    for (var index = 0; index < _barXs.length; index++) {
      final x = rect.left + _barXs[index] * scale;
      final half = _barHalfHeights[index];
      canvas.drawLine(Offset(x, rect.top + (_barY - half) * scale), Offset(x, rect.top + (_barY + half) * scale), bars);
    }
  }

  @override
  bool shouldRepaint(AuxLogoPainter oldDelegate) =>
      oldDelegate.background != background || oldDelegate.barColor != barColor || oldDelegate.inset != inset;
}

class AuxLogo extends StatelessWidget {
  const AuxLogo({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const AuxLogoPainter());
}
