import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/services/divemate_dive_fields.dart';
import 'package:submersion/features/universal_import/data/services/divemate_payload_extras.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_dive_fields.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_equipment_mapper.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_note_lines.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_tank_slots.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_reference_mapper.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_site_keys.dart';
import 'package:submersion/features/universal_import/data/services/import_site_location.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_sightings_mapper.dart';
import 'package:submersion/features/universal_import/data/services/suit_classifier.dart';

/// Turns a [DivingLogLogbook] into an [ImportPayload].
///
/// Reference keys (`buddyRefs`, `buddyRoleRefs`, `tagRefs`, the nested
/// `site` map) are the ones registered in `payload_ref_keys.dart`, so
/// `PayloadMerger` and `PayloadDiverExpander` resolve them without any new
/// plumbing here.
class DivingLogDiveMapper {
  const DivingLogDiveMapper._();

  static ImportPayload toPayload(DivingLogLogbook logbook) {
    final warnings = <ImportWarning>[];
    final dives = <Map<String, dynamic>>[];
    final sitesByKey = <String, Map<String, dynamic>>{};
    final buddiesByName = <String, Map<String, dynamic>>{};
    final tagsByName = <String, Map<String, dynamic>>{};
    var sawOtu = false;
    // Counts of ids that matched no row, by kind, reported once each.
    final unresolved = <String, int>{};
    // Dives whose PlaceID names a row the file does not carry, or carries
    // with neither a name nor coordinates, and that no location text rescued.
    // They import without a site, which used to happen in silence (#2232).
    var divesMissingSite = 0;
    final siteKeys = DivingLogSiteKeys(logbook);
    final referenceSites = DivingLogReferenceMapper.sites(
      logbook,
      keys: siteKeys,
    );
    final referenceBuddies = DivingLogReferenceMapper.buddies(logbook);
    // A free-text name spelled like a Buddy record in another case is that
    // record. Registering it under its own spelling would emit a second
    // buddy whose name differs only in case.
    final recordNames = {
      for (final name in referenceBuddies.keys) name.toLowerCase(): name,
    };
    List<String> asRecorded(List<String> names) => [
      for (final name in names) recordNames[name.toLowerCase()] ?? name,
    ];
    final equipment = DivingLogEquipmentMapper.entities(logbook);
    final trips = DivingLogReferenceMapper.trips(logbook);
    for (final trip in logbook.tripsById.values) {
      if (trip.name != null &&
          !trips.containsKey('divinglog_trip_${trip.id}')) {
        warnings.add(
          ImportWarning(
            severity: ImportWarningSeverity.warning,
            code: ImportWarningCode.tripsNotImported,
            message:
                'Trip "${trip.name}" has no dates or dated dives and '
                'could not be imported.',
            entityType: ImportEntityType.trips,
            names: [trip.name!],
          ),
        );
      }
    }
    final images = logbook.unsupportedImageCounts;
    if (images.isNotEmpty) {
      warnings.add(
        ImportWarning(
          severity: ImportWarningSeverity.warning,
          code: ImportWarningCode.logbookImagesNotImported,
          message: [
            for (final MapEntry(:key, :value) in images.entries) '$value $key',
          ].join(', '),
          count: images.values.fold(0, (sum, n) => sum + n),
        ),
      );
    }
    final diveCenters = DivingLogReferenceMapper.diveCenters(logbook);
    final referenceDiveTypes = DivingLogReferenceMapper.diveTypes(logbook);
    final certifications = DivingLogReferenceMapper.certifications(logbook);
    final media = <Map<String, dynamic>>[];

    for (var i = 0; i < logbook.dives.length; i++) {
      final raw = logbook.dives[i];
      final start = _startTime(raw);
      if (start == null) {
        warnings.add(
          ImportWarning(
            severity: ImportWarningSeverity.warning,
            code: ImportWarningCode.divesSkipped,
            message: 'Skipped dive ${i + 1}: no readable date',
            entityType: ImportEntityType.dives,
            itemIndex: i,
          ),
        );
        continue;
      }

      final map = <String, dynamic>{'dateTime': start};
      if (raw.uuid != null) map['sourceUuid'] = raw.uuid;
      if (raw.number != null) map['diveNumber'] = raw.number;
      if (raw.depthMeters != null) map['maxDepth'] = raw.depthMeters;
      if (raw.avgDepthMeters != null) map['avgDepth'] = raw.avgDepthMeters;
      if (raw.diveTimeMinutes != null) {
        // Divetime is fractional minutes in real files (393 of 444 dives in
        // the reference logbook), so truncating to whole minutes would drop
        // up to 59 seconds from nearly every dive.
        map['duration'] = Duration(
          seconds: (raw.diveTimeMinutes! * 60).round(),
        );
      }
      if (raw.airTempCelsius != null) map['airTemp'] = raw.airTempCelsius;
      if (raw.waterTempCelsius != null) {
        map['waterTemp'] = raw.waterTempCelsius;
      }
      if (raw.weightKg != null) map['weightUsed'] = raw.weightKg;
      if (raw.computer != null) map['diveComputerModel'] = raw.computer;

      final visibility = _visibility(raw.visibilityCode);
      if (visibility != null) map['visibility'] = visibility;

      // The suit goes to notes, not equipment. The CSV importer learned
      // that the gear path duplicates suits: the exposure_suit type plus a
      // name-and-type dedupe that never matches. Equipment arrives in phase
      // 2 from the equipment table, where it has real identity. A dive that
      // lists such a suit needs no line (#6332); the importer adds it back
      // when that suit does not end up on the dive.
      final gearRefs = DivingLogEquipmentMapper.refsFor(logbook, raw);
      final suitLine = raw.divesuit == null
          ? null
          : '${DivingLogNoteLines.suitPrefix}${raw.divesuit}';
      final suitListed = gearRefs.any((ref) {
        final item = equipment[ref];
        return _suitTypes.contains(item?['type']) &&
            !namesOnlySuitAccessory('${item?['name']}');
      });
      if (suitLine != null && suitListed) map['suitNoteIfUnlinked'] = suitLine;
      final notes = [
        if (raw.comments != null) raw.comments!,
        if (suitLine != null && !suitListed) suitLine,
      ].join('\n\n');
      if (notes.isNotEmpty) map['notes'] = notes;

      final siteKey = siteKeys.keyFor(raw) ?? _siteKey(raw);
      if (siteKey != null) {
        if (!referenceSites.containsKey(siteKey)) {
          sitesByKey.putIfAbsent(siteKey, () {
            final site = <String, dynamic>{
              'uddfId': siteKey,
              'name': raw.place ?? raw.city ?? raw.country!,
            };
            if (raw.country != null) site['country'] = raw.country;
            if (raw.city != null) site['region'] = raw.city;
            return site;
          });
        }
        map['site'] = <String, dynamic>{'uddfId': siteKey};
      }
      if (raw.placeId != null && map['site'] == null) divesMissingSite++;

      // Refs carry the stored entity's id, never this row's spelling.
      // The maps dedupe on lowercase, so a log holding both `Alice` and
      // `alice` emits one buddy; a ref spelled the other way would then
      // match nothing in the importer's id map and the dive would lose the
      // link silently.
      // Ids win for the people they name. A dive that names its buddies by
      // id must not also emit those same people from the free-text column,
      // or each arrives twice under two spellings and the dive links to
      // only one of them. This is what turned a Buddy table of 16 people
      // into 68 entries in phase 1. A text name that matches no linked
      // buddy is someone else and is kept (#3110).
      final idBuddyRefs = [
        for (final id in raw.buddyIds)
          if (logbook.buddiesById[id]?.fullName case final String name) name,
      ];
      // Each person once, in source order: two ids sharing a name, or a
      // name repeated in the text, would otherwise link the dive twice.
      final buddyRefs = {
        ...idBuddyRefs,
        ..._refs(
          asRecorded(
            raw.buddyIds.isEmpty
                ? _names(raw.buddy)
                : _unlinkedNames(logbook, raw, idBuddyRefs),
          ),
          buddiesByName,
        ),
      }.toList();
      final divemasterRefs = _refs(
        asRecorded(_names(raw.divemaster)),
        buddiesByName,
      );
      if (buddyRefs.isNotEmpty) map['buddyRefs'] = buddyRefs;
      // The exact role, not `diveGuideRefs`: that one stands for whoever led
      // the dive in formats with a single leader field (#6231).
      if (divemasterRefs.isNotEmpty) {
        map['buddyRoleRefs'] = [
          for (final ref in divemasterRefs)
            {'buddyRef': ref, 'roleId': DiveRole.diveMasterId},
        ];
      }

      if (raw.supplyType != null && int.tryParse(raw.supplyType!) == null) {
        map['tagRefs'] = _refs([raw.supplyType!], tagsByName);
      }
      // DiveMate's deco-dive mark has no dive field. A tag keeps it
      // findable without adding a profile event, which would hide the
      // computed events on the dive's chart (#5944).
      if (raw.diveMate?.deco == 1) {
        // A set: a supply type that is itself "Deco" names the same tag.
        map['tagRefs'] = {
          ...?map['tagRefs'] as List<String>?,
          ..._refs([_decoTag], tagsByName),
        }.toList();
      }

      // Built before the profile because the gas-switch builder resolves
      // its tankRef against these.
      final tanks = _tanks(raw.tanks);
      DiveMateDiveFields.applyToTanks(tanks, raw.tanks);
      if (tanks.isNotEmpty) map['tanks'] = tanks;

      final profile = _profile(raw.samples, tanks);
      if (profile.isNotEmpty) map['profile'] = profile;
      final events = _ascentWarnings(raw.samples);
      if (events.isNotEmpty) map['events'] = events;
      final switches = _gasSwitches(raw.samples, tanks);
      if (switches.isNotEmpty) map['gasSwitches'] = switches;
      if (raw.samples.any((s) => s.otu != null)) sawOtu = true;

      if (gearRefs.isNotEmpty) map['equipmentRefs'] = gearRefs;

      if (raw.tripId != null &&
          trips.containsKey('divinglog_trip_${raw.tripId}')) {
        map['tripRef'] = 'divinglog_trip_${raw.tripId}';
      }
      // A shop folded into a same-name one links that one's entity (#5943).
      final center = raw.shopId == null
          ? null
          : diveCenters['divinglog_shop_${raw.shopId}'];
      if (center != null) map['diveCenterRef'] = center['uddfId'];
      final typeIds = DivingLogReferenceMapper.diveTypeIdsFor(logbook, raw);
      if (typeIds.isNotEmpty) map['diveTypeIds'] = typeIds;

      final sightings = DivingLogSightingsMapper.sightingsFor(logbook, raw);
      if (sightings.isNotEmpty) map['sightings'] = sightings;

      media.addAll(
        DivingLogSightingsMapper.mediaFor(logbook, raw, dives.length),
      );

      // An id pointing at a row the file does not contain is skipped above.
      // Counting it here turns a silent drop into one diagnostic per kind,
      // which is how this importer's earlier data losses went unnoticed.
      // Each count comes from the mapper that owns the resolution, applied
      // per id. Subtracting list lengths instead would report deduplication
      // as a gap, since two dive type ids sharing a name collapse to one
      // slug and nothing is actually missing.
      unresolved['buddy'] =
          (unresolved['buddy'] ?? 0) +
          DivingLogReferenceMapper.unresolvedBuddyCount(logbook, raw);
      unresolved['equipment'] =
          (unresolved['equipment'] ?? 0) +
          DivingLogEquipmentMapper.unresolvedCount(logbook, raw);
      unresolved['dive type'] =
          (unresolved['dive type'] ?? 0) +
          DivingLogReferenceMapper.unresolvedDiveTypeCount(logbook, raw);

      DiveMateDiveFields.applyToDive(map, raw, logbook);
      DivingLogDiveFields.apply(map, raw, logbook);
      dives.add(map);
    }

    if (logbook.discardedDiveCount > 0) {
      warnings.add(discardedNotice(logbook.discardedDiveCount));
    }
    if (sawOtu) {
      warnings.add(
        const ImportWarning(
          severity: ImportWarningSeverity.info,
          code: ImportWarningCode.diagnostic,
          message:
              'Per-sample OTU was present in the file but Submersion has no '
              'field for it, so it was not imported.',
        ),
      );
    }
    for (final name in DivingLogReferenceMapper.buddyNameCollisions(logbook)) {
      warnings.add(
        ImportWarning(
          severity: ImportWarningSeverity.info,
          code: ImportWarningCode.diagnostic,
          message:
              'More than one buddy is named "$name", so they were imported '
              'as a single buddy.',
        ),
      );
    }
    for (final note in logbook.schemaNotes) {
      warnings.add(
        ImportWarning(
          severity: ImportWarningSeverity.info,
          code: ImportWarningCode.diagnostic,
          message: note,
        ),
      );
    }

    // Aggregated, like MacDive's: a logbook that lost one site reference has
    // usually lost many, and the summary groups on the code.
    if (divesMissingSite > 0) {
      warnings.add(ImportSiteLocation.sitesUnresolved(divesMissingSite));
    }
    for (final entry in unresolved.entries) {
      if (entry.value == 0) continue;
      warnings.add(
        ImportWarning(
          severity: ImportWarningSeverity.info,
          code: ImportWarningCode.diagnostic,
          // Not "the file does not contain them": the count also covers
          // rows that are present but cannot yield an entity, such as an
          // equipment row with a blank name.
          message:
              '${entry.value} ${entry.key} reference(s) could not be resolved '
              'to importable records and were skipped.',
          count: entry.value,
        ),
      );
    }

    final entities = <ImportEntityType, List<Map<String, dynamic>>>{};
    if (dives.isNotEmpty) entities[ImportEntityType.dives] = dives;
    final allSites = {...sitesByKey, ...referenceSites};
    if (allSites.isNotEmpty) {
      entities[ImportEntityType.sites] = allSites.values.toList();
    }
    final allBuddies = {
      for (final b in buddiesByName.values) b['name'] as String: b,
      ...referenceBuddies,
    };
    if (allBuddies.isNotEmpty) {
      entities[ImportEntityType.buddies] = allBuddies.values.toList();
    }
    if (tagsByName.isNotEmpty) {
      entities[ImportEntityType.tags] = tagsByName.values.toList();
    }
    if (equipment.isNotEmpty) {
      entities[ImportEntityType.equipment] = equipment.values.toList();
    }
    final equipmentSets = DivingLogEquipmentMapper.sets(logbook);
    if (equipmentSets.isNotEmpty) {
      entities[ImportEntityType.equipmentSets] = equipmentSets;
    }
    final serviceRecords = DivingLogEquipmentMapper.serviceRecords(logbook);
    if (serviceRecords.isNotEmpty) {
      entities[ImportEntityType.serviceRecords] = serviceRecords;
    }
    if (trips.isNotEmpty) {
      entities[ImportEntityType.trips] = trips.values.toList();
    }
    if (diveCenters.isNotEmpty) {
      // Folded shops share one entity (#5943); a Map compares by identity,
      // so the set keeps each center once.
      entities[ImportEntityType.diveCenters] = diveCenters.values
          .toSet()
          .toList();
    }
    if (referenceDiveTypes.isNotEmpty) {
      entities[ImportEntityType.diveTypes] = referenceDiveTypes.values.toList();
    }
    if (certifications.isNotEmpty) {
      entities[ImportEntityType.certifications] = certifications.values
          .toList();
    }
    // Pictures DiveMate attached to sites and gear ride with the dive
    // photos, so the same Photos step finds them (#5944).
    media.addAll(
      DiveMatePayloadExtras.ownerMedia(
        logbook,
        siteKeys: allSites.keys.toSet(),
        equipmentKeys: equipment.keys.toSet(),
      ),
    );
    if (media.isNotEmpty) entities[ImportEntityType.media] = media;

    final diverProfile = DiveMatePayloadExtras.diverProfile(logbook);
    return ImportPayload(
      entities: entities,
      warnings: warnings,
      metadata: {
        'source': logbook.isDiveMate ? 'divemate_ddb' : 'divinglog_sqlite',
        ImportPayload.diverProfileKey: ?diverProfile,
      },
    );
  }

  /// `Divedate` is `YYYY-MM-DD` and `Entrytime` is `HH:MM`. Dive times are
  /// wall clocks stored UTC-flagged, per the house convention.
  static DateTime? _startTime(DivingLogRawDive raw) {
    final date = raw.diveDate;
    if (date == null) return null;
    final dateDigits = date.replaceAll(RegExp(r'[^0-9]'), '');
    if (dateDigits.length < 8) return null;
    final year = int.tryParse(dateDigits.substring(0, 4));
    final month = int.tryParse(dateDigits.substring(4, 6));
    final day = int.tryParse(dateDigits.substring(6, 8));
    if (year == null || month == null || day == null) return null;

    var hour = 0;
    var minute = 0;
    final time = raw.entryTime;
    if (time != null) {
      final timeDigits = time.replaceAll(RegExp(r'[^0-9]'), '');
      if (timeDigits.length >= 4) {
        hour = int.tryParse(timeDigits.substring(0, 2)) ?? 0;
        minute = int.tryParse(timeDigits.substring(2, 4)) ?? 0;
      }
    }
    // DateTime.utc normalises rather than rejects: 30 February becomes 1
    // March and hour 25 becomes the next day. Round-tripping the components
    // is what turns a malformed row into a skipped dive instead of one
    // filed under a date the logbook never recorded.
    final parsed = DateTime.utc(year, month, day, hour, minute);
    if (parsed.year != year ||
        parsed.month != month ||
        parsed.day != day ||
        parsed.hour != hour ||
        parsed.minute != minute) {
      return null;
    }
    return parsed;
  }

  /// Keyed on the whole country/city/place triple so 500 dives at a handful
  /// of places collapse to a handful of sites.
  static String? _siteKey(DivingLogRawDive raw) {
    final parts = [
      raw.country,
      raw.city,
      raw.place,
    ].whereType<String>().toList();
    if (parts.isEmpty) return null;
    return 'divinglog_site_${parts.join('|').toLowerCase()}';
  }

  /// Registers each of [names] in [registry] (keyed on lowercase) and
  /// returns the canonical `uddfId` of each, so refs and entities always
  /// agree regardless of how a given row spelled the name.
  static List<String> _refs(
    List<String> names,
    Map<String, Map<String, dynamic>> registry,
  ) => [
    for (final name in names)
      registry.putIfAbsent(
            name.toLowerCase(),
            () => <String, dynamic>{'name': name, 'uddfId': name},
          )['uddfId']
          as String,
  ];

  /// Diving Log stores several buddies in one free-text column. DiveMate
  /// writes the buddies picked for a dive into it joined with " + ", and
  /// now and then one per line (#5942).
  static List<String> _names(String? raw) {
    if (raw == null) return const [];
    return [
      for (final part in raw.split(_nameSeparators))
        if (part.trim().isNotEmpty) part.trim(),
    ];
  }

  static final _nameSeparators = RegExp(r'[,;/+\r\n]');

  static final _suitTypes = {
    EquipmentType.wetsuit.name,
    EquipmentType.drysuit.name,
  };

  /// The tag a dive DiveMate marked as a decompression dive gets (#5944).
  static const _decoTag = 'Deco';

  /// The notice for [count] dives DiveMate marked discarded, shared with the
  /// parser, which reports it when those were the only dives in the file.
  static ImportWarning discardedNotice(int count) => ImportWarning(
    severity: ImportWarningSeverity.info,
    code: ImportWarningCode.diagnostic,
    message: '$count dive(s) marked as discarded in DiveMate were left out.',
    count: count,
  );

  /// The free-text `Buddy` names on a dive that also links buddies by id,
  /// minus any that name a linked buddy.
  ///
  /// DiveMate keeps people the diver never saved as a buddy record, often a
  /// first name met once at a dive center, in the text column beside the
  /// linked ones (#3110). Ids still win for anyone they cover: a name equal
  /// to a linked buddy's full or first name is that buddy, so it is not
  /// imported a second time under another spelling.
  static List<String> _unlinkedNames(
    DivingLogLogbook book,
    DivingLogRawDive dive,
    List<String> linkedNames,
  ) {
    final known = <String>{
      for (final name in linkedNames) name.toLowerCase(),
      for (final id in dive.buddyIds)
        if (book.buddiesById[id]?.firstName?.trim() case final String first
            when first.isNotEmpty)
          first.toLowerCase(),
    };
    return [
      for (final name in _names(dive.buddy))
        if (!known.contains(name.toLowerCase())) name,
    ];
  }

  /// 1 good, 2 medium, 3 bad. 0 and null mean unset.
  static String? _visibility(int? code) => switch (code) {
    1 => 'good',
    2 => 'moderate',
    3 => 'poor',
    _ => null,
  };

  /// True when the sample carries a real multi-cell array, meaning a cell
  /// beyond the first reported a reading.
  static bool _hasCellArray(DivingLogRawSample s) =>
      s.ppO2Cell2 != null || s.ppO2Cell3 != null;

  static List<Map<String, dynamic>> _tanks(List<DivingLogRawTank> tanks) => [
    for (var i = 0; i < tanks.length; i++)
      <String, dynamic>{
        'order': i,
        'uddfTankId': 'divinglog:${tanks[i].tankId}',
        'material': ?_tankMaterial(tanks[i].materialCode),
        'gasMix': GasMix(
          o2: tanks[i].o2Percent ?? 21.0,
          he: tanks[i].hePercent ?? 0.0,
        ),
        if (tanks[i].sizeLiters != null)
          'volume': tanks[i].isDouble
              ? tanks[i].sizeLiters! * 2
              : tanks[i].sizeLiters,
        if (tanks[i].startPressureBar != null)
          'startPressure': tanks[i].startPressureBar,
        if (tanks[i].endPressureBar != null)
          'endPressure': tanks[i].endPressureBar,
        if (tanks[i].workingPressureBar != null)
          'workingPressure': tanks[i].workingPressureBar,
      },
  ];

  static String? _tankMaterial(int? code) => switch (code) {
    1 => 'aluminum',
    2 => 'steel',
    3 => 'carbonFiber',
    _ => null,
  };

  /// A change in the profile's tank id is the only gas-switch signal the
  /// format has; there is no event table. The first sample establishes the
  /// starting cylinder rather than counting as a switch.
  static List<Map<String, dynamic>> _gasSwitches(
    List<DivingLogRawSample> samples,
    List<Map<String, dynamic>> tanks,
  ) {
    if (samples.isEmpty || tanks.isEmpty) return const [];
    final switches = <Map<String, dynamic>>[];
    int? currentTankId;
    for (final s in samples) {
      final tankId = s.tankId;
      if (tankId == null) continue;
      if (currentTankId != null && tankId != currentTankId) {
        final position = DivingLogTankSlots.position(tankId, tanks);
        if (position != null) {
          switches.add(<String, dynamic>{
            'timestamp': s.timeSeconds,
            'tankRef': tanks[position]['uddfTankId'] as String,
          });
        }
      }
      currentTankId = tankId;
    }
    return switches;
  }

  static List<Map<String, dynamic>> _profile(
    List<DivingLogRawSample> samples,
    List<Map<String, dynamic>> tanks,
  ) {
    final owners = DivingLogTankSlots.pressureOwners(samples, tanks);
    return [
      for (var i = 0; i < samples.length; i++)
        _point(samples[i], owners[i], tanks),
    ];
  }

  /// One ascent-rate event per sample the computer flagged (#5942). Per
  /// sample rather than per run of samples, as DiveMate's own UDDF export
  /// writes them.
  ///
  /// The file stores only the flag, and the importer drops an ascent-rate
  /// event that carries no rate, so the rate is derived (see [_ascentRate]).
  static List<Map<String, dynamic>> _ascentWarnings(
    List<DivingLogRawSample> samples,
  ) => [
    for (var i = 0; i < samples.length; i++)
      if (samples[i].ascentWarning)
        <String, dynamic>{
          'eventType': 'ascentRateWarning',
          'timestamp': samples[i].timeSeconds,
          // Without an ascent there is no rate to give, and the importer
          // skips such an event rather than persist a misleading 0 m/min.
          'value': ?_ascentRate(samples, i),
        },
  ];

  /// How far back [_ascentRate] looks for the ascent that set a flag.
  static const _ascentLookbackSeconds = 60;

  /// The shortest stretch [_ascentRate] measures a rate over, the window
  /// the app's own ascent rate is smoothed over.
  static const _ascentSpanSeconds = 15;

  /// The steepest ascent over any stretch of at least a quarter minute in
  /// the minute up to [index], in metres per minute; null when there was
  /// none.
  ///
  /// Computers set the flag a little after the fast stretch, by which time
  /// the diver may have levelled off or dropped back, so the rate into the
  /// flagged sample alone would often be small or negative. A rate between
  /// two neighbouring samples is not used either: on a one-second profile a
  /// wave surge of a few decimetres reads as tens of metres per minute.
  /// Each stretch ends at a sample and starts at the latest one at least
  /// [_ascentSpanSeconds] before it. When the minute holds less data than
  /// that, the stretch is all of it.
  ///
  /// Both ends lie inside the minute: the profile decoder drops unreadable
  /// samples and keeps the others' timestamps, so a stretch reaching back
  /// past it can span minutes and was not measured inside the window.
  static double? _ascentRate(List<DivingLogRawSample> samples, int index) {
    final windowStart = samples[index].timeSeconds - _ascentLookbackSeconds;
    var first = index;
    while (first > 0 && samples[first - 1].timeSeconds >= windowStart) {
      first--;
    }
    double rateBetween(int from, int to) =>
        (samples[from].depthMeters - samples[to].depthMeters) *
        60 /
        (samples[to].timeSeconds - samples[from].timeSeconds);

    double? steepest;
    var from = first;
    for (var to = first + 1; to <= index; to++) {
      final latestStart = samples[to].timeSeconds - _ascentSpanSeconds;
      if (samples[first].timeSeconds > latestStart) continue;
      while (from + 1 < to && samples[from + 1].timeSeconds <= latestStart) {
        from++;
      }
      final rate = rateBetween(from, to);
      if (steepest == null || rate > steepest) steepest = rate;
    }
    if (steepest == null &&
        samples[index].timeSeconds > samples[first].timeSeconds) {
      steepest = rateBetween(first, index);
    }
    return steepest != null && steepest > 0 ? steepest : null;
  }

  static Map<String, dynamic> _point(
    DivingLogRawSample s,
    int pressureOwner,
    List<Map<String, dynamic>> tanks,
  ) => <String, dynamic>{
    'timestamp': s.timeSeconds,
    'depth': s.depthMeters,
    if (s.temperatureCelsius != null) 'temperature': s.temperatureCelsius,
    if (s.heartRate != null) 'heartRate': s.heartRate,
    if (s.cns != null) 'cns': s.cns,
    if (s.ndlSeconds != null) 'ndl': s.ndlSeconds,
    if (s.ttsSeconds != null) 'tts': s.ttsSeconds,
    if (s.rbtSeconds != null) 'rbt': s.rbtSeconds,
    if (s.stopDepthMeters != null) 'ceiling': s.stopDepthMeters,
    if (s.setpoint != null) 'setpoint': s.setpoint,
    // Only a rebreather has several cells. When just the first slot is
    // filled the value is the computer's single calculated ppO2 (0.23
    // bar on air at the surface in the reference logbook), and writing
    // it to o2Sensor1 would claim an open-circuit dive had an O2 cell.
    if (_hasCellArray(s)) ...{
      if (s.ppO2Cell1 != null) 'o2Sensor1': s.ppO2Cell1,
      if (s.ppO2Cell2 != null) 'o2Sensor2': s.ppO2Cell2,
      if (s.ppO2Cell3 != null) 'o2Sensor3': s.ppO2Cell3,
    } else if (s.ppO2Cell1 != null)
      'ppO2': s.ppO2Cell1,
    if (s.inDeco) 'decoType': 2,
    // Explicitly typed: the importer casts this with
    // `as List<Map<String, dynamic>>?`, and an inferred
    // `List<Map<String, Object>>` only survives that cast by
    // covariance. Spelling it out removes the dependence.
    // tankIndex is read as a position in the tanks list, not as the
    // source's tank id. The Profile2 reading's cylinder comes from
    // DivingLogTankSlots.pressureOwners, not from the gas in use.
    if (_pressures(s, pressureOwner, tanks) case final pressures
        when pressures.isNotEmpty)
      'allTankPressures': pressures,
  };

  /// Every cylinder pressure [s] records, at most one per cylinder.
  ///
  /// The `Profile3` transmitters come first, tank 1 and tank 2 in cylinder
  /// order, since each names its own cylinder. `Profile2` holds one reading,
  /// on the cylinder [pressureOwner] names (which is not always the gas in
  /// use), and is added when no transmitter already covered that cylinder,
  /// which is all a file without transmitters has. A second transmitter on
  /// a single-cylinder dive has no cylinder to land on and is dropped.
  static List<Map<String, dynamic>> _pressures(
    DivingLogRawSample s,
    int pressureOwner,
    List<Map<String, dynamic>> tanks,
  ) {
    final readings = <(double?, int)>[
      (s.tank1PressureBar, 0),
      if (tanks.length > 1) (s.tank2PressureBar, 1),
      (s.pressureBar, pressureOwner),
    ];
    final out = <Map<String, dynamic>>[];
    for (final (pressure, tankIndex) in readings) {
      if (pressure == null) continue;
      if (out.any((p) => p['tankIndex'] == tankIndex)) continue;
      out.add({'pressure': pressure, 'tankIndex': tankIndex});
    }
    return out;
  }
}
