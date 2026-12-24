import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/media_overlay_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/presentation/widgets/first_tap_detector.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Still loading. Tap to retry." on a viewer page whose full image is slow
/// and whose thumbnail stays up meanwhile (issue #3338): a small pill just
/// below the [picture], or over the lower part of one that fills the page.
class MediaViewerStillLoading extends StatelessWidget {
  const MediaViewerStillLoading({
    super.key,
    required this.picture,
    required this.onRetry,
  });

  /// The thumbnail's size, whose shape says how much of the page it covers.
  final Size picture;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(
    delegate: _BelowPicture(picture),
    child: FirstTapDetector(
      onTap: onRetry,
      // Around the pill, so it is tall enough to tap.
      child: Padding(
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
                const Icon(
                  Icons.hourglass_empty,
                  size: 16,
                  color: MediaOverlayColors.labelText,
                ),
                Flexible(
                  child: Text(
                    context.l10n.media_unavailablePlaceholder_stillFetching,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: MediaOverlayColors.labelText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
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
