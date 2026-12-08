import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';

/// A built-in agency's logo on a small white plate, for an agency-coloured
/// surface: the e-card front and the agency page banner (issue #5349). The
/// logos are full-colour marks made for white, so they never sit straight
/// on the gradient.
///
/// The plate is drawn only once the logo has decoded, so it never shows as
/// an empty sliver first; its final size is held meanwhile, from
/// `CertificationAgency.logoSize`, so nothing beside it shifts.
/// A logo that cannot be read shows [fallback] instead. The plate takes at
/// most half the width it is given, so a wide wordmark leaves room beside it.
class AgencyLogoPlate extends StatelessWidget {
  const AgencyLogoPlate({
    super.key,
    required this.agency,
    required this.fallback,
    this.semanticLabel,
  });

  /// Height of the logo itself: about the cap height of the 16 px agency
  /// name the e-card showed before logos.
  static const double logoHeight = 22;

  /// The plate's full height: the logo plus its vertical padding.
  static const double plateHeight = logoHeight + Spacing.s4 * 2;

  /// A built-in agency with a logo (any but `CertificationAgency.other`).
  final CertificationAgency agency;

  /// Shown in place of the plate when the logo cannot be read.
  final Widget fallback;

  /// The agency name for screen readers, where no visible text beside the
  /// plate names it. Null leaves the plate out of the semantics tree.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    // The plate's final width, known before the logo decodes, so the
    // placeholder holds it and text beside the plate never shifts.
    final size = agency.logoSize!;
    final plateWidth = logoHeight * size.width / size.height + Spacing.s8 * 2;
    final plate = LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
        child: Image.asset(
          agency.logoAsset!,
          height: logoHeight,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          frameBuilder: (context, image, frame, wasSynchronouslyLoaded) =>
              frame == null && !wasSynchronouslyLoaded
              ? SizedBox(width: plateWidth, height: plateHeight)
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
