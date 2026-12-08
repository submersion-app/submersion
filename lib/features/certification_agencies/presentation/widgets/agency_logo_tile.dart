import 'package:flutter/material.dart';

import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// An agency's mark in a fixed box: the bundled logo on a white tile for a
/// built-in agency (issue #5349), otherwise the first four characters of its
/// name on a badge, as every agency showed before logos.
///
/// The logo is fitted inside the box, never cropped, so a wide wordmark
/// (DAN, GUE) stays whole. It is decorative: each place the tile appears
/// names the agency beside it.
class AgencyLogoTile extends StatelessWidget {
  const AgencyLogoTile({
    super.key,
    required this.agency,
    required this.width,
    required this.height,
    required this.radius,
    required this.badgeFontSize,
  });

  final AgencyEntry agency;
  final double width;
  final double height;
  final double radius;

  /// Size of the badge text when the agency has no logo. A size rather than
  /// a textTheme role because four letters must fit the fixed box, so the
  /// text scales with the box, as the badges before logos did.
  final double badgeFontSize;

  /// The badge text: at most the first four characters of [name], without
  /// a trailing space or punctuation, so NSS-CDS reads NSS rather than
  /// NSS- (issue #1648). Counts user-perceived characters, so an emoji is
  /// never split.
  static String abbreviate(String name) {
    final head = name.characters.take(4).toString();
    final trimmed = head.replaceFirst(_trailingSeparators, '');
    return trimmed.isEmpty ? head : trimmed;
  }

  static final _trailingSeparators = RegExp(r'[\s\p{P}]+$', unicode: true);

  @override
  Widget build(BuildContext context) {
    final logo = agency.builtIn?.logoAsset;
    return SizedBox(
      width: width,
      height: height,
      child: logo == null ? _buildBadge(context) : _buildLogo(context, logo),
    );
  }

  /// The white tile is drawn in the image's frame builder, so an unreadable
  /// logo short-circuits to the bare badge rather than a badge framed in
  /// white, and the tile only appears once the logo has decoded, never as
  /// an empty white square. The box keeps its size meanwhile.
  Widget _buildLogo(BuildContext context, String asset) {
    final outline = Theme.of(context).colorScheme.outlineVariant;
    return Image.asset(
      asset,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      frameBuilder: (context, image, frame, wasSynchronouslyLoaded) =>
          frame == null && !wasSynchronouslyLoaded
          ? const SizedBox.expand()
          : DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.logoPlate,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(color: outline),
              ),
              child: Padding(
                padding: const EdgeInsets.all(Spacing.s4),
                child: image,
              ),
            ),
      errorBuilder: (context, error, stackTrace) => _buildBadge(context),
    );
  }

  Widget _buildBadge(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Center(
        child: Text(
          abbreviate(agency.localizedName(context.l10n)),
          style: TextStyle(
            color: scheme.onPrimaryContainer,
            fontWeight: FontWeight.bold,
            fontSize: badgeFontSize,
          ),
        ),
      ),
    );
  }
}
