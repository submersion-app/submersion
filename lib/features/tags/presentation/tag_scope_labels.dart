import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

// The wording each tag scope brings to the tag screens (issue #1942). One
// exhaustive switch per phrase, so a new scope does not compile until it has
// all of its wording.

/// The scope's name in a tag's "Dives · Sites" line.
String tagScopeName(AppLocalizations l10n, TagScope scope) => switch (scope) {
  TagScope.dives => l10n.tags_manage_scope_dives,
  TagScope.sites => l10n.tags_manage_scope_sites,
  TagScope.equipment => l10n.tags_manage_scope_equipment,
  TagScope.media => l10n.tags_manage_scope_media,
  TagScope.documents => l10n.tags_manage_scope_documents,
  TagScope.centers => l10n.tags_manage_scope_centers,
  TagScope.buddies => l10n.tags_manage_scope_buddies,
};

/// Where [tag] is offered, such as "Dives · Sites", in scope order.
String tagScopeNames(AppLocalizations l10n, Tag tag) => [
  for (final scope in TagScope.values)
    if (tag.appliesTo(scope)) tagScopeName(l10n, scope),
].join(' · ');

/// The scope's checkbox in the tag editor.
String tagScopeUseForLabel(AppLocalizations l10n, TagScope scope) =>
    switch (scope) {
      TagScope.dives => l10n.tags_manage_useForDives,
      TagScope.sites => l10n.tags_manage_useForSites,
      TagScope.equipment => l10n.tags_manage_useForEquipment,
      TagScope.media => l10n.tags_manage_useForMedia,
      TagScope.documents => l10n.tags_manage_useForDocuments,
      TagScope.centers => l10n.tags_manage_useForCenters,
      TagScope.buddies => l10n.tags_manage_useForBuddies,
    };

/// How many items of the scope carry a tag, such as "3 sites".
String tagScopeCount(AppLocalizations l10n, TagScope scope, int count) =>
    switch (scope) {
      TagScope.dives => l10n.tags_manage_diveCount(count),
      TagScope.sites => l10n.tags_manage_siteCount(count),
      TagScope.equipment => l10n.tags_manage_equipmentCount(count),
      TagScope.media => l10n.tags_manage_mediaCount(count),
      TagScope.documents => l10n.tags_manage_documentCount(count),
      TagScope.centers => l10n.tags_manage_centerCount(count),
      TagScope.buddies => l10n.tags_manage_buddyCount(count),
    };

/// What turning the scope off removes, for the narrowing confirmation.
String tagScopeNarrowLine(AppLocalizations l10n, TagScope scope, int count) =>
    switch (scope) {
      TagScope.dives => l10n.tags_manage_narrowDialog_dives(count),
      TagScope.sites => l10n.tags_manage_narrowDialog_sites(count),
      TagScope.equipment => l10n.tags_manage_narrowDialog_equipment(count),
      TagScope.media => l10n.tags_manage_narrowDialog_media(count),
      TagScope.documents => l10n.tags_manage_narrowDialog_documents(count),
      TagScope.centers => l10n.tags_manage_narrowDialog_centers(count),
      TagScope.buddies => l10n.tags_manage_narrowDialog_buddies(count),
    };
