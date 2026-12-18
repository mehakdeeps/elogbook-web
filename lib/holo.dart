import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'bg3d.dart';

/// Two-sided 3-D hologram medallion, driven by the shared background clock.
class HoloCoin extends StatelessWidget {
  const HoloCoin({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: FractionallySizedBox(
          widthFactor: 0.7,
          child: AspectRatio(
            aspectRatio: 1,
            child: AnimatedBuilder(
              animation: BgClock.i,
              builder: (_, __) {
                final a = (BgClock.i.t * 0.6) % (2 * math.pi);
                final front = math.cos(a) >= 0;
                // stacked layers give the disc visible thickness
                return Opacity(
                  opacity: 0.22,
                  child: Stack(fit: StackFit.expand, children: [
                    for (var i = -3; i <= 3; i++) _layer(a, front ? i : -i, front),
                  ]),
                );
              },
            ),
          ),
        ),
      );

  Widget _layer(double a, int i, bool front) => Opacity(
        opacity: i == 3 || i == -3 ? 1 : 0.18,
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(a)
            ..translate(0.0, 0.0, i * 2.0)
            ..rotateY(front ? 0 : math.pi),
          child: Image.asset('assets/holo/${front ? 'front' : 'back'}.png'),
        ),
      );
}
