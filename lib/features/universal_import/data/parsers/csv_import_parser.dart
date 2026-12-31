import 'dart:typed_data';

import 'package:submersion/features/universal_import/data/csv/models/detection_result.dart';
import 'package:submersion/features/universal_import/data/csv/models/import_configuration.dart';
import 'package:submersion/features/universal_import/data/csv/models/parsed_csv.dart';
import 'package:submersion/features/universal_import/data/csv/pipeline/csv_parser.dart';
import 'package:submersion/features/universal_import/data/csv/pipeline/csv_pipeline.dart';
import 'package:submersion/features/universal_import/data/models/field_mapping.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_options.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/parsers/import_parser.dart';

/// Parser for CSV dive log files from any source application.
///
/// Thin adapter that delegates to [CsvPipeline] for all parsing logic while
/// maintaining the [ImportParser] interface expected by the universal import
/// wizard.
///
/// Flow:
/// 1. Parse raw CSV bytes via the pipeline's Parse stage.
/// 2. Detect the source app via the pipeline's Detect stage.
/// 3. Build an [ImportConfiguration] from the detected preset, a custom
///    mapping, or auto-mapped keyword matching.
/// 4. Execute the pipeline (Transform + Correlate) to produce the final
///    [ImportPayload].
class CsvImportParser implements ImportParser {
  final CsvPipeline _pipeline;

  /// Optional user-customized field mapping. If null, auto-detection is used.
  final FieldMapping? customMapping;

  CsvImportParser({this.customMapping, CsvPipeline? pipeline})
    : _pipeline = pipeline ?? CsvPipeline();

  @override
  List<ImportFormat> get supportedFormats => [ImportFormat.csv];

  @override
  Future<ImportPayload> parse(
    Uint8List fileBytes, {
    ImportOptions? options,
    FieldMapping? customMappingOverride,
    Uint8List? profileFileBytes,
    TimeInterpretation timeInterpretation = TimeInterpretation.localWallClock,
    Duration? specificUtcOffset,
  }) async {
    // Stage 1: Parse.
    final ParsedCsv parsedCsv;
    try {
      parsedCsv = _pipeline.parse(fileBytes);
    } on CsvParseException catch (e) {
      return ImportPayload(
        entities: const {},
        warnings: [
          ImportWarning(
            severity: ImportWarningSeverity.error,
            message: e.message,
          ),
        ],
      );
    }

    // Stage 2: Detect.
    final detection = _pipeline.detect(parsedCsv);

    // Resolve which mapping to use: explicit override > constructor
    // customMapping > detected preset > auto-mapped from headers.
    final resolvedMapping = customMappingOverride ?? customMapping;

    // Stage 3: Build ImportConfiguration.
    final (config, mappingWarnings) = _buildConfiguration(
      parsedCsv: parsedCsv,
      detection: detection,
      resolvedMapping: resolvedMapping,
      options: options,
      timeInterpretation: timeInterpretation,
      specificUtcOffset: specificUtcOffset,
    );

    // Parse optional profile CSV if provided.
    ParsedCsv? profileCsv;
    if (profileFileBytes != null) {
      try {
        profileCsv = _pipeline.parse(profileFileBytes);
      } on CsvParseException {
        // Profile parse failure is non-fatal; proceed without profile data.
      }
    }

    // Stages 4-5: Transform + Correlate.
    final payload = _pipeline.execute(
      primaryCsv: parsedCsv,
      profileCsv: profileCsv,
      config: config,
    );
    if (mappingWarnings.isEmpty) return payload;
    return ImportPayload(
      entities: payload.entities,
      warnings: [...mappingWarnings, ...payload.warnings],
      metadata: payload.metadata,
    );
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// Entity types imported when neither a preset nor the mapping asks for more.
  static const _defaultEntityTypes = {
    ImportEntityType.dives,
    ImportEntityType.sites,
  };

  /// Target fields whose values only become linked records when the
  /// correlator extracts the matching entity type. Without it a mapped site
  /// column is dropped, a mapped buddy column stays free text (#1830), a
  /// mapped tags column is dropped, and a dive type the mapper did not
  /// recognise becomes a junction row pointing at no dive type (#2203).
  /// 'site' is the legacy alias the correlator normalizes to 'siteName'.
  /// 'gps' names a site on its own when the file has no site name column, so
  /// it needs sites too; the dive keeps the pair either way (#2212).
  /// MySSI's combined people column holds buddies and a dive centre (#3629).
  static const _entityTypesForTargetField = {
    'siteName': {ImportEntityType.sites},
    'site': {ImportEntityType.sites},
    'gps': {ImportEntityType.sites},
    'buddy': {ImportEntityType.buddies},
    'instructor': {ImportEntityType.buddies},
    'diveCenter': {ImportEntityType.diveCenters},
    'buddyInstructorCenter': {
      ImportEntityType.buddies,
      ImportEntityType.diveCenters,
    },
    'tags': {ImportEntityType.tags},
    'diveType': {ImportEntityType.diveTypes},
  };

  /// [entityTypes] plus every type a column in [mappings] needs, so a
  /// preset's or saved mapping's entity set cannot drift from its columns.
  static Set<ImportEntityType> _withMappedEntityTypes(
    Set<ImportEntityType> entityTypes,
    Iterable<FieldMapping> mappings,
  ) => {
    ...entityTypes,
    for (final mapping in mappings)
      for (final column in mapping.columns)
        ...?_entityTypesForTargetField[column.targetField],
  };

  /// Build an [ImportConfiguration] from the resolved mapping source, with
  /// any warnings the mapping itself raised.
  ///
  /// Priority order:
  /// 1. Explicit custom mapping (user-provided).
  /// 2. Detected preset from pipeline Detect stage.
  /// 3. Auto-mapped from CSV headers using keyword matching.
  ///
  /// In every case the entity types are widened by [_withMappedEntityTypes].
  (ImportConfiguration, List<ImportWarning>) _buildConfiguration({
    required ParsedCsv parsedCsv,
    required DetectionResult detection,
    required FieldMapping? resolvedMapping,
    required ImportOptions? options,
    required TimeInterpretation timeInterpretation,
    required Duration? specificUtcOffset,
  }) {
    // Case 1: User provided a custom mapping.
    // Preserve entity types from the detected preset so buddies, tags, etc.
    // are still extracted even when the user customizes column mappings.
    if (resolvedMapping != null) {
      final config = ImportConfiguration(
        mappings: {'primary': resolvedMapping},
        entityTypesToImport: _withMappedEntityTypes(
          detection.matchedPreset?.supportedEntities ?? _defaultEntityTypes,
          [resolvedMapping],
        ),
        timeInterpretation: timeInterpretation,
        specificUtcOffset: specificUtcOffset,
        sourceApp: options?.sourceApp,
      );
      return (config, const []);
    }

    // Case 2: Pipeline detected a known preset.
    if (detection.isDetected && detection.matchedPreset != null) {
      final preset = detection.matchedPreset!;
      final config = ImportConfiguration(
        mappings: preset.mappings,
        entityTypesToImport: _withMappedEntityTypes(
          preset.supportedEntities,
          preset.mappings.values,
        ),
        sourceApp: preset.sourceApp ?? options?.sourceApp,
        preset: preset,
        timeInterpretation: timeInterpretation,
        specificUtcOffset: specificUtcOffset,
      );
      return (config, const []);
    }

    // Case 3: No preset detected. Auto-map from headers using keywords.
    final (autoMapping, warnings) = _autoMapFromHeaders(parsedCsv.headers);
    final config = ImportConfiguration(
      mappings: {'primary': autoMapping},
      entityTypesToImport: _withMappedEntityTypes(_defaultEntityTypes, [
        autoMapping,
      ]),
      timeInterpretation: timeInterpretation,
      specificUtcOffset: specificUtcOffset,
      sourceApp: options?.sourceApp,
    );
    return (config, warnings);
  }

  /// Build a [FieldMapping] from CSV headers using keyword matching.
  ///
  /// Scans each header for known patterns and maps it to the corresponding
  /// Submersion target field. The first column to claim a field keeps it: a
  /// later column matching the same field would overwrite it row by row
  /// (#1814), so it is left unmapped and reported in the returned warnings.
  (FieldMapping, List<ImportWarning>) _autoMapFromHeaders(
    List<String> headers,
  ) {
    final columns = <ColumnMapping>[];
    final warnings = <ImportWarning>[];
    final columnByTarget = <String, String>{};
    for (final header in headers) {
      final target = _guessTargetField(header.toLowerCase().trim());
      if (target == null) continue;

      final claimedBy = columnByTarget[target];
      if (claimedBy != null) {
        warnings.add(
          ImportWarning(
            severity: ImportWarningSeverity.warning,
            code: ImportWarningCode.columnsNotImported,
            message:
                'Column "$header" was not imported: column "$claimedBy" '
                'already fills $target',
            field: target,
            names: [header],
          ),
        );
        continue;
      }
      columnByTarget[target] = header;
      columns.add(ColumnMapping(sourceColumn: header, targetField: target));
    }
    final mapping = FieldMapping(
      name: 'Auto-detected',
      sourceApp: SourceApp.generic,
      columns: columns,
    );
    return (mapping, warnings);
  }

  /// Match a lowercase header to a target field using keyword patterns.
  String? _guessTargetField(String header) {
    // Dive name. Exact headers only: a bare "name" could be a site or buddy.
    if (header == 'dive name' || header == 'title') return 'name';
    // Dive number.
    if (header.contains('dive') &&
        (header.contains('number') || header.contains('no'))) {
      return 'diveNumber';
    }
    // Combined dateTime.
    if (header.contains('date') && header.contains('time')) return 'dateTime';
    // Date (not containing 'time').
    if (_isDateOnly(header)) return 'date';
    // Time (not containing 'date', not duration/bottom/surface/run).
    if (_isTimeOnly(header)) return 'time';
    // Depth fields.
    if (header.contains('max') && header.contains('depth')) return 'maxDepth';
    if (header.contains('avg') && header.contains('depth')) return 'avgDepth';
    // Runtime (total dive time), kept apart from the bottom time.
    if (_isRuntime(header)) return 'runtime';
    // Duration.
    if (_isDuration(header)) return 'duration';
    // Temperature.
    if (header.contains('water') && header.contains('temp')) return 'waterTemp';
    if (header.contains('air') && header.contains('temp')) return 'airTemp';
    // Site/location.
    if (header.contains('site') || header.contains('location')) {
      return 'siteName';
    }
    // People.
    if (header.contains('buddy')) return 'buddy';
    if (header.contains('dive') && header.contains('master')) {
      return 'diveMaster';
    }
    if (header == 'divemaster') return 'diveMaster';
    // Visibility, ahead of rating so "Visibility Rating" cannot claim the
    // rating field from a later "Rating" column. A distance in metres is the
    // measured value; any other visibility header is the bucket label.
    // A range end (issue #3226) must not be auto-mapped onto the
    // measurement, and is taken only in metres: the value is stored as is,
    // so a range in feet stays unmapped rather than landing 3.28x too large.
    final isRangeMin = header.contains('visibility') && header.contains('min');
    final isRangeMax = header.contains('visibility') && header.contains('max');
    if (isRangeMin || isRangeMax) {
      if (!_metresUnit.hasMatch(header)) return null;
      return isRangeMin ? 'visibilityMinMeters' : 'visibilityMaxMeters';
    }
    if (header.contains('visibility')) {
      return _metresUnit.hasMatch(header) ? 'visibilityMeters' : 'visibility';
    }
    // Swell (issue #5197): a height, or a band pick's two ends, taken only
    // in metres for the same reason as a visibility range.
    if (header.contains('swell')) {
      if (!_metresUnit.hasMatch(header)) return null;
      if (header.contains('min')) return 'swellMinMeters';
      if (header.contains('max')) return 'swellMaxMeters';
      return 'swellHeight';
    }
    // Rating.
    if (header.contains('rating')) return 'rating';
    // Notes.
    if (header.contains('note')) return 'notes';
    // Pressure.
    if (header.contains('start') && header.contains('pressure')) {
      return 'startPressure';
    }
    if (header.contains('end') && header.contains('pressure')) {
      return 'endPressure';
    }
    // Tank.
    if (header.contains('tank') && header.contains('volume')) {
      return 'tankVolume';
    }
    // Gas. Helium is matched whole, and a bracket must name a percentage:
    // "weather" holds the letters, and "He Cost" and "He (bar)" are no gas
    // fraction.
    if (_heliumHeader.hasMatch(header)) return 'hePercent';
    if (header.contains('o2') || header.contains('oxygen')) return 'o2Percent';
    // Computer info. Serial and firmware first: "Computer Serial" is not a
    // model, and a model registers a dive computer on import.
    if (header.contains('serial')) return 'diveComputerSerial';
    if (header.contains('firmware')) return 'diveComputerFirmware';
    if (header.contains('computer')) return 'diveComputerModel';
    // Gear.
    if (header.contains('suit')) return 'suit';
    if (header.contains('weight')) return 'weight';
    // Tags.
    if (header.contains('tag')) return 'tags';
    // GPS.
    if (header.contains('gps')) return 'gps';
    // Weather.
    if (header.contains('wind') && header.contains('speed')) {
      // Stored in m/s, and no header unit converts to it, so a speed in any
      // other unit would be saved wrong. Leave it for the diver to map.
      return _namesNonMetricSpeedUnit(header) ? null : 'windSpeed';
    }
    if (header.contains('wind') && header.contains('dir')) {
      return 'windDirection';
    }
    if (header.contains('cloud')) return 'cloudCover';
    if (header.contains('precip')) return 'precipitation';
    if (header.contains('humid')) return 'humidity';
    if (header.contains('weather') && header.contains('desc')) {
      return 'weatherDescription';
    }
    return null;
  }

  bool _isDateOnly(String h) =>
      h == 'date' || (h.contains('date') && !h.contains('time'));

  bool _isTimeOnly(String h) =>
      h == 'time' ||
      (h.contains('time') &&
          !h.contains('date') &&
          !h.contains('bottom') &&
          !h.contains('duration') &&
          !h.contains('surface') &&
          !h.contains('run'));

  bool _isRuntime(String h) => h.contains('runtime') || h.contains('run time');

  static final _nonMetricSpeedUnit = RegExp(r'km|kph|kt|knot|mph');

  static final _metresUnit = RegExp(r'\(m\)|\[m\]|\bmet(er|re)s?\b');

  static final _heliumHeader = RegExp(r'^(he|helium)\s*(%|percent|$|[(\[].*%)');

  bool _namesNonMetricSpeedUnit(String h) => _nonMetricSpeedUnit.hasMatch(h);

  bool _isDuration(String h) =>
      (h.contains('bottom') && h.contains('time')) || h.contains('duration');
}
