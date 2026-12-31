import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The extra credentials' own numbers of [certification] (issue #5734) as
/// lines for a photographed card's strip, one each: a strip line is cut at
/// one line, so a second number joined to the first would be cut off.
List<String> extraCardNumberLines(
  Certification certification,
  AppLocalizations l10n,
  CertificationCatalog catalog,
) => [
  for (final extra in certification.additionalCardNumbers)
    '${l10n.certifications_ecard_label_credentialCardNumber(catalog.agency(extra.agency).localizedName(l10n))} ${extra.number}',
];
