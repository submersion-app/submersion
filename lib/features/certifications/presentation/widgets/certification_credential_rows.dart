import 'package:flutter/material.dart';

import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/icon_detail_row.dart';

/// The Details rows of [certification] after its level: the extra
/// credentials it grants, its card number, and the extra credentials' own
/// numbers (issue #5734), such as the CMAS number of a card that is also a
/// CMAS brevet.
List<Widget> certificationCredentialRows(
  BuildContext context,
  Certification certification,
) {
  final l10n = context.l10n;
  final catalog = context.certificationCatalog;
  String agencyName(String id) => catalog.agency(id).localizedName(l10n);
  return [
    if (certification.hasMultipleCredentials)
      IconDetailRow(
        icon: Icons.workspace_premium_outlined,
        label: l10n.certifications_detail_label_alsoRecognized,
        value: certification.additionalCredentials
            .map((c) {
              final a = agencyName(c.agency);
              final level = c.level;
              final l = level == null
                  ? null
                  : catalog.level(level).localizedName(l10n);
              return l == null ? a : '$a $l';
            })
            .join(' · '),
      ),
    if (certification.cardNumber != null)
      IconDetailRow(
        icon: Icons.numbers,
        label: l10n.certifications_detail_label_cardNumber,
        value: certification.cardNumber!,
        copyable: true,
      ),
    for (final extra in certification.additionalCardNumbers)
      IconDetailRow(
        icon: Icons.numbers,
        label: l10n.certifications_detail_label_credentialCardNumber(
          agencyName(extra.agency),
        ),
        value: extra.number,
        copyable: true,
      ),
  ];
}
