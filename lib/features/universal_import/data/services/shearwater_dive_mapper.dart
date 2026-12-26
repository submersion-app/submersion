import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/surface_pressure_limits.dart';
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/models/undecoded_dive_log.dart';
import 'package:submersion/features/universal_import/data/services/dive_computer_descriptor_index.dart';
import 'package:submersion/features/universal_import/data/services/import_site_location.dart';
import 'package:submersion/features/universal_import/data/services/parsed_dive_profile_mapper.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_db_reader.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_filename_parser.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_gf99_aligner.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_supply_gases.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_transmitter_serials.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_unlisted_tanks.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_value_mapper.dart';

/// Converts [ShearwaterRawDive] objects into `Map<String, dynamic>` entity maps
/// matching the field conventions used by the existing import system
/// ([UddfEntityImporter] / [IncomingDiveData.fromImportMap]).
class ShearwaterDiveMapper {
  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Produces a dive entity map from metadata only (no profile data).
  ///
  /// This is the fallback when FFI parsing fails or binary log data is absent.
  static Map<String, dynamic> mapDiveMetadata(ShearwaterRawDive rawDive) =>
      _withNamedSupplyGases(_exportedDive(rawDive));

  /// Produces a dive entity map on a device with no decoder: the metadata,
  /// and the raw log under [UndecodedDiveLog.mapKey] for a device that has
  /// one (issue #4165).
  ///
  /// A log from a computer the app does not know keeps nothing, because
  /// nothing could decode it, and is added to [warnings] as [mapDive] does.
  /// So does one that is cut short: it would decode to part of the dive.
  static Map<String, dynamic> mapUndecodedDive(
    ShearwaterRawDive rawDive, {
    List<ImportWarning>? warnings,
  }) {
    final metadata = mapDiveMetadata(rawDive);
    final log = rawDive.decompressedLogData;
    if (log == null || log.isEmpty) return metadata;
    if (rawDive.logCutShort) {
      warnings?.add(_damagedLog);
      return metadata;
    }

    final name = _decoderName(rawDive);
    final computer = name == null
        ? null
        : DiveComputerDescriptorIndex.bundled
              .resolve('${name.$1} ${name.$2}')
              .firstOrNull;
    if (computer == null) {
      warnings?.add(_unknownComputer);
      return metadata;
    }
    return {
      ...metadata,
      UndecodedDiveLog.mapKey: UndecodedDiveLog(computer: computer, bytes: log),
    };
  }

  /// The vendor and product libdivecomputer knows [rawDive]'s computer by, or
  /// null when its file name names none the app knows.
  static (String, String)? _decoderName(ShearwaterRawDive rawDive) {
    final fileName = rawDive.fileName;
    if (fileName == null) return null;
    final model = ShearwaterFilenameParser.parse(fileName).model;
    return model == null ? null : ShearwaterFilenameParser.vendorProduct(model);
  }

  /// The manufacturer, as libdivecomputer names it.
  static const _vendor = 'Shearwater';

  static const _unknownComputer = ImportWarning(
    severity: ImportWarningSeverity.warning,
    code: ImportWarningCode.profileUnreadable,
    message: 'Could not determine dive computer model for profile parsing',
    entityType: ImportEntityType.dives,
  );

  static const _damagedLog = ImportWarning(
    severity: ImportWarningSeverity.warning,
    code: ImportWarningCode.profileUnreadable,
    message: 'The dive computer log is damaged: it ends before the dive does',
    entityType: ImportEntityType.dives,
  );

  /// [dive] with a rebreather's oxygen and diluent cylinders read by their
  /// transmitter names, for a dive no raw log speaks for: every row of the
  /// export carries the first gas profile (#5933). With a raw log,
  /// [mergeWithParsedDive] decides instead, from the dive mode it reports.
  static Map<String, dynamic> _withNamedSupplyGases(
    Map<String, dynamic> dive,
  ) => {
    ...dive,
    'tanks': withSupplyGases(
      dive['tanks'] as List<Map<String, dynamic>>,
      onTheLoop: _onTheLoop(dive['diveMode'] as DiveMode?),
    ),
  };

  /// The dive as the export records it, tanks as listed.
  static Map<String, dynamic> _exportedDive(ShearwaterRawDive rawDive) {
    final isImperial = _isImperial(rawDive);
    final filenameInfo = rawDive.fileName != null
        ? ShearwaterFilenameParser.parse(rawDive.fileName!)
        : const ShearwaterFilenameInfo();

    final tanks = mapTanks(rawDive);
    final surfacePressure = _extractSurfacePressure(rawDive);
    final siteKey = siteKeyFor(rawDive);
    final entryFix = _gnssFix(rawDive.gnssEntryLocation);
    final exitFix = _gnssFix(rawDive.gnssExitLocation);
    final computerTissue = _computerTissue(rawDive);

    return {
      'importSource': 'shearwater_cloud',
      'importId': rawDive.diveId,
      'dateTime': _parseDateTime(rawDive.diveDate),
      'maxDepth': isImperial && rawDive.depth != null
          ? ShearwaterValueMapper.feetToMeters(rawDive.depth!)
          : rawDive.depth,
      'avgDepth': isImperial && rawDive.averageDepth != null
          ? ShearwaterValueMapper.feetToMeters(rawDive.averageDepth!)
          : rawDive.averageDepth,
      'runtime': rawDive.diveLengthTime != null
          ? Duration(seconds: rawDive.diveLengthTime!)
          : null,
      'diveNumber': _parseInt(rawDive.diveNumber),
      if (rawDive.buddy != null) 'buddyRefs': [rawDive.buddy!],
      'notes': _buildNotes(rawDive),
      'siteName': ?siteKey,
      if (siteKey != null)
        'site': <String, dynamic>{'uddfId': siteKey, 'name': siteKey},
      // The Swift's own fixes, kept on the dive whether or not they also
      // named a site, so a logbook never loses where the dive happened
      // (#2232). `UddfEntityImporter` reads these into `Dive.entryLocation`.
      if (entryFix != null) 'latitude': entryFix.latitude,
      if (entryFix != null) 'longitude': entryFix.longitude,
      if (exitFix != null) 'exitLatitude': exitFix.latitude,
      if (exitFix != null) 'exitLongitude': exitFix.longitude,
      'diveComputerModel': filenameInfo.model,
      // The manufacturer and an uppercase serial let the registry match this
      // computer to the one a BLE download registered (issue #3106).
      'diveComputerManufacturer': filenameInfo.model == null
          ? null
          : ShearwaterFilenameParser.vendorProduct(filenameInfo.model!)?.$1,
      'diveComputerSerial': filenameInfo.serial?.toUpperCase(),
      'waterType': ShearwaterValueMapper.mapWaterType(rawDive.environment),
      'visibility': ShearwaterValueMapper.mapVisibility(
        rawDive.visibility,
        isImperial: isImperial,
      ),
      'cloudCover': ShearwaterValueMapper.mapCloudCover(rawDive.weather),
      'currentStrength': ShearwaterValueMapper.mapCurrentStrength(
        rawDive.conditions,
      ),
      'airTemp': _convertTemperature(rawDive.airTemperature, isImperial),
      'weightAmount': _convertWeight(rawDive.weight, isImperial),
      'surfacePressure': surfacePressure,
      'diveMode': _mapDiveMode(rawDive.apparatus),
      'tanks': tanks,
      'profile': const <Map<String, dynamic>>[],
      // From dive_logs; libdivecomputer's values replace these when the
      // profile parses (mergeWithParsedDive).
      'gradientFactorLow': ?rawDive.gfMin,
      'gradientFactorHigh': ?rawDive.gfMax,
      // Also from dive_logs. The deco model gives way to libdivecomputer's
      // the same way; the CNS has no other source.
      'decoAlgorithm': ?rawDive.decoModel,
      'cnsStart': ?rawDive.startCNS,
      'cnsEnd': ?rawDive.endCNS,
      'computerTissue': ?computerTissue,
    };
  }

  /// Attempts FFI parsing for profile data, falls back to metadata-only.
  ///
  /// If [rawDive.decompressedLogData] is available, tries to call
  /// [DiveComputerHostApi().parseRawDiveData()] to get rich profile data.
  ///
  /// Platform-level errors ([MissingPluginException], [PlatformException]
  /// with code `UNSUPPORTED`) are rethrown so the caller can detect that
  /// FFI is unavailable and skip it for remaining dives. Data-level errors
  /// (corrupt dive data) are caught and added to [warnings].
  static Future<Map<String, dynamic>> mapDive(
    ShearwaterRawDive rawDive, {
    List<ImportWarning>? warnings,
  }) async {
    final baseMap = _exportedDive(rawDive);
    // Every way out without a parsed raw log is the metadata-only dive.
    final metadataOnly = _withNamedSupplyGases(baseMap);

    final logData = rawDive.decompressedLogData;
    if (logData == null || logData.isEmpty) {
      return metadataOnly;
    }

    final vendorProduct = _decoderName(rawDive);
    if (vendorProduct == null) {
      warnings?.add(_unknownComputer);
      return metadataOnly;
    }

    try {
      final parsed = await _parseWithFfi(
        vendor: vendorProduct.$1,
        product: vendorProduct.$2,
        data: logData,
      );
      return mergeWithParsedDive(
        baseMap,
        parsed,
        gf99Samples: rawDive.gf99Samples,
      );
    } on MissingPluginException {
      rethrow;
    } on PlatformException catch (e) {
      if (e.code == 'UNSUPPORTED' || e.code == 'channel-error') rethrow;
      warnings?.add(
        ImportWarning(
          severity: ImportWarningSeverity.warning,
          code: ImportWarningCode.profileUnreadable,
          message: 'Profile parsing failed for dive ${rawDive.diveId}: $e',
          entityType: ImportEntityType.dives,
        ),
      );
      return metadataOnly;
    } catch (e) {
      warnings?.add(
        ImportWarning(
          severity: ImportWarningSeverity.warning,
          code: ImportWarningCode.profileUnreadable,
          message: 'Profile parsing failed for dive ${rawDive.diveId}: $e',
          entityType: ImportEntityType.dives,
        ),
      );
      return metadataOnly;
    }
  }

  /// Parse [TankProfileData] JSON into tank entity maps.
  ///
  /// A tank is included when its transmitter is on, or when it records a
  /// pressure whatever the transmitter says (issue #6188). The rest are the
  /// computer's unused slots. A tank whose transmitter is not on carries
  /// [transmitterOffKey] and comes after those that are, so it never shifts
  /// the positions the raw log's tanks line up with.
  /// Pressures are converted from PSI to bar (rounded to int).
  static List<Map<String, dynamic>> mapTanks(ShearwaterRawDive rawDive) {
    final tankData =
        rawDive.tankProfileData?['TankData'] as List<dynamic>? ?? [];
    if (tankData.isEmpty) return const [];

    final results = <Map<String, dynamic>>[];
    final switchedOff = <Map<String, dynamic>>[];

    for (final raw in tankData) {
      final tank = raw as Map<String, dynamic>;
      final transmitter = tank['DiveTransmitter'] as Map<String, dynamic>?;

      final start = _parsePsiPressure(tank['StartPressurePSI']);
      final end = _parsePsiPressure(tank['EndPressurePSI']);
      final hasPressure = (start ?? 0) > 0 || (end ?? 0) > 0;
      final isOn = transmitter?['IsOn'] == true;
      if (!isOn && !hasPressure) continue;

      final gasProfile = tank['GasProfile'] as Map<String, dynamic>?;
      final o2 = _toDouble(gasProfile?['O2Percent']) ?? 21.0;
      final he = _toDouble(gasProfile?['HePercent']) ?? 0.0;

      (isOn ? results : switchedOff).add({
        'gasMix': GasMix(o2: o2, he: he),
        'startPressure': start,
        'endPressure': end,
        'name': transmitter?['Name'] as String? ?? '',
        if (!isOn) transmitterOffKey: true,
      });
    }

    return [...results, ...switchedOff];
  }

  /// The identity a dive's site is filed under, or null when the dive says
  /// nothing about where it happened.
  ///
  /// Shearwater Cloud keys a site on its name, so a dive the diver never
  /// named had no identity and used to be dropped along with its GNSS entry
  /// fix (#2210). The fix now supplies the identity, through the shared
  /// coordinate name every importer uses.
  static String? siteKeyFor(ShearwaterRawDive dive) {
    final name = dive.site?.trim();
    if (name != null && name.isNotEmpty) return name;

    final point = _gnssFix(dive.gnssEntryLocation);
    if (point == null) return null;
    return ImportSiteLocation.nameFromCoordinates(
      point.latitude,
      point.longitude,
    );
  }

  /// A GNSS string as a position the contract accepts, or null.
  ///
  /// The string parse alone is not enough: `_parseGnssLocation` returns any
  /// two readable doubles, including `0,0` and an off-globe pair, and the
  /// entity importer stores whatever it is handed.
  static GeoPoint? _gnssFix(String? gnss) {
    final coords = _parseGnssLocation(gnss);
    if (coords == null) return null;
    return ImportSiteLocation.fix(coords.$1, coords.$2);
  }

  /// Deduplicates dive sites by name across a list of raw dives.
  ///
  /// Each unique site name produces one site entity map with `name`,
  /// `uddfId`, and optional location fields. A dive the diver never named
  /// is keyed on its GNSS fix instead of being skipped, so its coordinates
  /// reach the log (#2210).
  static List<Map<String, dynamic>> mapSites(List<ShearwaterRawDive> dives) {
    final siteMap = <String, Map<String, dynamic>>{};

    for (final dive in dives) {
      final name = siteKeyFor(dive);
      if (name == null) continue;

      // Judged by the same contract as the dive's own fix, so a named site
      // never carries the 0,0 sentinel or an off-globe pair the dive drops.
      final fix = _gnssFix(dive.gnssEntryLocation);

      // The first dive at a site may have had no usable fix; a later one
      // that has one fills it in rather than leaving the site unplaced.
      final existing = siteMap[name];
      if (existing != null) {
        if (fix != null && !existing.containsKey('latitude')) {
          siteMap[name] = {
            ...existing,
            'latitude': fix.latitude,
            'longitude': fix.longitude,
          };
        }
        continue;
      }

      siteMap.putIfAbsent(name, () {
        final site = <String, dynamic>{'name': name, 'uddfId': name};

        if (dive.location != null) {
          site['notes'] = dive.location;
        }

        if (fix != null) {
          site['latitude'] = fix.latitude;
          site['longitude'] = fix.longitude;
        }

        // A suggestion only (issue #1765): the importer applies it while the
        // site has no types, so it never overrides the diver's own choice.
        final siteType = ShearwaterValueMapper.mapSiteType(dive.environment);
        if (siteType != null) site['suggestedSiteTypeRefs'] = [siteType];

        return site;
      });
    }

    return siteMap.values.toList();
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  static bool _isImperial(ShearwaterRawDive rawDive) {
    final unitSystem = rawDive.footerJson?['UnitSystem'];
    return unitSystem == 1;
  }

  static DateTime? _parseDateTime(String? dateStr) {
    if (dateStr == null) return null;
    final parsed = DateTime.tryParse(dateStr);
    if (parsed == null) return null;
    if (parsed.isUtc) return parsed;
    // Normalize naive/local datetimes to UTC wall-time to match the
    // convention used by other import paths (ValueTransforms.parseDate).
    return DateTime.utc(
      parsed.year,
      parsed.month,
      parsed.day,
      parsed.hour,
      parsed.minute,
      parsed.second,
      parsed.millisecond,
      parsed.microsecond,
    );
  }

  static int? _parseInt(String? value) {
    if (value == null) return null;
    return int.tryParse(value);
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  static double? _convertTemperature(String? value, bool isImperial) {
    if (value == null) return null;
    final numValue = double.tryParse(value);
    if (numValue == null) return null;
    return isImperial
        ? ShearwaterValueMapper.fahrenheitToCelsius(numValue)
        : numValue;
  }

  static double? _convertWeight(String? value, bool isImperial) {
    if (value == null) return null;
    final numValue = double.tryParse(value);
    if (numValue == null) return null;
    return isImperial ? ShearwaterValueMapper.lbsToKg(numValue) : numValue;
  }

  /// Parses a PSI string value and converts to bar.
  ///
  /// Returns null for empty or non-numeric values.
  static double? _parsePsiPressure(dynamic value) {
    if (value == null) return null;
    final str = value.toString();
    if (str.isEmpty) return null;
    final psi = double.tryParse(str);
    if (psi == null) return null;
    return ShearwaterValueMapper.psiToBar(psi);
  }

  static DiveMode _mapDiveMode(String? apparatus) {
    if (apparatus == null) return DiveMode.oc;
    final lower = apparatus.toLowerCase();
    if (lower.contains('closed circuit') || lower == 'ccr') return DiveMode.ccr;
    if (lower.contains('semi-closed') || lower == 'scr') return DiveMode.scr;
    return DiveMode.oc;
  }

  static bool _onTheLoop(DiveMode? mode) =>
      mode == DiveMode.ccr || mode == DiveMode.scr;

  static String _buildNotes(ShearwaterRawDive rawDive) {
    final userNotes = rawDive.notes;
    final extraNotes = ShearwaterValueMapper.buildExtraNotes(
      weather: rawDive.weather,
      conditions: rawDive.conditions,
      dress: rawDive.dress,
      thermalComfort: rawDive.thermalComfort,
      workload: rawDive.workload,
      problems: rawDive.problems,
      malfunctions: rawDive.malfunctions,
      symptoms: rawDive.symptoms,
      gasNotes: rawDive.gasNotes,
      gearNotes: rawDive.gearNotes,
      issueNotes: rawDive.issueNotes,
    );

    if (userNotes != null && extraNotes != null) {
      return '$userNotes\n\n$extraNotes';
    }
    return userNotes ?? extraNotes ?? '';
  }

  /// Extracts surface pressure in bar from the first tank's
  /// SurfacePressureMBar field.
  static double? _extractSurfacePressure(ShearwaterRawDive rawDive) {
    final tankData =
        rawDive.tankProfileData?['TankData'] as List<dynamic>? ?? [];
    if (tankData.isEmpty) return null;

    final firstTank = tankData[0] as Map<String, dynamic>;
    final mbar = _toDouble(firstTank['SurfacePressureMBar']);
    if (mbar == null) return null;
    // Zero, or anything no surface could read, is no reading.
    return plausibleSurfacePressureBar(ShearwaterValueMapper.mbarToBar(mbar));
  }

  /// The tissue state the computer reported, or null when the export carries
  /// none of it: surface GF at the start, GF99 at the end. The CNS and the
  /// deco model beside them are dive keys of their own (issue #2555).
  static ComputerTissueSnapshot? _computerTissue(ShearwaterRawDive rawDive) {
    final surfaceGf = rawDive.startGFS;
    final gf99 = _endGf99(rawDive);
    if (surfaceGf == null && gf99 == null) return null;
    return ComputerTissueSnapshot(
      start: surfaceGf == null
          ? null
          : ComputerTissueState(surfaceGfPercent: surfaceGf),
      end: gf99 == null ? null : ComputerTissueState(gf99Percent: gf99),
    );
  }

  /// GF99 at the end of the dive. Shearwater Cloud writes it in three
  /// places; the one derived from the samples
  /// (`calculated_values_from_samples.EndGF99`) is the most reliable, and
  /// `dive_details.EndGF99` is a 0.0 placeholder in exports that never
  /// computed it, so zero is read as absent throughout.
  static double? _endGf99(ShearwaterRawDive rawDive) {
    final candidates = <double?>[
      _toDouble(rawDive.calculatedValues?['EndGF99']),
      rawDive.endGF99,
      rawDive.gf99Samples.isEmpty
          ? null
          : rawDive.gf99Samples.last.gf99.toDouble(),
    ];
    for (final value in candidates) {
      if (value != null && value > 0) return value;
    }
    return null;
  }

  /// Parses a GNSS location string "lat,lon" into a coordinate pair.
  static (double, double)? _parseGnssLocation(String? gnss) {
    if (gnss == null || gnss.isEmpty) return null;
    final parts = gnss.split(',');
    if (parts.length != 2) return null;
    final lat = double.tryParse(parts[0].trim());
    final lon = double.tryParse(parts[1].trim());
    if (lat == null || lon == null) return null;
    return (lat, lon);
  }

  static Future<pigeon.ParsedDive> _parseWithFfi({
    required String vendor,
    required String product,
    required Uint8List data,
  }) async {
    // Look up the libdivecomputer model number. For now, pass 0 as a
    // placeholder -- the native side resolves by vendor + product name.
    final api = pigeon.DiveComputerHostApi();
    try {
      return await api.parseRawDiveData(vendor, product, 0, data);
    } on UnsupportedError catch (e) {
      // A browser has no decoder to call, and its message codec cannot write
      // the model number either, which fails first and says so this way.
      throw MissingPluginException(e.message);
    }
  }

  /// Merges parsed profile and deco data into the base metadata map.
  ///
  /// [gf99Samples] (from `dive_log_records`) are aligned onto the parsed
  /// samples by nearest time and set as each sample's `'gf99'`.
  @visibleForTesting
  static Map<String, dynamic> mergeWithParsedDive(
    Map<String, dynamic> baseMap,
    pigeon.ParsedDive parsed, {
    List<ShearwaterGf99Sample> gf99Samples = const [],
  }) {
    final merged = Map<String, dynamic>.from(baseMap);

    // Override depth/duration with parsed values (more accurate)
    merged['maxDepth'] = parsed.maxDepthMeters;
    merged['avgDepth'] = parsed.avgDepthMeters;
    merged['runtime'] = Duration(seconds: parsed.durationSeconds);

    // Add deco model info
    if (parsed.decoAlgorithm != null) {
      merged['decoAlgorithm'] = parsed.decoAlgorithm;
    }
    if (parsed.gfLow != null) {
      merged['gradientFactorLow'] = parsed.gfLow;
    }
    if (parsed.gfHigh != null) {
      merged['gradientFactorHigh'] = parsed.gfHigh;
    }

    // The export's own reading wins; the raw log only fills a gap.
    merged['surfacePressure'] ??= plausibleSurfacePressureBar(
      parsed.surfacePressureBar,
    );

    // Override dive mode from parsed data (more accurate than apparatus guess).
    if (parsed.diveMode != null) {
      merged['diveMode'] = switch (parsed.diveMode) {
        'ccr' => DiveMode.ccr,
        'scr' => DiveMode.scr,
        _ => DiveMode.oc,
      };
    }

    // The export names the tanks but not their transmitters; the raw log
    // knows each transmitter's serial (#4388).
    final metaTanks = merged['tanks'] as List<Map<String, dynamic>>?;
    // Paired with the raw log's tanks, a rebreather's oxygen and diluent
    // cylinders take the gas their usage tag gives them, not the first gas
    // profile the export stores on every row (#5933).
    if (metaTanks != null && metaTanks.isNotEmpty) {
      merged['tanks'] = withSupplyGases(
        withTransmitterSerials(metaTanks, parsed.tanks),
        parsed: parsed,
        onTheLoop: _onTheLoop(merged['diveMode'] as DiveMode?),
      );
    }

    // A cylinder the raw log read and the export left out (#6188).
    merged['tanks'] = withUnlistedTanks(
      merged['tanks'] as List<Map<String, dynamic>>? ?? const [],
      parsed,
      vendor: _vendor,
    );

    // Build profile samples with all available sensor data, then add the
    // GF99 the export logs alongside (libdivecomputer does not report it).
    merged['profile'] = ShearwaterGf99Aligner.apply(
      ParsedDiveProfileMapper.samples(parsed),
      gf99Samples,
    );
    // libdivecomputer numbers the tanks that read a pressure, the export
    // lists every switched-on transmitter (#5931).
    final listedTanks = merged['tanks'] as List<Map<String, dynamic>>?;
    if (listedTanks != null && listedTanks.isNotEmpty) {
      merged['profile'] = readingsOnListedTanks(
        merged['profile'] as List<Map<String, dynamic>>,
        listedTanks,
        parsed.tanks,
      );
      // A resync takes the copy an older import left there (#5931).
      merged['tanks'] = withReadingsMovedOff(listedTanks, parsed.tanks);
    }

    // Gas switches live only in the parsed samples, and a deco bottle without
    // a transmitter is missing from the metadata's tank list (#2608).
    final gas = ParsedDiveProfileMapper.gasSwitches(
      parsed,
      (merged['tanks'] as List<Map<String, dynamic>>?) ?? const [],
      profile: merged['profile'] as List<Map<String, dynamic>>,
    );
    if (gas.gasSwitches.isNotEmpty) {
      merged['tanks'] = gas.tanks;
      merged['gasSwitches'] = gas.gasSwitches;
      merged['profile'] = gas.profile;
    }

    // Extract water temperature from profile samples if not already set
    if (merged['waterTemp'] == null) {
      final coldest = ParsedDiveProfileMapper.minSampleTemperature(parsed);
      if (coldest != null) merged['waterTemp'] = coldest;
    }

    return merged;
  }
}
