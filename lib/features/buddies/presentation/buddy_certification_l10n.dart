import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/buddies/domain/certification_agency_match.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Locale-aware counterpart of [Buddy.certificationLine] (issue #1303).
///
/// [Buddy.certificationLine] stays English: it feeds the CSV/Excel field
/// extractor and the English buddy PDF, where a stable value is wanted. This
/// renders the level and agency through the active locale for the on-screen
/// buddy list, detail header, picker and summary. A "Name on the card" of the
/// diver's own is never translated.
///
/// Hydration fills [Buddy.certificationTitle] even when the card has no name
/// of its own, with the English derived title (the level, else the agency).
/// A title equal to that derived name is the app's wording, not the diver's,
/// so it is rendered through the active locale instead (issue #5743).
String? buddyCertificationLineL10n(
  Buddy buddy,
  AppLocalizations l10n, {
  CertificationCatalog? catalog,
}) {
  final c = catalog ?? CertificationCatalog.builtInOnly;
  final levelId = buddy.certificationLevel;
  final agencyId = buddy.certificationAgency;
  final stored = buddy.certificationTitle;
  final derivedEnglish = levelId != null
      ? c.level(levelId).interchangeName
      : agencyId == null
      ? null
      : c.agency(agencyId).interchangeName;
  final isCustom = stored != null && stored != derivedEnglish;
  final String? title;
  if (isCustom) {
    title = stored;
  } else if (levelId != null) {
    title = c.level(levelId).localizedName(l10n);
  } else if (stored != null) {
    // Derived from the agency alone; agencyId is non-null here.
    title = c.agency(agencyId!).localizedName(l10n);
  } else {
    title = null;
  }
  if (agencyId == null || agencyId == CertificationAgency.other.name) {
    return title;
  }
  final agency = c.agency(agencyId);
  if (title == null) return agency.localizedName(l10n);
  final shown = title;
  // Check both the localized agency name and its English interchange name, so
  // the suffix is not appended a second time whatever locale a "Name on the
  // card" was typed in.
  bool names(String agencyName) =>
      certificationTitleNamesAgency(shown, agencyName, derived: !isCustom);
  if (names(agency.localizedName(l10n)) || names(agency.interchangeName)) {
    return shown;
  }
  return '$shown · ${agency.localizedName(l10n)}';
}
