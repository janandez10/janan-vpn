import 'dart:math';
import 'package:flutter/material.dart';

class SpeedPanel extends StatelessWidget {
  const SpeedPanel({
    super.key,
    required this.down,
    required this.up,
    required this.downHistory,
    required this.upHistory,
  });

  final double down;
  final double up;
  final List<double> downHistory;
  final List<double> upHistory;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: 170,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _GraphPainter(downHistory, upHistory, cs.primary, Colors.amber, cs.primary.withAlpha(45))),
        Center(
          child: Image.asset(
            'assets/images/logo.png',
            height: 118,
            color: cs.surface,
            colorBlendMode: BlendMode.screen,
          ),
        ),
        Positioned(
          top: 8,
          left: 0,
          right: 0,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            Text('↓ ${down.toStringAsFixed(2)} KB/s',
                style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700, fontSize: 16)),
            Text('↑ ${up.toStringAsFixed(2)} KB/s',
                style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.w700, fontSize: 16)),
          ]),
        ),
      ]),
    );
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(this.down, this.up, this.downColor, this.upColor, this.gridColor);

  final List<double> down;
  final List<double> up;
  final Color downColor;
  final Color upColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 1; i < 5; i++) {
      final y = size.height * i / 5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final peak = max(1.0, max(down.fold<double>(0, max), up.fold<double>(0, max)));
    _line(canvas, size, down, peak, downColor);
    _line(canvas, size, up, peak, upColor);
  }

  void _line(Canvas canvas, Size size, List<double> data, double peak, Color color) {
    if (data.length < 2) return;
    final path = Path();
    for (var i = 0; i < data.length; i++) {
      final x = size.width * i / (data.length - 1);
      final y = size.height - 8 - (data[i] / peak) * (size.height * 0.62);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _GraphPainter old) => true;
}
