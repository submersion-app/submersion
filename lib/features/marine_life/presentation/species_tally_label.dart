import 'package:submersion/l10n/arb/app_localizations.dart';

/// "3 species, 1 group", the one line that sums up a list holding both
/// (issue #5692). Only the part with something in it is named, so a list of
/// groups alone reads "1 group" and one without any reads as it always has.
String speciesTallyLabel(
  AppLocalizations l10n, {
  required int species,
  required int groups,
}) {
  final speciesPart = l10n.trips_day_speciesCount(species);
  if (groups == 0) return speciesPart;
  final groupsPart = l10n.marineLife_groupsCount(groups);
  if (species == 0) return groupsPart;
  return l10n.marineLife_speciesAndGroups(speciesPart, groupsPart);
}
