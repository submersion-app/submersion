import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// Lays out a certification's front and back card photos for the width it
/// is given (issue #5791).
///
/// Each photo is capped at [maxPhotoWidth], so a wide desktop pane does not
/// blow a card up to the pane's width. When both photos fit at
/// [minSideBySideWidth] or more each, they sit side by side; otherwise they
/// stack, front above back. A phone is too narrow for two, so it keeps the
/// full-width stack that makes a photographed card readable there
/// (issue #966).
class CertificationCardPhotosLayout extends StatelessWidget {
  const CertificationCardPhotosLayout({super.key, this.front, this.back});

  /// The front photo with its caption, or null when there is none.
  final Widget? front;

  /// The back photo with its caption, or null when there is none.
  final Widget? back;

  /// The widest a photo grows: large enough to read the printed details on a
  /// card, and small enough that front and back fit side by side on a
  /// desktop detail pane instead of each filling it.
  static const double maxPhotoWidth = 360;

  /// The narrowest a photo may be when it shares a row with the other one;
  /// below this the pair stacks, as on a phone (issue #966).
  static const double minSideBySideWidth = 260;

  /// The space between the two photos, across a row or down a stack.
  static const double gap = Spacing.s16;

  @override
  Widget build(BuildContext context) {
    final photos = [?front, ?back];
    if (photos.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;
        final sideBySide =
            photos.length == 2 && available >= 2 * minSideBySideWidth + gap;

        if (sideBySide) {
          final width = math.min((available - gap) / 2, maxPhotoWidth);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: width, child: photos[0]),
              const SizedBox(width: gap),
              SizedBox(width: width, child: photos[1]),
            ],
          );
        }

        final width = math.min(available, maxPhotoWidth);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < photos.length; i++) ...[
              if (i > 0) const SizedBox(height: gap),
              SizedBox(width: width, child: photos[i]),
            ],
          ],
        );
      },
    );
  }
}
