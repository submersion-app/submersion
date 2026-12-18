import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/species_picker_sheet.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The name of a species the diver named on Species to review (issue
/// #5854), as the app shows it: the catalogue's in the app's language, or
/// the pack's for a possible match not yet in the catalogue.
String namedSpeciesName(
  AppLocalizations l10n,
  NamedSpecies named,
  PackNames names,
) {
  final species = named.species;
  if (species != null) return species.localizedCommonName(l10n);
  return candidateDisplayName(l10n, named.candidate!, names);
}

/// How many of a row's photos, best first, the possible matches are drawn
/// from: a row can hold hundreds, each an app tag read from the database.
const int kReviewMatchItems = 3;

/// The most possible matches the sheet lists; the search finds the rest.
const int kReviewMatchesShown = 5;

/// The app's other names for what [items] show, best item first and each
/// name once, less [row]'s own species: a suggestion's alternatives, else
/// the candidates of the animal an app tag was made from, read by
/// [forMedia] when this device holds it. Only the best
/// [kReviewMatchItems] items are read, and at most [kReviewMatchesShown]
/// matches kept.
Future<List<PackCandidate>> reviewMatches(
  ReviewRow row,
  List<ReviewItem> items, {
  required Future<List<MediaIdentification>> Function(String mediaId) forMedia,
}) async {
  final seen = <int>{};
  final matches = <PackCandidate>[];
  final ordered =
      ([...items]..sort((a, b) => (b.score ?? -1.0).compareTo(a.score ?? -1.0)))
          .take(kReviewMatchItems);
  for (final item in ordered) {
    var named = item.suggestion?.alternatives;
    final crop = item.cropIdentificationId;
    if (named == null && crop != null) {
      try {
        final found = await forMedia(item.media.id);
        named = found
            .where((i) => i.id == crop)
            .firstOrNull
            ?.candidates
            .take(suggestionAlternatives)
            .toList();
      } on Object {
        // Matches are a shortcut: the search still finds any species.
        named = null;
      }
    }
    for (final n in named ?? const <NamedCandidate>[]) {
      final candidate = n.candidate;
      if (NamedSpecies.candidate(candidate).namesSpeciesOf(row)) continue;
      if (seen.add(candidate.gbifKey)) matches.add(candidate);
      if (matches.length == kReviewMatchesShown) return matches;
    }
  }
  return matches;
}

/// Asks what [items] of [row] really show (issue #5854): one of the app's
/// possible matches, or any species from the search. Null when the diver
/// closes it without naming one.
Future<NamedSpecies?> pickAnotherSpecies(
  BuildContext context,
  WidgetRef ref, {
  required ReviewRow row,
  required List<ReviewItem> items,
}) async {
  final matches = await reviewMatches(
    row,
    items,
    forMedia: ref.read(mediaIdentificationRepositoryProvider).forMedia,
  );
  if (!context.mounted) return null;
  final picked = await showModalBottomSheet<Object>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => AnotherSpeciesSheet(matches: matches),
  );
  if (picked is NamedSpecies) return picked;
  if (picked != AnotherSpeciesSheet.search || !context.mounted) return null;
  final species = await showModalBottomSheet<Species>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, controller) => SpeciesPickerSheet(
        scrollController: controller,
        // A tag needs only the species.
        showAbundance: false,
        onSpeciesSelected: (species, _, _) =>
            Navigator.of(sheetContext).pop(species),
      ),
    ),
  );
  return species == null ? null : NamedSpecies.species(species);
}

/// What is it: the app's possible [matches], each a tap that names it, and
/// a way into the search of every species. Pops the [NamedSpecies] picked,
/// or [search].
class AnotherSpeciesSheet extends ConsumerWidget {
  const AnotherSpeciesSheet({super.key, required this.matches});

  /// What the sheet pops when the diver asks for the search.
  static const search = #speciesReviewSearch;

  final List<PackCandidate> matches;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(Spacing.s16),
      children: [
        Text(
          l10n.speciesReview_anotherTitle,
          style: theme.textTheme.titleLarge,
        ),
        if (matches.isNotEmpty) ...[
          const SizedBox(height: Spacing.s12),
          Text(
            l10n.media_species_possibleMatches,
            style: theme.textTheme.titleSmall,
          ),
          for (final match in matches)
            ListTile(
              key: ValueKey('species_review_match_${match.gbifKey}'),
              contentPadding: EdgeInsets.zero,
              title: Text(candidateDisplayName(l10n, match, packNamesNow(ref))),
              subtitle: Text(
                match.scientificName,
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  Navigator.of(context).pop(NamedSpecies.candidate(match)),
            ),
        ],
        const SizedBox(height: Spacing.s12),
        OutlinedButton.icon(
          key: const ValueKey('species_review_search_all'),
          icon: const Icon(Icons.search),
          label: Text(l10n.speciesReview_searchAllSpecies),
          onPressed: () => Navigator.of(context).pop(search),
        ),
      ],
    );
  }
}
