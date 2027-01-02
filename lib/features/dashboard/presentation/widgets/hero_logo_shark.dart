import 'package:flutter/material.dart';
import 'package:submersion/core/presentation/widgets/festive/logo_shark.dart';
import 'package:submersion/core/presentation/widgets/ocean_clock.dart';

/// Lets a shark swim over the banner in [child] now and then to eat the logo
/// at its trailing edge, which a [HeroEdibleLogo] then loses.
class HeroLogoShark extends StatelessWidget {
  const HeroLogoShark({
    super.key,
    required this.enabled,
    required this.logoInset,
    required this.child,
  });

  final bool enabled;

  /// From the banner's trailing edge to the middle of the logo.
  final double logoInset;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final time = OceanClock.maybeOf(context);
    if (!enabled || time == null) return child;
    final direction = Directionality.of(context);
    Widget shark({required bool inFront}) => Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: LogoSharkPainter(
              time: time,
              direction: direction,
              logoInset: logoInset,
              inFront: inFront,
            ),
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => _SharkWay(
        distance: LogoSharkPainter.distanceIn(constraints.maxWidth, logoInset),
        child: Stack(
          children: [shark(inFront: false), child, shark(inFront: true)],
        ),
      ),
    );
  }
}

/// Tells the logo how far the shark has to swim to it.
class _SharkWay extends InheritedWidget {
  const _SharkWay({required this.distance, required super.child});

  final double distance;

  @override
  bool updateShouldNotify(_SharkWay oldWidget) =>
      distance != oldWidget.distance;
}

/// The logo as the shark leaves it.
class HeroEdibleLogo extends StatelessWidget {
  const HeroEdibleLogo({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final time = OceanClock.maybeOf(context);
    final distance = context
        .dependOnInheritedWidgetOfExactType<_SharkWay>()
        ?.distance;
    if (time == null || distance == null) return child;
    return RepaintBoundary(
      child: ClipPath(
        clipper: SharkBiteClipper(
          time: time,
          direction: Directionality.of(context),
          distance: distance,
        ),
        child: child,
      ),
    );
  }
}
