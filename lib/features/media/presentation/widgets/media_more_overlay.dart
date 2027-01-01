import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// Dims the last tile a capped justified preview shows and counts the items
/// past it ("+N"). Shared by the species photos section and the trip Photos
/// card (issue #5331).
///
/// The overlay is the one control a screen reader reaches on that tile:
/// [semanticsLabel] says what the count means, and a tap runs [onTap].
class MediaMoreOverlay extends StatelessWidget {
  const MediaMoreOverlay({
    super.key,
    required this.count,
    required this.semanticsLabel,
    this.onTap,
  });

  final int count;
  final String semanticsLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticsLabel,
      // excludeSemantics drops the detector's own tap action, so the node
      // carries it.
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ColoredBox(
          color: Colors.black.withValues(alpha: 0.5),
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s4),
            // A tall photo can leave the last tile narrower than a
            // three-digit count: scale it down rather than wrap it.
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '+$count',
                  maxLines: 1,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
