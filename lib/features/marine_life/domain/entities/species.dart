import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';

/// Marine species entity
class Species extends Equatable {
  final String id;
  final String commonName;
  final String? scientificName;
  final SpeciesCategory category;
  final String? taxonomyClass;
  final String? description;
  final String? photoPath;
  final bool isBuiltIn;

  /// Whether this entry stands for a kind of animal ("Turtle") rather than
  /// one species (issue #5692). A group has no scientific name and is left
  /// out of species counts.
  final bool isGroup;

  const Species({
    required this.id,
    required this.commonName,
    this.scientificName,
    required this.category,
    this.taxonomyClass,
    this.description,
    this.photoPath,
    this.isBuiltIn = false,
    this.isGroup = false,
  });

  /// Display name with scientific name if available
  String get displayName {
    if (scientificName != null && scientificName!.isNotEmpty) {
      return '$commonName ($scientificName)';
    }
    return commonName;
  }

  Species copyWith({
    String? id,
    String? commonName,
    String? scientificName,
    SpeciesCategory? category,
    String? taxonomyClass,
    String? description,
    String? photoPath,
    bool? isBuiltIn,
    bool? isGroup,
  }) {
    return Species(
      id: id ?? this.id,
      commonName: commonName ?? this.commonName,
      scientificName: scientificName ?? this.scientificName,
      category: category ?? this.category,
      taxonomyClass: taxonomyClass ?? this.taxonomyClass,
      description: description ?? this.description,
      photoPath: photoPath ?? this.photoPath,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      isGroup: isGroup ?? this.isGroup,
    );
  }

  @override
  List<Object?> get props => [
    id,
    commonName,
    scientificName,
    category,
    taxonomyClass,
    description,
    photoPath,
    isBuiltIn,
    isGroup,
  ];
}

/// Aggregated species sighting data for a dive site
class SiteSpeciesSummary extends Equatable {
  final String speciesId;
  final String speciesName;
  final SpeciesCategory category;
  final int sightingCount; // Total times spotted across all dives at site
  /// Animals recorded across those dives: an exact count as recorded, a REEF
  /// group at its lower bound (Single 1, Few 2, Many 11, Abundant 101) and
  /// Seen as one, so a school logged as Many outweighs one fish.
  final int animalCount;
  final int diveCount; // Number of dives where spotted

  /// Whether the entry is a group of animals, not a species (issue #5692).
  final bool isGroup;

  const SiteSpeciesSummary({
    required this.speciesId,
    required this.speciesName,
    required this.category,
    required this.sightingCount,
    required this.animalCount,
    required this.diveCount,
    this.isGroup = false,
  });

  @override
  List<Object?> get props => [
    speciesId,
    speciesName,
    category,
    sightingCount,
    animalCount,
    diveCount,
    isGroup,
  ];
}

/// Expected species entry for a dive site (manually curated)
class SiteSpeciesEntry extends Equatable {
  final String id;
  final String siteId;
  final String speciesId;
  final String speciesName;
  final SpeciesCategory category;
  final String notes;
  final DateTime createdAt;

  /// Whether the entry is a group of animals, not a species (issue #5692).
  final bool isGroup;

  const SiteSpeciesEntry({
    required this.id,
    required this.siteId,
    required this.speciesId,
    required this.speciesName,
    required this.category,
    this.notes = '',
    required this.createdAt,
    this.isGroup = false,
  });

  @override
  List<Object?> get props => [
    id,
    siteId,
    speciesId,
    speciesName,
    category,
    notes,
    createdAt,
    isGroup,
  ];
}

/// A sighting of a species during a dive
class Sighting extends Equatable {
  final String id;
  final String diveId;
  final String speciesId;
  final String speciesName; // Denormalized for easy display
  final SpeciesCategory? speciesCategory;

  /// Whether what was seen is a group of animals, not a species (issue
  /// #5692). Read with the name, from the species entry.
  final bool isGroup;

  /// How many animals the sighting records: Seen (the default for a new
  /// sighting), a REEF group, or [SightingAbundance.exact] with the number
  /// in [count].
  final SightingAbundance abundance;

  /// The exact number of animals for [SightingAbundance.exact]; 1 otherwise.
  final int count;
  final String notes;

  /// When in the dive the diver saw it, in seconds from the dive start, or
  /// null for no time (issue #5092). Its depth is read from the profile.
  final int? seenAtSeconds;

  /// Stored sightings of the dive that an edit not saved yet merged into
  /// this one (issue #5884). The list shows the merge at once; Save then
  /// merges the rows in the store, their photo tags included. Never stored:
  /// a sighting read from the store has none.
  final Set<String> mergedSightingIds;

  const Sighting({
    required this.id,
    required this.diveId,
    required this.speciesId,
    required this.speciesName,
    this.speciesCategory,
    this.isGroup = false,
    this.abundance = SightingAbundance.seen,
    this.count = 1,
    this.notes = '',
    this.seenAtSeconds,
    this.mergedSightingIds = const {},
  });

  /// [abundance] and [count] together.
  SightingAmount get amount => (abundance: abundance, count: count);

  /// A copy with the fields given. [clearSeenAt] drops the time, which a
  /// null [seenAtSeconds] cannot say.
  Sighting copyWith({
    String? id,
    String? diveId,
    String? speciesId,
    String? speciesName,
    SpeciesCategory? speciesCategory,
    bool? isGroup,
    SightingAbundance? abundance,
    int? count,
    String? notes,
    int? seenAtSeconds,
    bool clearSeenAt = false,
    Set<String>? mergedSightingIds,
  }) {
    return Sighting(
      id: id ?? this.id,
      diveId: diveId ?? this.diveId,
      speciesId: speciesId ?? this.speciesId,
      speciesName: speciesName ?? this.speciesName,
      speciesCategory: speciesCategory ?? this.speciesCategory,
      isGroup: isGroup ?? this.isGroup,
      abundance: abundance ?? this.abundance,
      count: count ?? this.count,
      notes: notes ?? this.notes,
      seenAtSeconds: clearSeenAt ? null : seenAtSeconds ?? this.seenAtSeconds,
      mergedSightingIds: mergedSightingIds ?? this.mergedSightingIds,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diveId,
    speciesId,
    speciesName,
    speciesCategory,
    isGroup,
    abundance,
    count,
    notes,
    seenAtSeconds,
    mergedSightingIds,
  ];
}
