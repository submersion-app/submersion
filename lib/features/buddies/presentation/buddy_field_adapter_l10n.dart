import 'package:submersion/features/buddies/domain/constants/buddy_field.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A [BuddyFieldAdapter] for on-screen use: the buddy table and the list
/// cards name certification levels and agencies in the active locale
/// (issue #5743). Export keeps [BuddyFieldAdapter.instance], whose names stay
/// English.
BuddyFieldAdapter localizedBuddyFieldAdapter(
  CertificationCatalog catalog,
  AppLocalizations l10n,
) => BuddyFieldAdapter.withCatalog(
  catalog,
  levelLabel: (id) => catalog.level(id).localizedName(l10n),
  agencyLabel: (id) => catalog.agency(id).localizedName(l10n),
);
