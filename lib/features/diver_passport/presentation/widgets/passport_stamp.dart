import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/certification_title_l10n.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/diver_passport/presentation/passport_card_numbers.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_stamp_border.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One certification as an ink stamp: agency, level, card numbers and issue
/// date in a double frame shaped by the agency, a little askew.
class PassportStamp extends ConsumerWidget {
  final Certification certification;
  final CertificationCatalog catalog;

  /// The stamp's place in its section, which picks its ink and its tilt.
  final int index;
  final VoidCallback onTap;

  const PassportStamp({
    super.key,
    required this.certification,
    required this.catalog,
    required this.index,
    required this.onTap,
  });

  /// The tilts in radians, repeating, so neighbours lean differently.
  static const _tilts = [-0.03, 0.02, 0.03, -0.02, -0.015];
  static const double _minHeight = 132;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final colors = theme.colorScheme;
    final expired = certification.isExpired;
    final alert = StatusColors.of(context).alert.accent;
    final inks = [colors.primary, colors.secondary, colors.tertiary];
    final ink = expired ? alert : inks[index % inks.length];
    final numbers = passportCardNumberLines(certification, l10n, catalog);
    final border = PassportStampBorder(
      shape: PassportStampShape.forAgency(certification.agency),
      color: ink,
    );
    final agency = catalog.agency(certification.agency).localizedName(l10n);
    // Says more than the agency when the card has a custom name or grants
    // further credentials.
    final credentials = certificationCredentialsLineL10n(
      certification,
      l10n,
      catalog: catalog,
    );
    TextStyle? inked(TextStyle? style) => style?.copyWith(color: ink);
    return Transform.rotate(
      angle: _tilts[index % _tilts.length],
      child: MergeSemantics(
        child: InkWell(
          onTap: onTap,
          customBorder: border,
          child: DecoratedBox(
            decoration: ShapeDecoration(shape: border),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minHeight),
              child: Padding(
                padding: border.shape.padding,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      agency,
                      textAlign: TextAlign.center,
                      style: inked(theme.textTheme.titleMedium)?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: Spacing.s2,
                      ),
                    ),
                    if (credentials != agency)
                      Text(
                        credentials,
                        textAlign: TextAlign.center,
                        style: inked(theme.textTheme.labelSmall),
                      ),
                    Text(
                      certificationTitleL10n(
                        certification,
                        l10n,
                        catalog: catalog,
                      ),
                      textAlign: TextAlign.center,
                      style: inked(
                        theme.textTheme.titleSmall,
                      )?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    for (final number in numbers)
                      Text(
                        number,
                        textAlign: TextAlign.center,
                        style: inked(theme.textTheme.bodySmall),
                      ),
                    if (certification.issueDate case final issued?)
                      Text(
                        units.formatDate(issued),
                        textAlign: TextAlign.center,
                        style: inked(theme.textTheme.bodySmall),
                      ),
                    if (expired)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: Spacing.s4,
                        children: [
                          Icon(Icons.event_busy, size: Spacing.s16, color: ink),
                          Flexible(
                            child: Text(
                              l10n.certifications_list_tile_expired,
                              style: inked(
                                theme.textTheme.labelMedium,
                              )?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
