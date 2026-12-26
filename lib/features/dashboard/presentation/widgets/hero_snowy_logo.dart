import 'package:flutter/material.dart';
import 'package:submersion/core/presentation/widgets/festive/logo_snow.dart';
import 'package:submersion/core/presentation/widgets/ocean_clock.dart';

/// The logo with snow settling on it, which it shakes off now and then.
class HeroSnowyLogo extends StatelessWidget {
  const HeroSnowyLogo({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final time = OceanClock.maybeOf(context);
    if (time == null) return child;
    return RepaintBoundary(
      child: ValueListenableBuilder<double?>(
        valueListenable: time,
        child: child,
        builder: (context, now, child) {
          final moment = SnowMoment.at(now);
          return Transform.rotate(
            angle: moment.angle,
            child: CustomPaint(
              foregroundPainter: LogoSnowPainter(moment),
              child: child,
            ),
          );
        },
      ),
    );
  }
}
