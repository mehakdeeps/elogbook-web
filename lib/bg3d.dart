import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// One global clock drives every screen's background, so the aircraft keeps turning smoothly
/// when you move between screens.
class BgClock extends ChangeNotifier {
  BgClock._();
  static final BgClock i = BgClock._();
  double t = 0; // seconds since start
  bool enabled = true; // false = still picture (saves battery)
  Ticker? _ticker;

  void start(TickerProvider vsync) {
    _ticker ??= vsync.createTicker((d) {
      t = d.inMicroseconds / 1e6;
      if (enabled) notifyListeners();
    })
      ..start();
  }

  void setEnabled(bool v) {
    enabled = v;
    notifyListeners();
  }
}

/// Generic top-view (planform) aircraft, nose up. Right half only, nose -> tail, x = half width, y = -1 nose .. +1 tail.
/// Deliberately not any real type.
const List<List<double>> _half = [
  [0.0, -1.00],
  [0.045, -0.90],
  [0.075, -0.70],
  [0.085, -0.40],
  [0.09, -0.16],
  [0.96, 0.20],
  [0.98, 0.29],
  [0.90, 0.31],
  [0.12, 0.12],
  [0.10, 0.50],
  [0.40, 0.80],
  [0.40, 0.87],
  [0.09, 0.78],
  [0.045, 0.96],
  [0.0, 1.00],
];

/// Small, classy top-view aircraft that rolls around its long (nose-tail) axis, inside a quiet
/// instrument ring with a slow radar sweep. Nothing here is a real aircraft type.
class AircraftPainter extends CustomPainter {
  final bool dark;
  AircraftPainter(this.dark) : super(repaint: BgClock.i);

  Path _outline(double cx, double cy, double r, double sx) {
    final p = Path()..moveTo(cx, cy + _half.first[1] * r);
    for (var i = 1; i < _half.length; i++) {
      p.lineTo(cx + _half[i][0] * sx * r, cy + _half[i][1] * r);
    }
    for (var i = _half.length - 2; i >= 1; i--) {
      p.lineTo(cx - _half[i][0] * sx * r, cy + _half[i][1] * r);
    }
    p.close();
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = BgClock.i.enabled ? BgClock.i.t : 1.2;
    final ang = t * 0.85; // roll about the long axis: one turn in about 7 s
    final c = math.cos(ang);
    final sx = math.max(c.abs(), 0.05);
    final top = c >= 0; // upper surface towards the viewer
    final cx = size.width * 0.5, cy = size.height * 0.27;
    final r = math.min(size.width * 0.15, size.height * 0.11);

    final base = dark ? const Color(0xFF2FD5FF) : const Color(0xFF0B63B5);
    final alt = dark ? const Color(0xFFB07CFF) : const Color(0xFF6B4FD0);
    final gain = dark ? 1.0 : 0.7;
    final tone = top ? base : alt;

    // instrument ring + ticks + slow radar sweep
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = base.withValues(alpha: .16 * gain);
    canvas.drawCircle(Offset(cx, cy), r * 1.55, ring);
    canvas.drawCircle(Offset(cx, cy), r * 1.95, ring..color = base.withValues(alpha: .10 * gain));
    final ticks = Path();
    for (var k = 0; k < 90; k++) {
      final a = 2 * math.pi * k / 90 - t * 0.12;
      final len = k % 5 == 0 ? r * 0.13 : r * 0.06;
      final r0 = r * 1.95;
      ticks.moveTo(cx + r0 * math.cos(a), cy + r0 * math.sin(a));
      ticks.lineTo(cx + (r0 - len) * math.cos(a), cy + (r0 - len) * math.sin(a));
    }
    canvas.drawPath(ticks, Paint()..style = PaintingStyle.stroke..strokeWidth = 0.9..color = base.withValues(alpha: .28 * gain));
    final sweepRect = Rect.fromCircle(center: Offset(cx, cy), radius: r * 1.55);
    canvas.drawCircle(
      Offset(cx, cy),
      r * 1.55,
      Paint()
        ..shader = SweepGradient(
          colors: [base.withValues(alpha: 0), base.withValues(alpha: .13 * gain)],
          stops: const [0.72, 1.0],
          transform: GradientRotation(t * 0.7),
        ).createShader(sweepRect),
    );
    // cross-hair
    final cross = Paint()
      ..strokeWidth = 0.7
      ..color = base.withValues(alpha: .10 * gain);
    canvas.drawLine(Offset(cx - r * 2.2, cy), Offset(cx + r * 2.2, cy), cross);
    canvas.drawLine(Offset(cx, cy - r * 2.2), Offset(cx, cy + r * 2.2), cross);

    // the aircraft: soft glow, translucent body, crisp outline, centre line
    final path = _outline(cx, cy, r, sx);
    canvas.drawPath(path, Paint()..style = PaintingStyle.fill..color = tone.withValues(alpha: (.07 + .06 * sx) * gain));
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 5
          ..color = tone.withValues(alpha: .06 * gain));
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.2
          ..color = Color.lerp(tone, Colors.white, .30)!.withValues(alpha: (.55 + .35 * sx) * gain));
    final detail = Paint()
      ..strokeWidth = 0.8
      ..color = tone.withValues(alpha: .35 * gain);
    canvas.drawLine(Offset(cx, cy - r * 0.95), Offset(cx, cy + r * 0.95), detail);
    // wing and tail panel lines follow the roll
    canvas.drawLine(Offset(cx + 0.09 * sx * r, cy - 0.02 * r), Offset(cx + 0.90 * sx * r, cy + 0.24 * r), detail);
    canvas.drawLine(Offset(cx - 0.09 * sx * r, cy - 0.02 * r), Offset(cx - 0.90 * sx * r, cy + 0.24 * r), detail);
  }

  @override
  bool shouldRepaint(covariant AircraftPainter old) => old.dark != dark;
}
