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
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(),
      child: Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _GraphPainter(downHistory, upHistory, cs.primary, Colors.amber, cs.onSurface.withAlpha(40))),
        Center(
          child: Container(
            width: 124,
            height: 124,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cs.surface,
              border: Border.all(color: cs.primary, width: 4),
              boxShadow: [BoxShadow(color: cs.primary.withAlpha(110), blurRadius: 22)],
            ),
            child: ClipOval(child: Image.asset('assets/images/logo.png', fit: BoxFit.cover)),
          ),
        ),
        Positioned(
          left: 4,
          bottom: 22,
          child: Text('${down.toStringAsFixed(2)} KB/s',
              style: TextStyle(color: cs.primary, fontSize: 10, fontWeight: FontWeight.w600)),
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
