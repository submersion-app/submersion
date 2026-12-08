import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';

/// The species most recently added to the life list (issue #5531): by the
/// day each was first seen, newest first, at most [limit]. Species first
/// seen on the same day are ordered by id, so the row never reshuffles.
List<SeenSpecies> newestSpecies(List<SeenSpecies> entries, {int limit = 12}) {
  final sorted = [...entries]
    ..sort((a, b) {
      final byDate = b.firstSeen.compareTo(a.firstSeen);
      return byDate != 0 ? byDate : a.species.id.compareTo(b.species.id);
    });
  return sorted.take(limit).toList();
}
