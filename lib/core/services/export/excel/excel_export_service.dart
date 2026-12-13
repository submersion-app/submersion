import 'dart:typed_data';

import 'package:excel_community/excel_community.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/export/excel/excel_dive_range_cells.dart';
import 'package:submersion/core/services/export/excel/maintenance_excel_export_service.dart';
import 'package:submersion/core/services/export/excel/observations_excel_export_service.dart';
import 'package:submersion/core/services/export/excel/pre_dive_excel_export_service.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/core/services/export/shared/gas_percent_cells.dart';
import 'package:submersion/core/services/export/shared/unit_converters.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/dive_participant_names.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entry_method_list.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/core/text/markdown/notes_plain_text.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';

/// Handles Excel export with multiple worksheet sheets.
class ExcelExportService {
  final _dateFormat = DateFormat('yyyy-MM-dd');
  final _timeFormat = DateFormat('HH:mm');
  final _preDive = PreDiveExcelExportService();
  final _maintenance = MaintenanceExcelExportService();
  final _observations = ObservationsExcelExportService();

  /// Export all dive data to Excel format and share via system sheet.
  ///
  /// Creates an Excel workbook with four sheets:
  /// - Dives: All dive logs with details
  /// - Sites: All dive sites
  /// - Equipment: All equipment items
  /// - Statistics: Summary statistics and breakdowns
  Future<String> exportToExcel({
    required List<Dive> dives,
    required List<DiveSite> sites,
    required List<EquipmentItem> equipment,
    required DepthUnit depthUnit,
    required TemperatureUnit temperatureUnit,
    required PressureUnit pressureUnit,
    required VolumeUnit volumeUnit,
    required DateFormatPreference dateFormat,
    List<PreDiveSession> preDiveSessions = const [],
    Map<String, List<PreDiveSessionItem>> preDiveItemsBySession = const {},
    Map<String, List<PreDiveSessionSection>> preDiveSectionsBySession =
        const {},
    List<MaintenanceLogRow> maintenanceRows = const [],
    Map<String, List<String>> componentNames = const {},
    List<ObservationExportRow> observationRows = const [],
    Map<String, DiveTypeEntity> diveTypesById = const {},
  }) async {
    final bytes = await generateExcelBytes(
      dives: dives,
      sites: sites,
      equipment: equipment,
      depthUnit: depthUnit,
      temperatureUnit: temperatureUnit,
      pressureUnit: pressureUnit,
      volumeUnit: volumeUnit,
      dateFormat: dateFormat,
      preDiveSessions: preDiveSessions,
      preDiveItemsBySession: preDiveItemsBySession,
      preDiveSectionsBySession: preDiveSectionsBySession,
      maintenanceRows: maintenanceRows,
      componentNames: componentNames,
      observationRows: observationRows,
      diveTypesById: diveTypesById,
    );

    final dateStr = _dateFormat.format(DateTime.now());
    final fileName = 'submersion_export_$dateStr.xlsx';

    return saveAndShareFileBytes(
      bytes,
      fileName,
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  }

  /// Generate Excel bytes without sharing.
  Future<List<int>> generateExcelBytes({
    required List<Dive> dives,
    required List<DiveSite> sites,
    required List<EquipmentItem> equipment,
    required DepthUnit depthUnit,
    required TemperatureUnit temperatureUnit,
    required PressureUnit pressureUnit,
    required VolumeUnit volumeUnit,
    required DateFormatPreference dateFormat,
    List<PreDiveSession> preDiveSessions = const [],
    Map<String, List<PreDiveSessionItem>> preDiveItemsBySession = const {},
    Map<String, List<PreDiveSessionSection>> preDiveSectionsBySession =
        const {},
    List<MaintenanceLogRow> maintenanceRows = const [],
    Map<String, List<String>> componentNames = const {},
    List<ObservationExportRow> observationRows = const [],
    Map<String, DiveTypeEntity> diveTypesById = const {},
  }) async {
    final excel = xl.Excel.createExcel();

    _buildDivesSheet(
      excel,
      dives,
      diveTypesById,
      depthUnit,
      temperatureUnit,
      pressureUnit,
      volumeUnit,
      dateFormat,
    );
    _buildSitesSheet(excel, sites, depthUnit);
    _buildEquipmentSheet(excel, equipment, dateFormat, componentNames);
    _preDive.buildSheets(
      excel,
      sessions: preDiveSessions,
      itemsBySession: preDiveItemsBySession,
      sectionsBySession: preDiveSectionsBySession,
      dateFormat: dateFormat,
    );
    // Only when there is history to carry, so a library with no service
    // records does not gain an empty sheet.
    if (maintenanceRows.isNotEmpty) {
      _maintenance.buildSheet(
        excel,
        rows: maintenanceRows,
        dateFormat: dateFormat,
      );
    }
    // Same guard: a library with no check-ins does not gain an empty sheet
    // (condition phase 3a).
    if (observationRows.isNotEmpty) {
      _observations.buildSheet(
        excel,
        rows: observationRows,
        dateFormat: dateFormat,
      );
    }
    _buildStatisticsSheet(
      excel,
      dives,
      sites,
      equipment,
      depthUnit,
      temperatureUnit,
      dateFormat,
    );

    // Removed only once real sheets exist: the excel package will not delete a
    // workbook's last remaining sheet, so deleting up front left a stray empty
    // "Sheet1" in every export.
    excel.delete('Sheet1');

    final bytes = excel.encode();
    if (bytes == null) {
      throw Exception('Failed to encode Excel file');
    }

    return bytes;
  }

  /// Save Excel file to a user-selected location.
  Future<String?> saveExcelToFile({
    required List<Dive> dives,
    required List<DiveSite> sites,
    required List<EquipmentItem> equipment,
    required DepthUnit depthUnit,
    required TemperatureUnit temperatureUnit,
    required PressureUnit pressureUnit,
    required VolumeUnit volumeUnit,
    required DateFormatPreference dateFormat,
    List<PreDiveSession> preDiveSessions = const [],
    Map<String, List<PreDiveSessionItem>> preDiveItemsBySession = const {},
    Map<String, List<PreDiveSessionSection>> preDiveSectionsBySession =
        const {},
    List<MaintenanceLogRow> maintenanceRows = const [],
    Map<String, List<String>> componentNames = const {},
    List<ObservationExportRow> observationRows = const [],
    Map<String, DiveTypeEntity> diveTypesById = const {},
  }) async {
    final bytes = await generateExcelBytes(
      dives: dives,
      sites: sites,
      equipment: equipment,
      depthUnit: depthUnit,
      temperatureUnit: temperatureUnit,
      pressureUnit: pressureUnit,
      volumeUnit: volumeUnit,
      dateFormat: dateFormat,
      preDiveSessions: preDiveSessions,
      preDiveItemsBySession: preDiveItemsBySession,
      preDiveSectionsBySession: preDiveSectionsBySession,
      maintenanceRows: maintenanceRows,
      componentNames: componentNames,
      observationRows: observationRows,
      diveTypesById: diveTypesById,
    );

    final dateStr = _dateFormat.format(DateTime.now());
    final fileName = 'submersion_export_$dateStr.xlsx';

    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.export);

    final result = await FilePicker.saveFile(
      dialogTitle: 'Save Excel File',
      fileName: fileName,
      type: FileType.custom,
      bytes: Uint8List.fromList(bytes),
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );

    if (result == null) return null;
    return savedFileLocation(result);
  }

  // ==================== Sheet Builders ====================

  void _buildDivesSheet(
    xl.Excel excel,
    List<Dive> dives,
    Map<String, DiveTypeEntity> diveTypesById,
    DepthUnit depthUnit,
    TemperatureUnit temperatureUnit,
    PressureUnit pressureUnit,
    VolumeUnit volumeUnit,
    DateFormatPreference dateFormat,
  ) {
    final sheet = excel['Dives'];

    final headers = [
      'Dive Number',
      'Date',
      'Time',
      'Site',
      'Location',
      'Max Depth (${depthUnit.symbol})',
      'Avg Depth (${depthUnit.symbol})',
      'Bottom Time (min)',
      'Runtime (min)',
      'Water Temp (${temperatureUnit.symbol})',
      'Air Temp (${temperatureUnit.symbol})',
      // Split at v144: the measured distance is machine-readable, the rating
      // column carries a pre-v144 dive's bucket label.
      'Visibility (m)',
      'Visibility Rating',
      // A band-picked dive's range (issue #3226).
      'Visibility Min (m)',
      'Visibility Max (m)',
      'Dive Type',
      'Dive Mode',
      'Buddy',
      'Dive Master',
      'Rating',
      'Start Pressure (${pressureUnit.symbol})',
      'End Pressure (${pressureUnit.symbol})',
      'Tank Volume (${volumeUnit.symbol})',
      'O2 %',
      'He %',
      'Notes',
      'Wind Speed (m/s)',
      'Wind Direction',
      'Cloud Cover',
      'Precipitation',
      'Humidity (%)',
      'Weather Description',
      'Dive Operator',
      'Boat Name',
      'Boat Captain',
      'Surface Conditions',
      ...swellHeaders(depthUnit),
      // Appended after every earlier column (issue #5578).
      'Weather Conditions',
    ];

    for (var col = 0; col < headers.length; col++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0))
          .value = xl.TextCellValue(
        headers[col],
      );
    }

    for (var row = 0; row < dives.length; row++) {
      final dive = dives[row];
      // The first breathing cylinder, never a suit inflation bottle (#4243).
      final tank = dive.breathingTanks.firstOrNull;
      final gas = gasMixCells(tank?.gasMix);
      final rowData = <dynamic>[
        dive.diveNumber ?? '',
        formatDateForExport(dive.dateTime, dateFormat),
        _timeFormat.format(dive.dateTime),
        dive.site?.name ?? '',
        dive.site?.locationString ?? '',
        convertDepth(dive.maxDepth, depthUnit),
        convertDepth(dive.avgDepth, depthUnit),
        dive.bottomTime?.inMinutes ?? '',
        dive.measuredRuntime?.inMinutes ?? '',
        convertTemperature(dive.waterTemp, temperatureUnit),
        convertTemperature(dive.airTemp, temperatureUnit),
        dive.visibilityMeters?.toStringAsFixed(1) ?? '',
        dive.visibility?.displayName ?? '',
        ...visibilityRangeCells(dive),
        dive.diveTypeNamesFrom(diveTypesById).join('; '),
        dive.diveMode.displayName,
        dive.resolvedBuddyNames,
        dive.resolvedDiveMasterNames,
        dive.rating ?? '',
        convertPressure(tank?.startPressure, pressureUnit),
        convertPressure(tank?.endPressure, pressureUnit),
        convertVolume(tank?.volume, volumeUnit),
        gas?.o2 ?? '',
        gas?.he ?? '',
        markdownToPlainText(dive.notes).replaceAll('\n', ' '),
        dive.windSpeed?.toStringAsFixed(1) ?? '',
        dive.windDirection?.displayName ?? '',
        dive.cloudCover?.displayName ?? '',
        dive.precipitation?.displayName ?? '',
        dive.humidity?.toStringAsFixed(0) ?? '',
        dive.weatherDescription ?? '',
        dive.diveOperator ?? '',
        dive.boatName ?? '',
        dive.boatCaptain ?? '',
        dive.surfaceConditions ?? '',
        ...swellCells(dive, depthUnit),
        [
          for (final c in WeatherCondition.values)
            if (dive.weatherConditions.contains(c)) c.displayName,
        ].join(', '),
      ];

      for (var col = 0; col < rowData.length; col++) {
        sheet
            .cell(
              xl.CellIndex.indexByColumnRow(
                columnIndex: col,
                rowIndex: row + 1,
              ),
            )
            .value = _toCellValue(
          rowData[col],
        );
      }
    }
  }

  void _buildSitesSheet(
    xl.Excel excel,
    List<DiveSite> sites,
    DepthUnit depthUnit,
  ) {
    final sheet = excel['Sites'];

    final headers = [
      'Name',
      'Country',
      'Region',
      'Latitude',
      'Longitude',
      'Min Depth (${depthUnit.symbol})',
      'Max Depth (${depthUnit.symbol})',
      'Water Type',
      'Typical Current',
      'Entry Type',
      'Difficulty',
      'Rating',
      'Description',
      'Hazards',
      'Access Notes',
      'Notes',
    ];

    for (var col = 0; col < headers.length; col++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0))
          .value = xl.TextCellValue(
        headers[col],
      );
    }

    for (var row = 0; row < sites.length; row++) {
      final site = sites[row];

      final rowData = <dynamic>[
        site.name,
        site.country ?? '',
        site.region ?? '',
        site.location?.latitude.toStringAsFixed(6) ?? '',
        site.location?.longitude.toStringAsFixed(6) ?? '',
        convertDepth(site.minDepth, depthUnit),
        convertDepth(site.maxDepth, depthUnit),
        site.waterType?.displayName ?? '',
        // Typical current has no backing column; the header position is kept
        // so existing consumers of this sheet keep their column offsets.
        '',
        joinEntryMethodNames(site.entryMethods, (m) => m.displayName),
        site.difficulty?.displayName ?? '',
        site.rating?.toStringAsFixed(1) ?? '',
        markdownToPlainText(site.description).replaceAll('\n', ' '),
        site.hazards ?? '',
        markdownToPlainText(site.accessNotes ?? '').replaceAll('\n', ' '),
        markdownToPlainText(site.notes).replaceAll('\n', ' '),
      ];

      for (var col = 0; col < rowData.length; col++) {
        sheet
            .cell(
              xl.CellIndex.indexByColumnRow(
                columnIndex: col,
                rowIndex: row + 1,
              ),
            )
            .value = _toCellValue(
          rowData[col],
        );
      }
    }
  }

  void _buildEquipmentSheet(
    xl.Excel excel,
    List<EquipmentItem> equipment,
    DateFormatPreference dateFormat,
    Map<String, List<String>> componentNames,
  ) {
    final sheet = excel['Equipment'];

    final headers = [
      'Name',
      'Type',
      'Brand',
      'Model',
      'Serial Number',
      'Size',
      'Status',
      'Components',
      'Purchase Date',
      'Last Service',
      'Next Service Due',
      'Active',
      'Notes',
    ];

    for (var col = 0; col < headers.length; col++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0))
          .value = xl.TextCellValue(
        headers[col],
      );
    }

    for (var row = 0; row < equipment.length; row++) {
      final item = equipment[row];

      final rowData = <dynamic>[
        item.name,
        item.type.displayName,
        item.brand ?? '',
        item.model ?? '',
        item.serialNumber ?? '',
        item.size ?? '',
        item.status.displayName,
        componentNames[item.id]?.join('; ') ?? '',
        item.purchaseDate != null
            ? formatDateForExport(item.purchaseDate!, dateFormat)
            : '',
        item.lastServiceDate != null
            ? formatDateForExport(item.lastServiceDate!, dateFormat)
            : '',
        item.nextServiceDue != null
            ? formatDateForExport(item.nextServiceDue!, dateFormat)
            : '',
        item.isActive ? 'Yes' : 'No',
        markdownToPlainText(item.notes).replaceAll('\n', ' '),
      ];

      for (var col = 0; col < rowData.length; col++) {
        sheet
            .cell(
              xl.CellIndex.indexByColumnRow(
                columnIndex: col,
                rowIndex: row + 1,
              ),
            )
            .value = _toCellValue(
          rowData[col],
        );
      }
    }
  }

  void _buildStatisticsSheet(
    xl.Excel excel,
    List<Dive> dives,
    List<DiveSite> sites,
    List<EquipmentItem> equipment,
    DepthUnit depthUnit,
    TemperatureUnit temperatureUnit,
    DateFormatPreference dateFormat,
  ) {
    final sheet = excel['Statistics'];
    var currentRow = 0;

    void addHeader(String text) {
      sheet
          .cell(
            xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: currentRow),
          )
          .value = xl.TextCellValue(
        text,
      );
      currentRow++;
    }

    void addStat(String label, dynamic value) {
      sheet
          .cell(
            xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: currentRow),
          )
          .value = xl.TextCellValue(
        label,
      );
      sheet
          .cell(
            xl.CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: currentRow),
          )
          .value = _toCellValue(
        value,
      );
      currentRow++;
    }

    // Summary Stats
    addHeader('SUMMARY STATISTICS');
    currentRow++;

    addStat('Total Dives', dives.length);
    addStat('Total Dive Sites', sites.length);
    addStat('Total Equipment Items', equipment.length);

    if (dives.isNotEmpty) {
      final totalMinutes = dives.fold<int>(
        0,
        (sum, d) => sum + (d.bottomTime?.inMinutes ?? 0),
      );
      final hours = totalMinutes ~/ 60;
      final mins = totalMinutes % 60;
      addStat('Total Bottom Time', '${hours}h ${mins}m');

      final sortedDives = [...dives]
        ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
      // Human-read summary cells, unlike the ISO stamps used for filenames.
      addStat(
        'First Dive',
        formatDateForExport(sortedDives.first.dateTime, dateFormat),
      );
      addStat(
        'Last Dive',
        formatDateForExport(sortedDives.last.dateTime, dateFormat),
      );

      final deepestDive = dives.reduce(
        (a, b) => (a.maxDepth ?? 0) > (b.maxDepth ?? 0) ? a : b,
      );
      if (deepestDive.maxDepth != null) {
        final depthValue = convertDepth(deepestDive.maxDepth, depthUnit);
        addStat('Deepest Dive', '$depthValue ${depthUnit.symbol}');
      }

      final longestDive = dives.reduce(
        (a, b) =>
            (a.measuredRuntime?.inSeconds ?? 0) >
                (b.measuredRuntime?.inSeconds ?? 0)
            ? a
            : b,
      );
      final longestRuntime = longestDive.measuredRuntime;
      if (longestRuntime != null) {
        addStat('Longest Dive', '${longestRuntime.inMinutes} min');
      }

      final divesWithTemp = dives.where((d) => d.waterTemp != null).toList();
      if (divesWithTemp.isNotEmpty) {
        final coldestDive = divesWithTemp.reduce(
          (a, b) => a.waterTemp! < b.waterTemp! ? a : b,
        );
        final tempValue = convertTemperature(
          coldestDive.waterTemp,
          temperatureUnit,
        );
        addStat('Coldest Dive', '$tempValue ${temperatureUnit.symbol}');
      }
    }

    currentRow += 2;

    // Dives by Year
    if (dives.isNotEmpty) {
      addHeader('DIVES BY YEAR');
      currentRow++;

      final divesByYear = <int, List<Dive>>{};
      for (final dive in dives) {
        final year = dive.dateTime.year;
        divesByYear.putIfAbsent(year, () => []).add(dive);
      }

      final sortedYears = divesByYear.keys.toList()
        ..sort((a, b) => b.compareTo(a));
      for (final year in sortedYears) {
        final yearDives = divesByYear[year]!;
        final yearMinutes = yearDives.fold<int>(
          0,
          (sum, d) => sum + (d.bottomTime?.inMinutes ?? 0),
        );
        final yearHours = yearMinutes ~/ 60;
        final yearMins = yearMinutes % 60;
        addStat(
          '$year',
          '${yearDives.length} dives (${yearHours}h ${yearMins}m)',
        );
      }

      currentRow += 2;
    }

    // Dives by Month (current year)
    if (dives.isNotEmpty) {
      final currentYear = DateTime.now().year;
      final currentYearDives = dives
          .where((d) => d.dateTime.year == currentYear)
          .toList();

      if (currentYearDives.isNotEmpty) {
        addHeader('DIVES BY MONTH ($currentYear)');
        currentRow++;

        final months = [
          'January',
          'February',
          'March',
          'April',
          'May',
          'June',
          'July',
          'August',
          'September',
          'October',
          'November',
          'December',
        ];

        for (var month = 1; month <= 12; month++) {
          final monthDives = currentYearDives
              .where((d) => d.dateTime.month == month)
              .length;
          if (monthDives > 0) {
            addStat(months[month - 1], monthDives);
          }
        }

        currentRow += 2;
      }
    }

    // Gas Usage
    if (dives.isNotEmpty) {
      addHeader('GAS USAGE');
      currentRow++;

      var airCount = 0;
      var eanCount = 0;
      var trimixCount = 0;
      var ccrCount = 0;
      var scrCount = 0;

      for (final dive in dives) {
        if (dive.diveMode == DiveMode.ccr) {
          ccrCount++;
        } else if (dive.diveMode == DiveMode.scr) {
          scrCount++;
        } else {
          // Its bottom gas names the dive, as Insights counts it (#5510).
          switch (DiveGasClass.of(dive.tanks, diveMode: dive.diveMode)) {
            case DiveGasClass.trimix:
              trimixCount++;
            case DiveGasClass.nitrox:
              eanCount++;
            case DiveGasClass.air || null:
              airCount++;
          }
        }
      }

      addStat('Air Dives', airCount);
      addStat('Nitrox (EANx) Dives', eanCount);
      addStat('Trimix Dives', trimixCount);
      addStat('CCR Dives', ccrCount);
      addStat('SCR Dives', scrCount);

      currentRow += 2;
    }

    // Special Dive Types
    if (dives.isNotEmpty) {
      addHeader('SPECIAL DIVES');
      currentRow++;

      final nightDives = dives
          .where(
            (d) => d.diveTypeIds.any((t) => t.toLowerCase().contains('night')),
          )
          .length;
      final deepDives = dives.where((d) => (d.maxDepth ?? 0) > 30).length;
      final coldDives = dives.where((d) => (d.waterTemp ?? 100) < 10).length;
      final driftDives = dives
          .where(
            (d) => d.diveTypeIds.any((t) => t.toLowerCase().contains('drift')),
          )
          .length;
      final wrecks = dives
          .where(
            (d) => d.diveTypeIds.any((t) => t.toLowerCase().contains('wreck')),
          )
          .length;

      addStat('Night Dives', nightDives);
      addStat('Deep Dives (>30m)', deepDives);
      addStat('Cold Water Dives (<10\u00B0C)', coldDives);
      addStat('Drift Dives', driftDives);
      addStat('Wreck Dives', wrecks);

      currentRow += 2;
    }

    // Top 5 Sites
    if (dives.isNotEmpty) {
      addHeader('TOP 5 MOST-VISITED SITES');
      currentRow++;

      final siteCounts = <String, int>{};
      for (final dive in dives) {
        final siteName = dive.site?.name ?? 'Unknown';
        siteCounts[siteName] = (siteCounts[siteName] ?? 0) + 1;
      }

      final sortedSites = siteCounts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      for (var i = 0; i < sortedSites.length && i < 5; i++) {
        addStat(sortedSites[i].key, '${sortedSites[i].value} dives');
      }

      currentRow += 2;
    }

    // Equipment Usage
    if (dives.isNotEmpty && equipment.isNotEmpty) {
      addHeader('EQUIPMENT USAGE');
      currentRow++;

      final equipmentCounts = <String, int>{};
      for (final dive in dives) {
        for (final item in dive.equipment) {
          equipmentCounts[item.name] = (equipmentCounts[item.name] ?? 0) + 1;
        }
      }

      if (equipmentCounts.isNotEmpty) {
        final sortedEquipment = equipmentCounts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));

        for (var i = 0; i < sortedEquipment.length && i < 10; i++) {
          addStat(sortedEquipment[i].key, '${sortedEquipment[i].value} dives');
        }
      } else {
        addStat('No equipment logged on dives', '');
      }
    }
  }

  // ==================== Helpers ====================

  xl.CellValue _toCellValue(dynamic value) {
    if (value == null || value == '') {
      return xl.TextCellValue('');
    } else if (value is int) {
      return xl.IntCellValue(value);
    } else if (value is double) {
      return xl.DoubleCellValue(value);
    } else {
      return xl.TextCellValue(value.toString());
    }
  }
}
