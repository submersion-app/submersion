import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';

/// The species most recently added to the life list (issue #5531): by when
/// each was first seen, newest first, at most [limit]. A later dive on the
/// same day is the newer addition; species first seen on the same dive
/// share a time and are ordered by id, so the row never reshuffles. A group
/// is not a species added (issue #5692).
List<SeenSpecies> newestSpecies(List<SeenSpecies> entries, {int limit = 12}) {
  final sorted =
      [
        for (final entry in entries)
          if (!entry.species.isGroup) entry,
      ]..sort((a, b) {
        final byDate = b.firstSeen.compareTo(a.firstSeen);
        return byDate != 0 ? byDate : a.species.id.compareTo(b.species.id);
      });
  return sorted.take(limit).toList();
}
