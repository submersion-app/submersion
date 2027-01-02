import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/compose_marks.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_import/domain/models/dive_match_record.dart';
import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/features/dive_import/domain/services/dive_start_time_index.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_types/domain/dive_type_name_key.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/query/built_in_dive_type_names.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/import_wizard/domain/models/entity_match_result.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/services/import_site_location.dart';
import 'package:submersion/features/universal_import/data/services/within_file_dive_duplicates.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/domain/entities/currency_scope.dart';

/// Result of duplicate checking across all entity types in an import payload.
class ImportDuplicateResult {
  /// Per entity type: set of indices that are duplicates.
  final Map<ImportEntityType, Set<int>> duplicates;

  /// Dive-specific match results with detailed scores.
  final Map<int, DiveMatchResult> diveMatches;

  /// Entity match results for non-dive duplicates, keyed by entity type and
  /// item index.
  final Map<ImportEntityType, Map<int, EntityMatchResult>> entityMatches;

  const ImportDuplicateResult({
    this.duplicates = const {},
    this.diveMatches = const {},
    this.entityMatches = const {},
  });

  bool get hasDuplicates =>
      duplicates.values.any((s) => s.isNotEmpty) || diveMatches.isNotEmpty;

  int get totalDuplicates =>
      duplicates.values.fold(0, (sum, s) => sum + s.length) +
      diveMatches.length;

  /// Check if a specific item is flagged as a duplicate.
  bool isDuplicate(ImportEntityType type, int index) {
    if (type == ImportEntityType.dives) {
      return diveMatches.containsKey(index);
    }
    return duplicates[type]?.contains(index) ?? false;
  }

  /// Get the dive match result for a specific dive index, if any.
  DiveMatchResult? diveMatchFor(int index) => diveMatches[index];
}

/// Checks import payload entities against existing data for duplicates.
///
/// Matching strategies:
/// - Name matching (case-insensitive) for simple entities
/// - Lat/lon proximity (100m) for sites
/// - Name + type compound matching for equipment and certifications
/// - Source UUID exact match (first pass) then fuzzy [DiveMatcher] scoring for
///   dives
class ImportDuplicateChecker {
  const ImportDuplicateChecker();

  static final _dateFormatter = DateFormat('MMM d, yyyy');

  /// Score assigned to dives matched via `sourceUuid` exact match. Chosen to
  /// be above [DiveMatcher]'s probable-duplicate threshold (0.7) so callers
  /// can treat the match as a certainty without any content comparison.
  static const double _sourceUuidMatchScore = 1.0;

  /// Check all entity types in [payload] against existing data.
  ///
  /// [existingSourceUuidByDiveId] maps each existing dive's id to the
  /// `source_uuid` from its primary (or any) `dive_data_sources` row. Callers
  /// build this map by querying `DiveDataSources`; it is optional because
  /// paths that never touch source UUIDs (tests, legacy callers) can pass an
  /// empty map. When an incoming dive carries a matching `sourceUuid` in its
  /// payload map, this short-circuits fuzzy content matching — faster and
  /// more precise for cross-format re-imports.
  ///
  /// [units] renders the site match preview's coordinates in the diver's
  /// notation; the default keeps decimal degrees for callers without settings.
  ImportDuplicateResult check({
    required ImportPayload payload,
    required List<DiveMatchRecord> existingDives,
    required List<DiveSite> existingSites,
    required List<Trip> existingTrips,
    required List<EquipmentItem> existingEquipment,
    required List<Buddy> existingBuddies,
    required List<DiveCenter> existingDiveCenters,
    required List<Certification> existingCertifications,
    required List<Tag> existingTags,
    required List<DiveTypeEntity> existingDiveTypes,
    Map<String, String> existingSourceUuidByDiveId = const {},
    DiveMatcher matcher = const DiveMatcher(),
    bool checkIntraBatch = false,
    bool checkWithinFile = false,
    UnitFormatter units = const UnitFormatter(AppSettings()),
    CertificationCatalog? certificationCatalog,
  }) {
    final catalog = certificationCatalog ?? CertificationCatalog.builtInOnly;
    final duplicates = <ImportEntityType, Set<int>>{};
    final entityMatches = <ImportEntityType, Map<int, EntityMatchResult>>{};

    _checkEntityIfPresent(
      duplicates,
      entityMatches,
      ImportEntityType.trips,
      payload,
      (items) => _checkTripDuplicates(items, existingTrips),
    );

    _checkEntityIfPresent(
      duplicates,
      entityMatches,
      ImportEntityType.sites,
      payload,
      (items) => _checkSiteDuplicates(items, existingSites, units),
    );

    _checkEntityIfPresent(
      duplicates,
      entityMatches,
      ImportEntityType.equipment,
      payload,
      (items) => _checkEquipmentDuplicates(items, existingEquipment),
    );

    _checkEntityIfPresent(
      duplicates,
      entityMatches,
      ImportEntityType.buddies,
      payload,
      (items) => _checkBuddyDuplicates(items, existingBuddies),
    );

    _checkEntityIfPresent(
      duplicates,
      entityMatches,
      ImportEntityType.diveCenters,
      payload,
      (items) => _checkDiveCenterDuplicates(items, existingDiveCenters),
    );

    _checkEntityIfPresent(
      duplicates,
      entityMatches,
      ImportEntityType.certifications,
      payload,
      (items) =>
          _checkCertificationDuplicates(items, existingCertifications, catalog),
    );

    _checkEntityIfPresent(
      duplicates,
      entityMatches,
      ImportEntityType.tags,
      payload,
      (items) => _checkTagDuplicates(items, existingTags),
    );

    _checkEntityIfPresent(
      duplicates,
      entityMatches,
      ImportEntityType.diveTypes,
      payload,
      (items) => _checkDiveTypeDuplicates(
        items,
        existingDiveTypes,
        _diveTypesCountedByRules(payload),
      ),
    );

    final dives = payload.entitiesOf(ImportEntityType.dives);
    final diveMatches = dives.isNotEmpty
        ? _checkDiveDuplicates(
            dives,
            existingDives,
            existingSourceUuidByDiveId,
            matcher,
            checkIntraBatch: checkIntraBatch,
            checkWithinFile: checkWithinFile,
          )
        : <int, DiveMatchResult>{};

    return ImportDuplicateResult(
      duplicates: duplicates,
      diveMatches: diveMatches,
      entityMatches: entityMatches,
    );
  }

  // ======================== Orchestration Helper ========================

  void _checkEntityIfPresent(
    Map<ImportEntityType, Set<int>> duplicates,
    Map<ImportEntityType, Map<int, EntityMatchResult>> entityMatches,
    ImportEntityType type,
    ImportPayload payload,
    _EntityCheckResult Function(List<Map<String, dynamic>>) checker,
  ) {
    final items = payload.entitiesOf(type);
    if (items.isNotEmpty) {
      final result = checker(items);
      if (result.indices.isNotEmpty) {
        duplicates[type] = result.indices;
      }
      if (result.matches.isNotEmpty) {
        entityMatches[type] = result.matches;
      }
    }
  }

  // ======================== Trip Matching ========================

  _EntityCheckResult _checkTripDuplicates(
    List<Map<String, dynamic>> importedItems,
    List<Trip> existingTrips,
  ) {
    final existingByLower = <String, Trip>{};
    for (final trip in existingTrips) {
      existingByLower[trip.name.toLowerCase()] = trip;
    }

    final indices = <int>{};
    final matches = <int, EntityMatchResult>{};

    for (var i = 0; i < importedItems.length; i++) {
      final name = importedItems[i]['name'] as String?;
      if (name == null) continue;

      final existing = existingByLower[name.toLowerCase()];
      if (existing != null) {
        indices.add(i);
        matches[i] = _buildTripMatch(importedItems[i], existing);
      }
    }

    return _EntityCheckResult(indices: indices, matches: matches);
  }

  EntityMatchResult _buildTripMatch(
    Map<String, dynamic> incoming,
    Trip existing,
  ) {
    final startDate = incoming['startDate'] as DateTime?;
    final endDate = incoming['endDate'] as DateTime?;
    final location = incoming['location'] as String?;

    return EntityMatchResult(
      existingId: existing.id,
      existingName: existing.name,
      existingFields: {
        'Name': existing.name,
        'Start Date': existing.startDate == null
            ? null
            : _dateFormatter.format(existing.startDate!),
        'End Date': existing.endDate == null
            ? null
            : _dateFormatter.format(existing.endDate!),
        'Location': existing.location,
      },
      incomingFields: {
        'Name': incoming['name'] as String?,
        'Start Date': startDate != null
            ? _dateFormatter.format(startDate)
            : null,
        'End Date': endDate != null ? _dateFormatter.format(endDate) : null,
        'Location': location,
      },
    );
  }

  // ======================== Buddy Matching ========================

  _EntityCheckResult _checkBuddyDuplicates(
    List<Map<String, dynamic>> importedItems,
    List<Buddy> existingBuddies,
  ) {
    final existingByLower = <String, Buddy>{};
    for (final buddy in existingBuddies) {
      existingByLower[buddy.name.toLowerCase()] = buddy;
    }

    final indices = <int>{};
    final matches = <int, EntityMatchResult>{};

    for (var i = 0; i < importedItems.length; i++) {
      final name = importedItems[i]['name'] as String?;
      if (name == null) continue;

      final existing = existingByLower[name.toLowerCase()];
      if (existing != null) {
        indices.add(i);
        matches[i] = _buildBuddyMatch(importedItems[i], existing);
      }
    }

    return _EntityCheckResult(indices: indices, matches: matches);
  }

  EntityMatchResult _buildBuddyMatch(
    Map<String, dynamic> incoming,
    Buddy existing,
  ) {
    return EntityMatchResult(
      existingId: existing.id,
      existingName: existing.name,
      existingFields: {
        'Name': existing.name,
        'Email': existing.email,
        'Phone': existing.phone,
      },
      incomingFields: {
        'Name': incoming['name'] as String?,
        'Email': incoming['email'] as String?,
        'Phone': incoming['phone'] as String?,
      },
    );
  }

  // ======================== Tag Matching ========================

  _EntityCheckResult _checkTagDuplicates(
    List<Map<String, dynamic>> importedItems,
    List<Tag> existingTags,
  ) {
    final existingByLower = <String, Tag>{};
    for (final tag in existingTags) {
      existingByLower[tag.name.toLowerCase()] = tag;
    }

    final indices = <int>{};
    final matches = <int, EntityMatchResult>{};

    for (var i = 0; i < importedItems.length; i++) {
      final name = importedItems[i]['name'] as String?;
      if (name == null) continue;

      final existing = existingByLower[name.toLowerCase()];
      if (existing != null) {
        indices.add(i);
        matches[i] = EntityMatchResult(
          existingId: existing.id,
          existingName: existing.name,
          existingFields: {'Name': existing.name},
          incomingFields: {'Name': name},
        );
      }
    }

    return _EntityCheckResult(indices: indices, matches: matches);
  }

  // ======================== Dive Center Matching ========================

  _EntityCheckResult _checkDiveCenterDuplicates(
    List<Map<String, dynamic>> importedItems,
    List<DiveCenter> existingDiveCenters,
  ) {
    final existingByLower = <String, DiveCenter>{};
    for (final center in existingDiveCenters) {
      existingByLower[center.name.toLowerCase()] = center;
    }

    final indices = <int>{};
    final matches = <int, EntityMatchResult>{};

    for (var i = 0; i < importedItems.length; i++) {
      final name = importedItems[i]['name'] as String?;
      if (name == null) continue;

      final existing = existingByLower[name.toLowerCase()];
      if (existing != null) {
        indices.add(i);
        matches[i] = _buildDiveCenterMatch(importedItems[i], existing);
      }
    }

    return _EntityCheckResult(indices: indices, matches: matches);
  }

  EntityMatchResult _buildDiveCenterMatch(
    Map<String, dynamic> incoming,
    DiveCenter existing,
  ) {
    return EntityMatchResult(
      existingId: existing.id,
      existingName: existing.name,
      existingFields: {
        'Name': existing.name,
        'Location': existing.fullLocationString,
        'Phone': existing.phone,
        'Email': existing.email,
      },
      incomingFields: {
        'Name': incoming['name'] as String?,
        'Location':
            incoming['location'] as String? ?? incoming['country'] as String?,
        'Phone': incoming['phone'] as String?,
        'Email': incoming['email'] as String?,
      },
    );
  }

  // ======================== Site Matching ========================

  _EntityCheckResult _checkSiteDuplicates(
    List<Map<String, dynamic>> importedSites,
    List<DiveSite> existingSites,
    UnitFormatter units,
  ) {
    final existingByNameLower = <String, List<DiveSite>>{};
    for (final site in existingSites) {
      (existingByNameLower[site.name.toLowerCase()] ??= []).add(site);
    }

    final indices = <int>{};
    final matches = <int, EntityMatchResult>{};

    for (var i = 0; i < importedSites.length; i++) {
      final name = importedSites[i]['name'] as String?;

      // Check name match first.
      if (name != null) {
        final namesakes = existingByNameLower[name.toLowerCase()];
        if (namesakes != null) {
          final existing = ImportSiteLocation.namesakeOf(
            importedSites[i],
            namesakes,
          );
          indices.add(i);
          matches[i] = _buildSiteMatch(importedSites[i], existing, units);
          continue;
        }
      }

      // Secondary: lat/lon proximity (within 100 meters).
      final lat = importedSites[i]['latitude'] as double?;
      final lon = importedSites[i]['longitude'] as double?;
      if (lat != null && lon != null) {
        for (final existing in existingSites) {
          if (existing.location != null) {
            final distance = _haversineDistance(
              lat,
              lon,
              existing.location!.latitude,
              existing.location!.longitude,
            );
            if (distance <= 100) {
              indices.add(i);
              matches[i] = _buildSiteMatch(importedSites[i], existing, units);
              break;
            }
          }
        }
      }
    }

    return _EntityCheckResult(indices: indices, matches: matches);
  }

  EntityMatchResult _buildSiteMatch(
    Map<String, dynamic> incoming,
    DiveSite existing,
    UnitFormatter units,
  ) {
    final lat = incoming['latitude'] as double?;
    final lon = incoming['longitude'] as double?;
    final incomingLocation = (lat != null && lon != null)
        ? units.formatCoordinates(lat, lon)
        : incoming['location'] as String?;

    // Both sides of the preview must speak the same notation, or a match
    // reads as a mismatch.
    final existingLocation = existing.location == null
        ? null
        : units.formatCoordinates(
            existing.location!.latitude,
            existing.location!.longitude,
          );

    final maxDepth = incoming['maxDepth'] as double?;
    final existingMaxDepth = existing.maxDepth;

    return EntityMatchResult(
      existingId: existing.id,
      existingName: existing.name,
      existingFields: {
        'Name': existing.name,
        'Location': existingLocation,
        'Max Depth': existingMaxDepth != null
            ? '${existingMaxDepth.toStringAsFixed(1)}m'
            : null,
        'Country': existing.country,
        'Region': existing.region,
      },
      incomingFields: {
        'Name': incoming['name'] as String?,
        'Location': incomingLocation,
        'Max Depth': maxDepth != null
            ? '${maxDepth.toStringAsFixed(1)}m'
            : null,
        'Country': incoming['country'] as String?,
        'Region': incoming['region'] as String?,
      },
    );
  }

  // ======================== Equipment Matching ========================

  _EntityCheckResult _checkEquipmentDuplicates(
    List<Map<String, dynamic>> importedEquipment,
    List<EquipmentItem> existingEquipment,
  ) {
    final existingByKey = <String, EquipmentItem>{};
    final existingByName = <String, List<EquipmentItem>>{};
    for (final item in existingEquipment) {
      final name = item.name.toLowerCase();
      existingByKey['$name|${item.type.name}'] = item;
      (existingByName[name] ??= []).add(item);
    }

    final indices = <int>{};
    final matches = <int, EntityMatchResult>{};

    for (var i = 0; i < importedEquipment.length; i++) {
      final name = importedEquipment[i]['name'] as String?;
      if (name == null) continue;

      final nameLower = name.toLowerCase();
      final type = _importedEquipmentType(importedEquipment[i]['type']);
      // `other` records that the type was unknown (older importers left
      // MacDive XML and CSV gear unclassified), so it cannot tell two
      // same-named items apart: when either side is `other`, fall back to
      // the name. An exact name + type match still wins.
      final existing =
          existingByKey['$nameLower|${type.name}'] ??
          existingByName[nameLower]
              ?.where(
                (item) =>
                    type == EquipmentType.other ||
                    item.type == EquipmentType.other,
              )
              .firstOrNull;
      if (existing != null) {
        indices.add(i);
        matches[i] = _buildEquipmentMatch(importedEquipment[i], existing);
      }
    }

    return _EntityCheckResult(indices: indices, matches: matches);
  }

  /// The type the importer will store for [value]: an [EquipmentType], or a
  /// case-insensitive enum name, else [EquipmentType.other], matching
  /// `UddfEntityImporter._parseEquipmentType`.
  static EquipmentType _importedEquipmentType(Object? value) {
    if (value is EquipmentType) return value;
    if (value is String) {
      final lower = value.toLowerCase();
      for (final type in EquipmentType.values) {
        if (type.name.toLowerCase() == lower) return type;
      }
    }
    return EquipmentType.other;
  }

  EntityMatchResult _buildEquipmentMatch(
    Map<String, dynamic> incoming,
    EquipmentItem existing,
  ) {
    final typeValue = incoming['type'];
    String? typeStr;
    if (typeValue is EquipmentType) {
      typeStr = typeValue.displayName;
    } else if (typeValue is String) {
      typeStr = typeValue;
    }

    return EntityMatchResult(
      existingId: existing.id,
      existingName: existing.name,
      existingFields: {
        'Name': existing.name,
        'Type': existing.type.displayName,
        'Brand': existing.brand,
        'Model': existing.model,
        'Serial': existing.serialNumber,
      },
      incomingFields: {
        'Name': incoming['name'] as String?,
        'Type': typeStr,
        'Brand': incoming['brand'] as String?,
        'Model': incoming['model'] as String?,
        'Serial': incoming['serialNumber'] as String?,
      },
    );
  }

  // ======================== Certification Matching ========================

  _EntityCheckResult _checkCertificationDuplicates(
    List<Map<String, dynamic>> importedCerts,
    List<Certification> existingCerts,
    CertificationCatalog catalog,
  ) {
    final existingByKey = <String, Certification>{};
    for (final cert in existingCerts) {
      final name = cert.name.toLowerCase();
      existingByKey['$name|${cert.agency.toLowerCase()}'] = cert;
      // An imported custom agency arrives as its name, not the stored id
      // (issue #690), so the agency's name is a second key.
      final agencyName = catalog.agency(cert.agency).interchangeName;
      existingByKey.putIfAbsent(
        '$name|${agencyName.toLowerCase()}',
        () => cert,
      );
    }

    final indices = <int>{};
    final matches = <int, EntityMatchResult>{};

    for (var i = 0; i < importedCerts.length; i++) {
      final name = importedCerts[i]['name'] as String?;
      if (name == null) continue;

      final agencyValue = importedCerts[i]['agency'];
      String agencyStr;
      if (agencyValue is CertificationAgency) {
        agencyStr = agencyValue.name.toLowerCase();
      } else if (agencyValue is String) {
        agencyStr = agencyValue.toLowerCase();
      } else {
        continue;
      }

      final key = '${name.toLowerCase()}|$agencyStr';
      final existing = existingByKey[key];
      if (existing != null) {
        indices.add(i);
        matches[i] = _buildCertificationMatch(
          importedCerts[i],
          existing,
          catalog,
        );
      }
    }

    return _EntityCheckResult(indices: indices, matches: matches);
  }

  EntityMatchResult _buildCertificationMatch(
    Map<String, dynamic> incoming,
    Certification existing,
    CertificationCatalog catalog,
  ) {
    final agencyValue = incoming['agency'];
    String? agencyStr;
    if (agencyValue is CertificationAgency) {
      agencyStr = agencyValue.displayName;
    } else if (agencyValue is String) {
      agencyStr = agencyValue;
    }

    final date =
        incoming['date'] as DateTime? ?? incoming['issueDate'] as DateTime?;

    return EntityMatchResult(
      existingId: existing.id,
      existingName: existing.name,
      existingFields: {
        'Name': existing.name,
        'Agency': catalog.agency(existing.agency).interchangeName,
        'Date': existing.issueDate != null
            ? _dateFormatter.format(existing.issueDate!)
            : null,
      },
      incomingFields: {
        'Name': incoming['name'] as String?,
        'Agency': agencyStr,
        'Date': date != null ? _dateFormatter.format(date) : null,
      },
    );
  }

  // ======================== Dive Type Matching ========================

  /// The dive type ids the certification currency rows of a Submersion
  /// backup in [payload] name.
  static Set<String> _diveTypesCountedByRules(ImportPayload payload) => {
    for (final key in const [
      ImportPayload.currencyRulesKey,
      ImportPayload.currencyPrefsKey,
    ])
      if (payload.metadata[key] case final List<dynamic> rows)
        for (final row in rows)
          if (row case {'countedDiveTypeIds': final String types})
            ...CurrencyScopeCodec.decodeStrings(types),
  };

  _EntityCheckResult _checkDiveTypeDuplicates(
    List<Map<String, dynamic>> importedTypes,
    List<DiveTypeEntity> existingTypes,
    Set<String> countedByRules,
  ) {
    final existingByName = <String, DiveTypeEntity>{};
    final existingById = <String, DiveTypeEntity>{};
    for (final t in existingTypes) {
      // Composed: a letter and its mark can be one character or two.
      existingByName[composeMarks(t.name.toLowerCase())] = t;
      existingById[t.id.toLowerCase()] = t;
    }

    final fileNames = [
      for (final type in importedTypes) ?type['name'] as String?,
    ];
    final timesFormerId = <String, int>{};
    for (final id in fileNames.expand(formerDiveTypeIds)) {
      timesFormerId[id] = (timesFormerId[id] ?? 0) + 1;
    }

    final indices = <int>{};
    final matches = <int, EntityMatchResult>{};

    for (var i = 0; i < importedTypes.length; i++) {
      final name = importedTypes[i]['name'] as String?;
      final id = importedTypes[i]['id'] as String?;

      DiveTypeEntity? existing;
      if (name != null) {
        existing = existingByName[composeMarks(name.toLowerCase())];
      }
      if (existing == null && id != null) {
        existing = existingById[id.toLowerCase()];
      }
      // Built-in types are stored with English names and shown translated, so
      // a name the diver reads in the app matches neither of the above (issue
      // #6232). The diver's own row on a built-in id keeps its own label, so
      // it is not matched by a translation. Nor is a type a currency rule of
      // the file counts by id, since the rule is restored as written.
      if (existing == null && name != null && !countedByRules.contains(id)) {
        final builtIn = existingById[builtInDiveTypeIdInFile(name, fileNames)];
        if (builtIn != null && builtIn.isBuiltIn) existing = builtIn;
        existing ??= _typeUnderFormerId(name, id, existingById, timesFormerId);
      }

      if (existing != null) {
        indices.add(i);
        matches[i] = EntityMatchResult(
          existingId: existing.id,
          existingName: existing.name,
          existingFields: {'Name': existing.name},
          incomingFields: {'Name': name},
        );
      }
    }

    return _EntityCheckResult(indices: indices, matches: matches);
  }

  /// The type in the library that an import before #6232 stored under the slug
  /// of [name], when [id] is the one imports give that name now.
  ///
  /// The slug alone says little, so it counts for the built-in type it names
  /// ("Night" beside the same word in another script) and for a type the
  /// diver renamed since: one whose own name still makes the slug is another
  /// type. Nor does it count when several types of the file make it.
  static DiveTypeEntity? _typeUnderFormerId(
    String name,
    String? id,
    Map<String, DiveTypeEntity> existingById,
    Map<String, int> timesFormerId,
  ) {
    if (id == null || id != importedDiveTypeId(name)) return null;
    for (final former in formerDiveTypeIds(name)) {
      final type = existingById[former];
      if (type == null) continue;
      if (type.isBuiltIn) return type;
      if (timesFormerId[former] == 1 &&
          readableDiveTypeSlug(type.name) != former) {
        return type;
      }
    }
    return null;
  }

  // ======================== Dive Matching ========================

  Map<int, DiveMatchResult> _checkDiveDuplicates(
    List<Map<String, dynamic>> importedDives,
    List<DiveMatchRecord> existingDives,
    Map<String, String> existingSourceUuidByDiveId,
    DiveMatcher matcher, {
    bool checkIntraBatch = false,
    bool checkWithinFile = false,
  }) {
    // The intra-batch pass must run even against an empty database — a
    // first-ever bulk import is exactly where cross-file duplicates appear.
    if (existingDives.isEmpty && !checkIntraBatch && !checkWithinFile) {
      return {};
    }

    final matches = <int, DiveMatchResult>{};
    final handled = <int>{};

    // Pass I (batch imports only): match dives against EARLIER dives in the
    // same payload. Runs before the database passes so an in-batch duplicate
    // is not also double-reported against the database.
    if (checkIntraBatch) {
      final seenUuidAt = <String, int>{};
      for (var i = 0; i < importedDives.length; i++) {
        final uuid = importedDives[i]['sourceUuid'] as String?;
        if (uuid == null || uuid.isEmpty) continue;
        final earlier = seenUuidAt[uuid];
        if (earlier != null) {
          matches[i] = DiveMatchResult(
            diveId: '',
            inBatchIndex: earlier,
            score: _sourceUuidMatchScore,
            timeDifferenceMs: 0,
            siteName: importedDives[earlier]['_sourceFile'] as String?,
          );
          handled.add(i);
        } else {
          seenUuidAt[uuid] = i;
        }
      }

      final importedByStart = DiveStartTimeIndex(
        importedDives.map((dive) => dive['dateTime'] as DateTime?),
      );

      for (var i = 1; i < importedDives.length; i++) {
        if (handled.contains(i)) continue;
        final dateTime = importedDives[i]['dateTime'] as DateTime?;
        if (dateTime == null) continue;
        final maxDepth = importedDives[i]['maxDepth'] as double? ?? 0;
        final durationSeconds =
            ((importedDives[i]['runtime'] as Duration?) ??
                    (importedDives[i]['duration'] as Duration?))
                ?.inSeconds ??
            0;

        final nearby = importedByStart.positionsNear(
          dateTime,
          DiveMatcher.candidateWindow,
        );
        for (final j in nearby) {
          if (j >= i) break;
          if (handled.contains(j)) continue;
          final otherDateTime = importedDives[j]['dateTime'] as DateTime;
          final otherDepth = importedDives[j]['maxDepth'] as double? ?? 0;
          final otherDuration =
              ((importedDives[j]['runtime'] as Duration?) ??
                      (importedDives[j]['duration'] as Duration?))
                  ?.inSeconds ??
              0;

          final score = matcher.calculateMatchScore(
            wearableStartTime: dateTime,
            wearableMaxDepth: maxDepth,
            wearableDurationSeconds: durationSeconds,
            existingStartTime: otherDateTime,
            existingMaxDepth: otherDepth,
            existingDurationSeconds: otherDuration,
          );

          if (matcher.isPossibleDuplicate(score)) {
            matches[i] = DiveMatchResult(
              diveId: '',
              inBatchIndex: j,
              score: score,
              timeDifferenceMs: dateTime
                  .difference(otherDateTime)
                  .inMilliseconds
                  .abs(),
              siteName: importedDives[j]['_sourceFile'] as String?,
            );
            handled.add(i);
            break;
          }
        }
      }
    }

    // Pass F (single files only): the same dive twice in one file (#3110).
    // Stricter than Pass I, which matches across files that overlap.
    if (checkWithinFile && !checkIntraBatch) {
      final withinFile = WithinFileDiveDuplicates.find(importedDives, matcher);
      matches.addAll(withinFile);
      handled.addAll(withinFile.keys);
    }

    // Pass 0: exact match by source_uuid. When a user imports MacDive's
    // SQLite and later re-imports the same dives from UDDF (or vice versa),
    // they share the same `sourceUuid`. Matching on that short-circuits
    // content fuzzy matching — faster and precise, since two dives with the
    // same source UUID are definitionally the same dive. A mismatched (or
    // missing) UUID never vetoes a content match; it only upgrades likely
    // matches to certain ones.
    final existingBySourceUuid = <String, DiveMatchRecord>{};
    if (existingSourceUuidByDiveId.isNotEmpty) {
      final existingById = <String, DiveMatchRecord>{
        for (final dive in existingDives) dive.id: dive,
      };
      existingSourceUuidByDiveId.forEach((diveId, uuid) {
        if (uuid.isEmpty) return;
        final dive = existingById[diveId];
        if (dive != null) {
          existingBySourceUuid[uuid] = dive;
        }
      });
    }

    if (existingBySourceUuid.isNotEmpty) {
      for (var i = 0; i < importedDives.length; i++) {
        if (handled.contains(i)) continue;
        final uuid = importedDives[i]['sourceUuid'] as String?;
        if (uuid == null || uuid.isEmpty) continue;
        final existing = existingBySourceUuid[uuid];
        if (existing == null) continue;

        matches[i] = DiveMatchResult(
          diveId: existing.id,
          score: _sourceUuidMatchScore,
          timeDifferenceMs: 0,
          siteName: existing.siteName,
          // The incoming dive's source data is already present on `existing`
          // (same source_uuid) — a re-import, not a new source. The wizard
          // defaults these to skip and excludes them from bulk-consolidate.
          matchedExistingSource: true,
        );
        handled.add(i);
      }
    }

    // Pass 1: content fuzzy matching for everything not already handled.
    final existingByStart = DiveStartTimeIndex(
      existingDives.map((dive) => dive.dateTime),
    );
    for (var i = 0; i < importedDives.length; i++) {
      if (handled.contains(i)) continue;

      final diveData = importedDives[i];
      final dateTime = diveData['dateTime'] as DateTime?;
      if (dateTime == null) continue;

      final maxDepth = diveData['maxDepth'] as double? ?? 0;
      final runtime = diveData['runtime'] as Duration?;
      final duration = diveData['duration'] as Duration?;
      final durationSeconds = (runtime ?? duration)?.inSeconds ?? 0;

      DiveMatchResult? bestMatch;
      final nearby = existingByStart.positionsNear(
        dateTime,
        DiveMatcher.candidateWindow,
      );
      for (final position in nearby) {
        final existing = existingDives[position];
        final existingDurationSeconds = existing.durationSeconds;

        final score = matcher.calculateMatchScore(
          wearableStartTime: dateTime,
          wearableMaxDepth: maxDepth,
          wearableDurationSeconds: durationSeconds,
          existingStartTime: existing.dateTime,
          existingMaxDepth: existing.maxDepth ?? 0,
          existingDurationSeconds: existingDurationSeconds,
        );

        if (matcher.isPossibleDuplicate(score)) {
          if (bestMatch == null || score > bestMatch.score) {
            bestMatch = DiveMatchResult(
              diveId: existing.id,
              score: score,
              timeDifferenceMs: dateTime
                  .difference(existing.dateTime)
                  .inMilliseconds
                  .abs(),
              depthDifferenceMeters: existing.maxDepth != null
                  ? (maxDepth - existing.maxDepth!).abs()
                  : null,
              durationDifferenceSeconds: existingDurationSeconds > 0
                  ? (durationSeconds - existingDurationSeconds).abs()
                  : null,
              siteName: existing.siteName,
            );
          }
        }
      }

      if (bestMatch != null) {
        matches[i] = bestMatch;
      }
    }

    return matches;
  }

  // ======================== Haversine ========================

  static double _haversineDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadius = 6371000.0;
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadius * c;
  }

  static double _toRadians(double degrees) => degrees * math.pi / 180;
}

/// Internal result from an entity-type duplicate check.
class _EntityCheckResult {
  final Set<int> indices;
  final Map<int, EntityMatchResult> matches;

  const _EntityCheckResult({required this.indices, required this.matches});
}
