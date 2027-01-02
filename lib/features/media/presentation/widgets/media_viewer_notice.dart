import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/media_overlay_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/presentation/widgets/first_tap_detector.dart';

/// A small pill about the [picture] on a full-size viewer page: just below
/// it, or over the lower part of one that fills the page.
class MediaViewerNotice extends StatelessWidget {
  const MediaViewerNotice({
    super.key,
    required this.picture,
    required this.icon,
    required this.text,
    this.onTap,
  });

  /// The picture's size, whose shape says how much of the page it covers.
  final Size picture;
  final IconData icon;
  final String text;

  /// Null leaves taps to the page under the pill.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Around the pill, so it is tall enough to tap.
    final pill = Padding(
      padding: const EdgeInsets.all(Spacing.s8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: MediaOverlayColors.labelFill,
          borderRadius: BorderRadius.circular(Radii.r16),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.s12,
            vertical: Spacing.s8,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: Spacing.s6,
            children: [
              Icon(icon, size: 16, color: MediaOverlayColors.labelText),
              Flexible(
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: MediaOverlayColors.labelText,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return CustomSingleChildLayout(
      delegate: _BelowPicture(picture),
      child: switch (onTap) {
        final onTap? => FirstTapDetector(onTap: onTap, child: pill),
        null => IgnorePointer(child: pill),
      },
    );
  }
}

/// Centres its child just below [picture], drawn as large as the page allows,
/// and never lower than [_clearance] from the bottom.
class _BelowPicture extends SingleChildLayoutDelegate {
  const _BelowPicture(this.picture);

  final Size picture;

  /// Room for the date, tags and readings the viewers show along the bottom.
  static const double _clearance = 160;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final drawn = applyBoxFit(BoxFit.contain, picture, size).destination;
    final below = (size.height + drawn.height) / 2 + Spacing.s4;
    final lowest = size.height - _clearance - childSize.height;
    return Offset(
      (size.width - childSize.width) / 2,
      math.max(0, math.min(below, lowest)),
    );
  }

  @override
  bool shouldRelayout(_BelowPicture oldDelegate) =>
      oldDelegate.picture != picture;
}
