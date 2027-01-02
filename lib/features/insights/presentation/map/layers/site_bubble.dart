import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The outline drawn around every bubble.
const double kSiteBubbleOutline = 2;

/// The outline of the selected site's bubble.
const double _selectedOutline = 4;

/// Room around a bubble for its outline, so the marker holding it never
/// clips the ring.
const double kSiteBubblePadding = _selectedOutline;

/// One circle on the Insights map: a site, or several sites merged into one
/// when zoomed out ([siteCount] above one, shown in a badge).
class SiteBubble extends StatelessWidget {
  const SiteBubble({
    super.key,
    required this.radius,
    required this.color,
    required this.semanticsLabel,
    this.siteCount = 1,
    this.selected = false,
    this.onTap,
  });

  final double radius;
  final Color color;
  final String semanticsLabel;
  final int siteCount;
  final bool selected;
  final VoidCallback? onTap;

  /// The square a marker needs to hold a bubble of [radius].
  static double extentFor(double radius) => 2 * (radius + kSiteBubblePadding);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final circle = Container(
      width: 2 * radius,
      height: 2 * radius,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? scheme.primary : MapDataColors.outline,
          width: selected ? _selectedOutline : kSiteBubbleOutline,
        ),
      ),
    );
    final tappable = onTap != null;
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      excludeSemantics: true,
      child: _CircularHitTest(
        // A single bubble takes taps on its circle and the room around it,
        // not in the corners of its box, so a ring drawn around it can be
        // tapped all the way round. A merged bubble's taps are the cluster
        // plugin's, which takes them in the whole box; it claims only what
        // it draws, so the rings under its box can answer first.
        radius: tappable ? radius + kSiteBubblePadding : null,
        child: GestureDetector(
          behavior: tappable
              ? HitTestBehavior.opaque
              : HitTestBehavior.deferToChild,
          onTap: onTap,
          child: Center(
            child: siteCount <= 1
                ? circle
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      // The count sits over the circle's corner, in the room
                      // around it: outside the stack it would take no tap.
                      Padding(
                        padding: const EdgeInsets.all(kSiteBubblePadding),
                        child: circle,
                      ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Spacing.s4,
                            vertical: Spacing.s2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surface,
                            borderRadius: BorderRadius.circular(Radii.pill),
                            border: Border.all(color: scheme.outlineVariant),
                          ),
                          child: Text(
                            '$siteCount',
                            style: textTheme.labelSmall?.copyWith(
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Takes taps within [radius] of its centre and nowhere else; anywhere in
/// its box when [radius] is null.
class _CircularHitTest extends SingleChildRenderObjectWidget {
  const _CircularHitTest({required this.radius, required super.child});

  final double? radius;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCircularHitTest(radius);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCircularHitTest renderObject,
  ) => renderObject.radius = radius;
}

class _RenderCircularHitTest extends RenderProxyBox {
  _RenderCircularHitTest(this.radius);

  /// Read only while hit testing, so a change needs no layout or paint.
  double? radius;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final reach = radius;
    if (reach != null &&
        (position - size.center(Offset.zero)).distance > reach) {
      return false;
    }
    return super.hitTest(result, position: position);
  }
}
