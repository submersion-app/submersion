import 'package:submersion/features/buddies/domain/services/buddy_list_grouping.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Localized labels for [BuddyGroupBy].
///
/// The switch is exhaustive by enum value, so adding a grouping is a compile
/// error until its localization key is wired in.
extension BuddyGroupByDisplay on BuddyGroupBy {
  String localizedName(AppLocalizations l10n) => switch (this) {
    BuddyGroupBy.none => l10n.buddies_list_groupBy_none,
    BuddyGroupBy.group => l10n.buddies_list_groupBy_group,
    BuddyGroupBy.tag => l10n.buddies_list_groupBy_tag,
  };
}
