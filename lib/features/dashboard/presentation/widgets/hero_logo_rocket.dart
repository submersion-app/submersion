import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:submersion/core/presentation/widgets/festive/logo_rocket.dart';
import 'package:submersion/core/presentation/widgets/ocean_clock.dart';

/// Lets a stray rocket fly over the banner in [child] now and then into the
/// logo at its trailing edge, a [HeroBlastLogo], which it blows to pieces.
class HeroLogoRocket extends StatelessWidget {
  const HeroLogoRocket({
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
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: LogoRocketPainter(
                  time: time,
                  direction: Directionality.of(context),
                  logoInset: logoInset,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The logo a rocket catches in. Its pieces fly over the whole page, beyond
/// the banner that holds it.
class HeroBlastLogo extends StatefulWidget {
  const HeroBlastLogo({
    super.key,
    required this.image,
    required this.size,
    required this.child,
  });

  /// The picture [child] shows, to break into pieces.
  final ImageProvider image;

  /// How wide and high [child] is.
  final double size;

  final Widget child;

  @override
  State<HeroBlastLogo> createState() => _HeroBlastLogoState();
}

class _HeroBlastLogoState extends State<HeroBlastLogo> {
  final _pieces = OverlayPortalController()..show();
  final _link = LayerLink();

  late final _listener = ImageStreamListener(
    _loaded,
    // The logo itself reports a picture that cannot be read.
    onError: (_, _) {},
  );
  ImageStream? _stream;
  ImageInfo? _info;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(HeroBlastLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image != oldWidget.image) _resolve();
  }

  void _resolve() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  void _loaded(ImageInfo info, bool synchronous) {
    setState(() {
      _info?.dispose();
      _info = info;
    });
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final time = OceanClock.maybeOf(context);
    if (time == null) return widget.child;
    final screen = MediaQuery.sizeOf(context);
    final direction = Directionality.of(context);
    final ui.Image? logo = _info?.image;
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _pieces,
        overlayChildBuilder: (context) => Positioned(
          left: 0,
          top: 0,
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(widget.size),
                  painter: LogoBlastPainter(
                    time: time,
                    logo: logo,
                    screen: screen,
                    direction: direction,
                  ),
                ),
              ),
            ),
          ),
        ),
        child: RepaintBoundary(
          child: ValueListenableBuilder<double?>(
            valueListenable: time,
            child: widget.child,
            builder: (context, now, child) {
              final moment = RocketMoment.at(now);
              return Transform.rotate(
                angle: moment.angle,
                child: Transform.scale(scale: moment.scale, child: child),
              );
            },
          ),
        ),
      ),
    );
  }
}
