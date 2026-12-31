import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Every card number on [certification], one line each, in credential order.
///
/// A card that lists several agencies names the one each number belongs to,
/// also when only one of them has a number.
List<String> passportCardNumberLines(
  Certification certification,
  AppLocalizations l10n,
  CertificationCatalog catalog,
) {
  final agencies = {for (final c in certification.credentials) c.agency};
  return [
    for (final agency in agencies)
      if (certification.cardNumberFor(agency)?.trim() case final number?
          when number.isNotEmpty)
        agencies.length == 1
            ? l10n.diverPassport_cardNumber(number)
            : '${catalog.agency(agency).localizedName(l10n)} '
                  '${l10n.diverPassport_cardNumber(number)}',
  ];
}
