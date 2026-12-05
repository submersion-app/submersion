import 'package:flutter/material.dart';

import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';

/// A built-in agency's logo on a small white plate, for an agency-coloured
/// surface: the e-card front and the agency page banner (issue #5349). The
/// logos are full-colour marks made for white, so they never sit straight
/// on the gradient.
///
/// The plate is drawn only once the logo has decoded, so it never shows as
/// an empty sliver first; its height is held meanwhile so nothing shifts.
/// A logo that cannot be read shows [fallback] instead. The plate takes at
/// most half the width it is given, so a wide wordmark leaves room beside it.
class AgencyLogoPlate extends StatelessWidget {
  const AgencyLogoPlate({
    super.key,
    required this.asset,
    required this.fallback,
    this.semanticLabel,
  });

  /// Height of the logo itself: about the cap height of the 16 px agency
  /// name the e-card showed before logos.
  static const double logoHeight = 22;

  /// The plate's full height: the logo plus its vertical padding.
  static const double plateHeight = logoHeight + Spacing.s4 * 2;

  /// The logo's asset path, from `CertificationAgency.logoAsset`.
  final String asset;

  /// Shown in place of the plate when the logo cannot be read.
  final Widget fallback;

  /// The agency name for screen readers, where no visible text beside the
  /// plate names it. Null leaves the plate out of the semantics tree.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final plate = LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
        child: Image.asset(
          asset,
          height: logoHeight,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          frameBuilder: (context, image, frame, wasSynchronouslyLoaded) =>
              frame == null && !wasSynchronouslyLoaded
              ? const SizedBox(height: plateHeight)
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.logoPlate,
                    borderRadius: BorderRadius.circular(Radii.r6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Spacing.s8,
                      vertical: Spacing.s4,
                    ),
                    child: image,
                  ),
                ),
          errorBuilder: (context, error, stackTrace) =>
              ExcludeSemantics(child: fallback),
        ),
      ),
    );
    final label = semanticLabel;
    return label == null
        ? ExcludeSemantics(child: plate)
        : Semantics(label: label, child: plate);
  }
}
