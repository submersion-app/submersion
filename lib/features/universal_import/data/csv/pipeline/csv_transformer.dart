import 'dart:ui' show PlatformDispatcher;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/csv/dive_csv_columns.dart';
import 'package:submersion/features/dive_log/domain/weather_conditions.dart';
import 'package:submersion/features/universal_import/data/csv/models/import_configuration.dart';
import 'package:submersion/features/universal_import/data/csv/models/parsed_csv.dart';
import 'package:submersion/features/universal_import/data/csv/models/transformed_rows.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/date_order.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/time_resolver.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/unit_detector.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/value_converter.dart';
import 'package:submersion/features/universal_import/data/models/field_mapping.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/dive_type_mapper.dart';

/// Stage 4: Transform raw CSV rows into typed field maps.
///
/// Applies field mappings, time resolution, unit detection, and type coercion
/// to produce [TransformedRows] from [ParsedCsv] data.
class CsvTransformer {
  final TimeResolver _timeResolver;
  final UnitDetector _unitDetector;
  final ValueConverter _valueConverter;
  final ValueTransformService _transformService;
  final DateOrder? _localeDateOrder;

  /// [localeDateOrder] is how an ambiguous slash-date column is read. When
  /// null, it comes from the device locale at the time of each import.
  CsvTransformer({
    TimeResolver? timeResolver,
    UnitDetector? unitDetector,
    ValueConverter? valueConverter,
    ValueTransformService? transformService,
    DateOrder? localeDateOrder,
  }) : _timeResolver = timeResolver ?? const TimeResolver(),
       _unitDetector = unitDetector ?? const UnitDetector(),
       _valueConverter = valueConverter ?? const ValueConverter(),
       _transformService = transformService ?? const ValueTransformService(),
       _localeDateOrder = localeDateOrder;

  /// Transform [csv] rows using the field mapping for [fileRole] from [config].
  ///
  /// Returns [TransformedRows] with typed values and accumulated warnings.
  /// Rows without a valid dateTime are skipped with a warning.
  ///
  /// [fallbackDateOrder], when given, replaces the locale for a date column
  /// whose own rows do not settle the day/month order.
  TransformedRows transform(
    ParsedCsv csv,
    ImportConfiguration config, {
    String fileRole = 'primary',
    DateOrder? fallbackDateOrder,
  }) {
    final warnings = <ImportWarning>[];

    // Step 1: Get the FieldMapping for the given fileRole.
    final mapping = config.mappings[fileRole];
    if (mapping == null) {
      return TransformedRows(
        rows: const [],
        warnings: [
          ImportWarning(
            severity: ImportWarningSeverity.error,
            message: 'No field mapping found for file role "$fileRole"',
          ),
        ],
        fileRole: fileRole,
      );
    }

    // Step 2: Build column index: header name (lowercase) -> column index.
    final columnIndex = <String, int>{};
    for (var i = 0; i < csv.headers.length; i++) {
      columnIndex[csv.headers[i].toLowerCase().trim()] = i;
    }

    // Step 3: Detect units from headers using UnitDetector.
    final headerUnits = <String, ColumnUnitDetection>{};
    for (final header in csv.headers) {
      final detection = _unitDetector.parseHeaderUnit(header);
      if (detection != null) {
        headerUnits[header.toLowerCase().trim()] = detection;
      }
    }

    // Step 3b: Custom field columns name their key in the header
    // ('custom:<key>'), so no static mapping can list them. Read every one
    // the mapping does not claim for another field.
    final customFieldColumns = _customFieldColumns(csv.headers, mapping);

    // Step 4: First pass - map columns to target fields for each row.
    final mappedRows = <Map<String, dynamic>>[];
    for (var rowIdx = 0; rowIdx < csv.rows.length; rowIdx++) {
      final row = csv.rows[rowIdx];
      final mapped = <String, dynamic>{};

      final customFields = _readCustomFields(row, customFieldColumns);
      if (customFields.isNotEmpty) mapped['customFields'] = customFields;

      // The diver's own spelling of the dive type cell, kept so a promoted
      // custom type is named "Cenote Dive" rather than the slug's "Cenote
      // dive" (_promoteCustomDiveType).
      String? rawDiveType;

      for (final col in mapping.columns) {
        final colIdx = columnIndex[col.sourceColumn.toLowerCase().trim()];
        if (colIdx == null || colIdx >= row.length) continue;

        final rawValue = row[colIdx].trim();
        if (col.targetField == 'diveType' && rawValue.isNotEmpty) {
          rawDiveType = rawValue;
        }

        // Use default if value is empty.
        if (rawValue.isEmpty) {
          if (col.defaultValue != null) {
            mapped[col.targetField] = _coerceDefault(
              col.targetField,
              col.defaultValue!,
              col.transform,
            );
          }
          continue;
        }

        // MySSI's combined people cell keeps its leading whitespace: the run
        // of tabs ending in an indent is what marks a lone dive centre
        // (splitBuddyInstructorCenter, #3629).
        if (col.targetField == 'buddyInstructorCenter') {
          mapped[col.targetField] = row[colIdx];
          continue;
        }

        // Apply explicit transform if specified.
        if (col.transform != null) {
          final transformed = _applyTransform(
            col.transform!,
            rawValue,
            col.targetField,
            rowIdx,
            csv.sourceRowNumber(rowIdx),
            warnings,
          );
          if (transformed != null) {
            mapped[col.targetField] = transformed;
          }
          continue;
        }

        // No explicit transform: infer type based on target field and apply
        // unit conversion if the header indicated an imperial unit.
        final typed = _inferType(
          col.targetField,
          rawValue,
          col.sourceColumn.toLowerCase().trim(),
          headerUnits,
        );
        if (typed != null) {
          mapped[col.targetField] = typed;
        } else {
          final sourceRow = csv.sourceRowNumber(rowIdx);
          warnings.add(
            ImportWarning(
              severity: ImportWarningSeverity.info,
              code: ImportWarningCode.valuesNotConverted,
              message:
                  'Row $sourceRow: could not read "$rawValue" '
                  'for field ${col.targetField}',
              field: col.targetField,
              itemIndex: rowIdx,
              sourceRow: sourceRow,
            ),
          );
        }
      }

      _resolveDiveTypes(mapped);
      _promoteCustomDiveType(mapped, rawDiveType);
      mappedRows.add(mapped);
    }

    // Step 4b: Decide how each date column orders day and month (#1828). One
    // row such as 03/04/1991 cannot say, but a single 15/04/1991 anywhere in
    // the column settles it for every row, so this needs the whole column.
    final localeOrder =
        fallbackDateOrder ??
        _localeDateOrder ??
        dateOrderForLocale(PlatformDispatcher.instance.locale.toString());
    final dateOrder = detectColumnDateOrder(
      mappedRows.map((row) => row['date']).whereType<String>(),
      localeOrder: localeOrder,
    );
    final dateTimeOrder = detectColumnDateOrder(
      mappedRows.map((row) => row['dateTime']).whereType<String>(),
      localeOrder: localeOrder,
    );

    // Step 5: Pre-pass for informal time tokens using TimeResolver.
    // Only apply to rows that have a 'date' key (separate date/time columns).
    // Rows with a combined 'dateTime' string or no date info are left alone.
    final rowsWithDateField = <int>{};
    for (var i = 0; i < mappedRows.length; i++) {
      if (mappedRows[i].containsKey('date')) {
        rowsWithDateField.add(i);
      }
    }

    // Extract only the rows with date fields for informal time resolution.
    final dateRows = rowsWithDateField.map((i) => mappedRows[i]).toList();
    final resolvedDateRows = _timeResolver.resolveInformalTimes(
      dateRows,
      dateOrder: dateOrder,
    );

    // Merge resolved rows back into their original positions.
    var resolvedIdx = 0;
    final resolvedRows = mappedRows.indexed.map((entry) {
      final (i, row) = entry;
      if (rowsWithDateField.contains(i)) {
        return resolvedDateRows[resolvedIdx++];
      }
      return row;
    }).toList();

    // Step 6: Second pass - combine date+time into dateTime for each row.
    final validRows = <Map<String, dynamic>>[];
    final sourceRows = <int>[];
    for (var i = 0; i < resolvedRows.length; i++) {
      final row = resolvedRows[i];

      // If resolveInformalTimes already set dateTime as a DateTime, use it.
      if (row['dateTime'] is DateTime) {
        final result = Map<String, dynamic>.from(row)
          ..['importVersion'] = 2
          ..remove('date')
          ..remove('time')
          ..remove('_informalTime');
        validRows.add(result);
        sourceRows.add(csv.sourceRowNumber(i));
        continue;
      }

      // Try to combine date + time or parse a dateTime string.
      final dateTime = _timeResolver.combineDateTime(
        dateStr: row['date'] as String?,
        timeStr: row['time'] as String?,
        dateTimeStr: row['dateTime'] as String?,
        interpretation: config.timeInterpretation,
        specificOffset: config.specificUtcOffset,
        dateOrder: row['dateTime'] is String ? dateTimeOrder : dateOrder,
      );

      if (dateTime == null) {
        // Coded so the import summary can list the row. A profile sample is
        // recorded as a diagnostic: it is not a dive missing from the log.
        final isDiveRow = fileRole != 'dive_profile';
        final sourceRow = csv.sourceRowNumber(i);
        warnings.add(
          ImportWarning(
            severity: ImportWarningSeverity.warning,
            code: isDiveRow
                ? ImportWarningCode.unreadableDate
                : ImportWarningCode.diagnostic,
            entityType: isDiveRow ? ImportEntityType.dives : null,
            message: 'Row $sourceRow: could not resolve dateTime, skipping',
            itemIndex: i,
            sourceRow: sourceRow,
          ),
        );
        continue;
      }

      final result = Map<String, dynamic>.from(row)
        ..['dateTime'] = dateTime
        ..['importVersion'] = 2
        ..remove('date')
        ..remove('time')
        ..remove('_informalTime');
      validRows.add(result);
      sourceRows.add(csv.sourceRowNumber(i));
    }

    return TransformedRows(
      rows: validRows,
      sourceRows: sourceRows,
      warnings: warnings,
      fileRole: fileRole,
      dateOrder: dateOrder ?? dateTimeOrder,
    );
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// Column index and field key of each `custom:<key>` header that
  /// [mapping] does not map to a field of its own.
  List<(int, String)> _customFieldColumns(
    List<String> headers,
    FieldMapping mapping,
  ) {
    final mappedSources = {
      for (final col in mapping.columns) col.sourceColumn.toLowerCase().trim(),
    };
    const prefix = DiveCsvColumns.customFieldPrefix;
    final columns = <(int, String)>[];
    for (var i = 0; i < headers.length; i++) {
      final header = headers[i].trim();
      if (!header.toLowerCase().startsWith(prefix)) continue;
      if (mappedSources.contains(header.toLowerCase())) continue;
      final key = header.substring(prefix.length).trim();
      if (key.isNotEmpty) columns.add((i, key));
    }
    return columns;
  }

  /// The non-blank custom field cells of [row], as `{key, value}` maps.
  ///
  /// The export writes an empty cell for a dive without that key (the
  /// columns are the union over every exported dive), so blanks are skipped.
  /// A value keeps its surrounding whitespace: it is the diver's free text.
  List<Map<String, String>> _readCustomFields(
    List<String> row,
    List<(int, String)> columns,
  ) {
    return [
      for (final (colIdx, key) in columns)
        if (colIdx < row.length && row[colIdx].trim().isNotEmpty)
          {
            'key': key,
            'value': _valueConverter.unescapeCsvInjectionGuard(row[colIdx]),
          },
    ];
  }

  /// Carries an unrecognised single 'diveType' value over to 'diveTypeIds'
  /// so [DiveTypeExtractor] creates a real custom dive type for it.
  ///
  /// [mapDiveType] preserves a type it does not recognise as its slug rather
  /// than recording it as 'recreational' (issue #2203). The slug alone is not
  /// enough: `_replaceDiveTypeRows` writes the junction row without checking
  /// that the dive type exists, so a preserved 'cenote' would point at no
  /// row and never reach the type picker or a filter.
  ///
  /// A built-in id is left alone. It already has its row, and promoting it
  /// would put every ordinary import's Wreck and Night on the review step as
  /// though the diver had to confirm them. A row that already names its types
  /// through the 'diveTypeIds' cell is left alone for the same reason: those
  /// are the authoritative types, and this single value is only their
  /// representative.
  void _promoteCustomDiveType(Map<String, dynamic> mapped, String? rawValue) {
    if (mapped.containsKey('diveTypeIds')) return;
    final id = mapped['diveType'];
    if (id is! String || id.isEmpty || kBuiltInDiveTypeIds.contains(id)) {
      return;
    }
    mapped['diveTypeIds'] = [id];
    // Name it as the diver wrote it. Without this the extractor names the
    // type from its slug, turning "Cenote Dive" into "Cenote dive" and
    // "Sidemount / CCR" into "Sidemount ccr".
    if (rawValue != null) mapped['diveTypeNames'] = {id: rawValue};
  }

  /// Replaces the raw 'diveTypeNames' and 'diveTypeIds' cells of [mapped]
  /// with the dive's type ids (a list) and the name of each id the cells
  /// name (an id-to-name map), or removes both when neither gives a type.
  void _resolveDiveTypes(Map<String, dynamic> mapped) {
    final names = mapped.remove('diveTypeNames');
    final ids = mapped.remove('diveTypeIds');
    if (names is! String && ids is! String) return;

    final types = _valueConverter.parseDiveTypes(
      names: names is String ? names : null,
      ids: ids is String ? ids : null,
    );
    if (types.isEmpty) return;
    mapped['diveTypeIds'] = [for (final (id, _) in types) id];
    mapped['diveTypeNames'] = {for (final (id, name) in types) id: ?name};
  }

  /// Apply a [ValueTransform] to [rawValue] and return the typed result.
  dynamic _applyTransform(
    ValueTransform transform,
    String rawValue,
    String targetField,
    int rowIdx,
    int sourceRow,
    List<ImportWarning> warnings,
  ) {
    final result = _transformService.applyTransform(transform, rawValue);
    if (result == null) {
      warnings.add(
        ImportWarning(
          severity: ImportWarningSeverity.info,
          code: ImportWarningCode.valuesNotConverted,
          message:
              'Row $sourceRow: failed to apply ${transform.name} '
              'to "$rawValue" for field $targetField',
          field: targetField,
          itemIndex: rowIdx,
          sourceRow: sourceRow,
        ),
      );
    }
    return result;
  }

  /// Infer the typed value for a target field from a raw string.
  ///
  /// Also applies unit conversion if the header's bracketed unit was detected
  /// as imperial.
  dynamic _inferType(
    String targetField,
    String rawValue,
    String sourceColumnLower,
    Map<String, ColumnUnitDetection> headerUnits,
  ) {
    final lower = targetField.toLowerCase();

    // Integer fields.
    if (lower == 'divenumber' || lower == 'divenum') {
      return _valueConverter.parseInt(rawValue);
    }

    // Duration fields: try to infer format.
    if (lower == 'duration' || lower == 'runtime') {
      return _inferDuration(rawValue);
    }

    // Submersion's JSON custom fields column. Mapped after the per-key
    // columns are read, so a readable cell replaces what they gave.
    if (lower == 'customfields') {
      return _valueConverter.parseCustomFieldsJson(rawValue);
    }

    // A dive's types come in two cells, their names ("Night; Wreck") and
    // their ids, which pair up once the whole row is read (_resolveDiveTypes).
    if (lower == 'divetypenames' || lower == 'divetypeids') {
      return _valueConverter.unescapeCsvInjectionGuard(rawValue);
    }

    // Weather enums: stored by name, exported by display name.
    if (lower == 'winddirection') {
      return _valueConverter.parseEnumName(
        rawValue,
        CurrentDirection.values,
        (v) => v.displayName,
      );
    }
    if (lower == 'cloudcover') {
      return _valueConverter.parseEnumName(
        rawValue,
        CloudCover.values,
        (v) => v.displayName,
      );
    }
    if (lower == 'precipitation') {
      return _valueConverter.parseEnumName(
        rawValue,
        Precipitation.values,
        (v) => v.displayName,
      );
    }
    // Several conditions in one cell, "Fog; Storm" (issue #5578).
    if (lower == 'weatherconditions') {
      final conditions = parseWeatherConditionDisplayNames(rawValue);
      return conditions.isEmpty ? null : conditions;
    }

    // A null here warns about the cell, where text left in the row would
    // silently read as air (#3930).
    if (_isGasPercentField(lower)) return _parseGasPercent(rawValue);

    // Numeric (double) fields that may need unit conversion.
    if (_isDoubleField(lower)) {
      final measured = _valueConverter.parseMeasurement(
        rawValue,
        UnitDetector.unitTypeForField(lower),
      );
      if (measured == null) return null;
      final parsed = measured.value;

      // A unit written in the value itself ("35 ft") says more than the
      // header does, so it wins.
      final inlineUnit = measured.unit;
      if (inlineUnit != null) {
        return _valueConverter.convertUnit(parsed, inlineUnit);
      }

      // Check if the source header has an imperial unit that needs conversion.
      final unitInfo = headerUnits[sourceColumnLower];
      if (unitInfo != null && unitInfo.needsConversion) {
        return _valueConverter.convertUnit(parsed, unitInfo.detected);
      }
      return parsed;
    }

    // Rating field.
    if (lower == 'rating') {
      return _valueConverter.normalizeRating(rawValue);
    }

    // Visibility field.
    if (lower == 'visibility') {
      return _valueConverter.parseVisibility(rawValue);
    }

    // Dive type field.
    if (lower == 'divetype') {
      return _valueConverter.parseDiveType(rawValue);
    }

    // Date and time fields are kept as strings for the time-resolution pass.
    if (lower == 'date' || lower == 'time' || lower == 'datetime') {
      return rawValue;
    }

    // Default: keep as string.
    return rawValue;
  }

  /// Infer a Duration from a raw string value: H:MM:SS / M:SS when it has
  /// colons, otherwise minutes, with or without a unit ("45", "45 min",
  /// "1h 5m"). See [ValueConverter.parseFlexibleDuration].
  Duration? _inferDuration(String rawValue) =>
      _valueConverter.parseFlexibleDuration(rawValue);

  /// Coerce a default value string for a given target field.
  dynamic _coerceDefault(
    String targetField,
    String defaultValue,
    ValueTransform? transform,
  ) {
    // If there is a transform, apply it to the default value.
    if (transform != null) {
      return _transformService.applyTransform(transform, defaultValue);
    }

    // Otherwise, infer type from target field.
    final lower = targetField.toLowerCase();
    if (lower == 'divenumber' || lower == 'divenum') {
      return _valueConverter.parseInt(defaultValue);
    }
    if (_isGasPercentField(lower)) return _parseGasPercent(defaultValue);
    if (_isDoubleField(lower)) {
      return _valueConverter.parseDouble(defaultValue);
    }
    if (lower == 'rating') {
      return _valueConverter.normalizeRating(defaultValue);
    }
    return defaultValue;
  }

  /// Returns true if the target field is expected to hold a double value.
  ///
  /// Strips a trailing `_N` suffix (e.g. `startpressure_1`) before matching
  /// so that numbered tank fields are correctly identified.
  bool _isDoubleField(String lowerField) {
    final base = _stripNumberSuffix(lowerField);
    return base == 'maxdepth' ||
        base == 'avgdepth' ||
        base == 'watertemp' ||
        base == 'airtemp' ||
        base == 'startpressure' ||
        base == 'endpressure' ||
        base == 'weight' ||
        base == 'sac' ||
        base == 'tankvolume' ||
        base == 'visibilitymeters' ||
        base == 'visibilityminmeters' ||
        base == 'visibilitymaxmeters' ||
        base == 'swellheight' ||
        base == 'swellminmeters' ||
        base == 'swellmaxmeters' ||
        base == 'windspeed' ||
        base == 'humidity' ||
        base == 'sampledepth' ||
        base == 'sampletemperature' ||
        base == 'samplepressure';
  }

  /// Returns true if the target field holds an oxygen or helium percentage,
  /// numbered or not. These read through [_parseGasPercent].
  bool _isGasPercentField(String lowerField) {
    final base = _stripNumberSuffix(lowerField);
    return base == 'o2percent' || base == 'hepercent';
  }

  /// [raw] as a gas percentage, or null when it is not one.
  ///
  /// Read strictly: the lenient parser used for measurements would turn
  /// "31,0" into 310. The range also refuses the NaN and Infinity that
  /// [double.tryParse] accepts.
  double? _parseGasPercent(String raw) {
    final percent = double.tryParse(raw);
    return percent != null && percent >= 0 && percent <= 100 ? percent : null;
  }

  static final _numberSuffix = RegExp(r'_\d+$');

  /// Strip a trailing `_N` suffix from a field name.
  String _stripNumberSuffix(String field) {
    return field.replaceFirst(_numberSuffix, '');
  }
}
