import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/export/models/currency_backup_data.dart';
import 'package:submersion/core/services/export/csv/codec/csv_export_units.dart';
import 'package:submersion/core/services/export/csv/csv_export_service.dart';
import 'package:submersion/core/services/export/excel/blender_invoice_excel_export_service.dart';
import 'package:submersion/core/services/export/excel/excel_export_service.dart';
import 'package:submersion/core/services/export/excel/maintenance_excel_export_service.dart';
import 'package:submersion/core/services/export/excel/observations_excel_export_service.dart';
import 'package:submersion/core/services/export/kml/kml_export_service.dart';
import 'package:submersion/core/services/export/models/blender_invoice_export_data.dart';
import 'package:submersion/core/services/export/models/export_service_record.dart';
import 'package:submersion/core/services/export/models/uddf_export_options.dart';
import 'package:submersion/core/services/export/uddf/uddf_dives_extras.dart';
import 'package:submersion/core/services/export/uddf/uddf_dive_chunk.dart';
import 'package:submersion/core/services/export/models/uddf_import_result.dart';
import 'package:submersion/core/services/export/pdf/blender_invoice_pdf_export_service.dart';
import 'package:submersion/core/services/export/pdf/equipment_inventory_pdf_export_service.dart';
import 'package:submersion/core/services/export/pdf/equipment_report_pdf_parts.dart';
import 'package:submersion/core/services/export/pdf/pdf_course_export_service.dart';
import 'package:submersion/core/services/export/pdf/pdf_export_service.dart';
import 'package:submersion/core/services/export/pdf/service_report_pdf_export_service.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart'
    as file_utils;
import 'package:submersion/core/services/export/uddf/uddf_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/core/services/pdf_templates/pdf_profile_series.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_fill.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_source_export.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_dive_type_link.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_observation.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/reports/inventory_report.dart';
import 'package:submersion/features/equipment/domain/reports/service_report.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_gas_record.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank_pressure_export.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';

export 'package:submersion/core/services/export/models/blender_invoice_export_data.dart';
export 'package:submersion/core/services/export/models/export_service_record.dart';
export 'package:submersion/core/services/export/models/uddf_export_options.dart';
export 'package:submersion/core/services/export/models/uddf_import_result.dart';

/// Facade for all export/import operations.
///
/// Delegates to focused sub-services while preserving a single entry point
/// for consumers. This is the only singleton -- sub-services are plain classes.
class ExportService {
  static final _instance = ExportService._internal();
  factory ExportService() => _instance;
  ExportService._internal();

  final _csv = CsvExportService();
  final _pdf = PdfExportService();
  final _pdfCourse = PdfCourseExportService();
  final _blenderInvoicePdf = BlenderInvoicePdfExportService();
  final _excel = ExcelExportService();
  final _maintenance = MaintenanceExcelExportService();
  final _equipmentInventory = EquipmentInventoryPdfExportService();
  final _serviceReport = ServiceReportPdfExportService();
  final _blenderInvoiceExcel = BlenderInvoiceExcelExportService();
  final _kml = KmlExportService();
  final _uddf = UddfExportService();
  final _uddfFull = UddfFullExportService();
  final _uddfFullImport = UddfFullImportService();

  // ==================== CSV Export ====================

  Future<String> exportDivesToCsv(
    List<Dive> dives, {
    CsvExportUnits units = CsvExportUnits.metric,
    Map<String, DiveTypeEntity> diveTypesById = const {},
  }) =>
      _csv.exportDivesToCsv(dives, units: units, diveTypesById: diveTypesById);

  Future<String> exportSitesToCsv(
    List<DiveSite> sites, {
    CsvExportUnits units = CsvExportUnits.metric,
    Map<String, List<SiteFeature>> featuresBySite = const {},
    Map<String, List<String>> typeNamesBySite = const {},
    Map<String, List<String>> tagNamesBySite = const {},
  }) => _csv.exportSitesToCsv(
    sites,
    units: units,
    featuresBySite: featuresBySite,
    typeNamesBySite: typeNamesBySite,
    tagNamesBySite: tagNamesBySite,
  );

  Future<String> exportEquipmentToCsv(
    List<EquipmentItem> equipment, {
    Map<String, List<String>> componentNames = const {},
    Map<String, List<String>> tagNames = const {},
    Map<String, String> locationNames = const {},
    CsvExportUnits units = CsvExportUnits.metric,
  }) => _csv.exportEquipmentToCsv(
    equipment,
    componentNames: componentNames,
    tagNames: tagNames,
    locationNames: locationNames,
    units: units,
  );

  Future<String> exportTripsToCsv(List<Trip> trips) =>
      _csv.exportTripsToCsv(trips);

  String generateDivesCsvContent(
    List<Dive> dives, {
    CsvExportUnits units = CsvExportUnits.metric,
    Map<String, DiveTypeEntity> diveTypesById = const {},
  }) => _csv.generateDivesCsvContent(
    dives,
    units: units,
    diveTypesById: diveTypesById,
  );

  String generateSitesCsvContent(
    List<DiveSite> sites, {
    CsvExportUnits units = CsvExportUnits.metric,
    Map<String, List<SiteFeature>> featuresBySite = const {},
    Map<String, List<String>> typeNamesBySite = const {},
    Map<String, List<String>> tagNamesBySite = const {},
  }) => _csv.generateSitesCsvContent(
    sites,
    units: units,
    featuresBySite: featuresBySite,
    typeNamesBySite: typeNamesBySite,
    tagNamesBySite: tagNamesBySite,
  );

  String generateEquipmentCsvContent(
    List<EquipmentItem> equipment, {
    Map<String, List<String>> componentNames = const {},
    Map<String, List<String>> tagNames = const {},
    Map<String, String> locationNames = const {},
    CsvExportUnits units = CsvExportUnits.metric,
  }) => _csv.generateEquipmentCsvContent(
    equipment,
    componentNames: componentNames,
    tagNames: tagNames,
    locationNames: locationNames,
    units: units,
  );

  // Each CSV save takes its picker title from the caller, which has the
  // diver's locale; the service has none.
  Future<String?> saveDivesCsvToFile(
    List<Dive> dives, {
    required String dialogTitle,
    CsvExportUnits units = CsvExportUnits.metric,
    Map<String, DiveTypeEntity> diveTypesById = const {},
  }) => _csv.saveDivesCsvToFile(
    dives,
    dialogTitle: dialogTitle,
    units: units,
    diveTypesById: diveTypesById,
  );

  Future<String?> saveSitesCsvToFile(
    List<DiveSite> sites, {
    required String dialogTitle,
    CsvExportUnits units = CsvExportUnits.metric,
    Map<String, List<SiteFeature>> featuresBySite = const {},
    Map<String, List<String>> typeNamesBySite = const {},
    Map<String, List<String>> tagNamesBySite = const {},
  }) => _csv.saveSitesCsvToFile(
    sites,
    dialogTitle: dialogTitle,
    units: units,
    featuresBySite: featuresBySite,
    typeNamesBySite: typeNamesBySite,
    tagNamesBySite: tagNamesBySite,
  );

  Future<String?> saveEquipmentCsvToFile(
    List<EquipmentItem> equipment, {
    Map<String, List<String>> componentNames = const {},
    Map<String, List<String>> tagNames = const {},
    Map<String, String> locationNames = const {},
    required String dialogTitle,
    CsvExportUnits units = CsvExportUnits.metric,
  }) => _csv.saveEquipmentCsvToFile(
    equipment,
    componentNames: componentNames,
    tagNames: tagNames,
    locationNames: locationNames,
    dialogTitle: dialogTitle,
    units: units,
  );

  Future<String> exportObservationsToCsv(List<ObservationExportRow> rows) =>
      _csv.exportObservationsToCsv(rows);

  String generateObservationsCsvContent(List<ObservationExportRow> rows) =>
      _csv.generateObservationsCsvContent(rows);

  Future<String?> saveObservationsCsvToFile(
    List<ObservationExportRow> rows, {
    required String dialogTitle,
  }) => _csv.saveObservationsCsvToFile(rows, dialogTitle: dialogTitle);

  Future<String> exportFillsToCsv(
    List<CylinderFill> fills, {
    Map<String, EquipmentItem> equipmentById = const {},
    CsvExportUnits units = CsvExportUnits.metric,
  }) =>
      _csv.exportFillsToCsv(fills, equipmentById: equipmentById, units: units);

  String generateFillsCsvContent(
    List<CylinderFill> fills, {
    Map<String, EquipmentItem> equipmentById = const {},
    CsvExportUnits units = CsvExportUnits.metric,
  }) => _csv.generateFillsCsvContent(
    fills,
    equipmentById: equipmentById,
    units: units,
  );

  Future<String> exportTripGasRecordToCsv(
    TripGasRecord record, {
    required String tripName,
    Map<String, String> centerNames = const {},
    CsvExportUnits units = CsvExportUnits.metric,
    Rect? sharePositionOrigin,
  }) => _csv.exportTripGasRecordToCsv(
    record,
    tripName: tripName,
    centerNames: centerNames,
    units: units,
    sharePositionOrigin: sharePositionOrigin,
  );

  Future<String?> saveTripGasRecordCsvToFile(
    TripGasRecord record, {
    required String tripName,
    Map<String, String> centerNames = const {},
    required String dialogTitle,
    CsvExportUnits units = CsvExportUnits.metric,
  }) => _csv.saveTripGasRecordCsvToFile(
    record,
    tripName: tripName,
    centerNames: centerNames,
    dialogTitle: dialogTitle,
    units: units,
  );

  Future<String?> saveFillsCsvToFile(
    List<CylinderFill> fills, {
    Map<String, EquipmentItem> equipmentById = const {},
    required String dialogTitle,
    CsvExportUnits units = CsvExportUnits.metric,
  }) => _csv.saveFillsCsvToFile(
    fills,
    equipmentById: equipmentById,
    dialogTitle: dialogTitle,
    units: units,
  );

  // ==================== PDF Export ====================

  Future<String> exportTripToPdf(
    Trip trip,
    List<Dive> dives, {
    required PdfDateFormatter dates,
    required UnitFormatter units,
    TripWithStats? stats,
    PdfLocalization? localization,
  }) => _pdf.exportTripToPdf(
    trip,
    dives,
    dates: dates,
    units: units,
    stats: stats,
    localization: localization,
  );

  Future<({List<int> bytes, String fileName})> generateDivePdfBytes(
    List<Dive> dives, {
    required PdfDateFormatter dates,
    required UnitFormatter units,
    PdfExportOptions options = const PdfExportOptions(),
    String? title,
    Map<String, PdfProfileSeries>? profiles,
    List<Certification>? certifications,
    CertificationCatalog? certificationCatalog,
    Diver? diver,
    Uint8List? diverPhoto,
    Map<String, DiveTypeEntity> diveTypesById = const {},
    Map<String, DiveRole> diveRolesById = const {},
    required EquipmentArrangement gearArrangement,
  }) => _pdf.generateDivePdfBytes(
    dives,
    dates: dates,
    units: units,
    options: options,
    profiles: profiles,
    certifications: certifications,
    certificationCatalog: certificationCatalog,
    diver: diver,
    diverPhoto: diverPhoto,
    title: title,
    diveTypesById: diveTypesById,
    diveRolesById: diveRolesById,
    gearArrangement: gearArrangement,
  );

  Future<String> exportDivesToPdf(
    List<Dive> dives, {
    required PdfDateFormatter dates,
    required UnitFormatter units,
    PdfExportOptions options = const PdfExportOptions(),
    String? title,
    Map<String, PdfProfileSeries>? profiles,
    List<Certification>? certifications,
    CertificationCatalog? certificationCatalog,
    Diver? diver,
    Uint8List? diverPhoto,
    Map<String, DiveTypeEntity> diveTypesById = const {},
    Map<String, DiveRole> diveRolesById = const {},
    required EquipmentArrangement gearArrangement,
  }) => _pdf.exportDivesToPdf(
    dives,
    dates: dates,
    units: units,
    options: options,
    profiles: profiles,
    certifications: certifications,
    certificationCatalog: certificationCatalog,
    diver: diver,
    diverPhoto: diverPhoto,
    title: title,
    diveTypesById: diveTypesById,
    diveRolesById: diveRolesById,
    gearArrangement: gearArrangement,
  );

  Future<String?> saveDivesToPdfFile(
    List<Dive> dives, {
    required PdfDateFormatter dates,
    required UnitFormatter units,
    PdfExportOptions options = const PdfExportOptions(),
    String? title,
    Map<String, PdfProfileSeries>? profiles,
    List<Certification>? certifications,
    CertificationCatalog? certificationCatalog,
    Diver? diver,
    Uint8List? diverPhoto,
    Map<String, DiveTypeEntity> diveTypesById = const {},
    Map<String, DiveRole> diveRolesById = const {},
    required EquipmentArrangement gearArrangement,
  }) => _pdf.saveDivesToPdfFile(
    dives,
    dates: dates,
    units: units,
    options: options,
    profiles: profiles,
    certifications: certifications,
    certificationCatalog: certificationCatalog,
    diver: diver,
    diverPhoto: diverPhoto,
    title: title,
    diveTypesById: diveTypesById,
    diveRolesById: diveRolesById,
    gearArrangement: gearArrangement,
  );

  Future<String?> savePdfBytesToFile(List<int> bytes, String fileName) =>
      _pdf.savePdfBytesToFile(bytes, fileName);

  // ==================== Blender Invoice Export ====================

  Future<List<int>> generateBlenderInvoicePdfBytes(
    BlenderInvoiceExportData data, {
    PdfLocalization? localization,
  }) => _blenderInvoicePdf.generateBytes(data, localization: localization);

  Future<String> exportBlenderInvoiceToPdf(
    BlenderInvoiceExportData data, {
    Rect? sharePositionOrigin,
    PdfLocalization? localization,
  }) => _blenderInvoicePdf.exportToPdf(
    data,
    sharePositionOrigin: sharePositionOrigin,
    localization: localization,
  );

  List<int> generateBlenderInvoiceExcelBytes(BlenderInvoiceExportData data) =>
      _blenderInvoiceExcel.generateBytes(data);

  Future<String> exportBlenderInvoiceToExcel(
    BlenderInvoiceExportData data, {
    Rect? sharePositionOrigin,
  }) => _blenderInvoiceExcel.exportToExcel(
    data,
    sharePositionOrigin: sharePositionOrigin,
  );

  // ==================== PDF Course Export ====================

  Future<String> exportCourseTrainingLogToPdf(
    Course course,
    List<Dive> trainingDives, {
    required PdfDateFormatter dates,
    required UnitFormatter units,
    PdfLocalization? localization,
    CertificationCatalog? catalog,
  }) => _pdfCourse.exportCourseTrainingLogToPdf(
    course,
    trainingDives,
    dates: dates,
    units: units,
    localization: localization,
    catalog: catalog,
  );

  // ==================== Excel Export ====================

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
    Map<String, List<String>> componentNames = const {},
    List<ObservationExportRow> observationRows = const [],
    Map<String, DiveTypeEntity> diveTypesById = const {},
  }) => _excel.exportToExcel(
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
    componentNames: componentNames,
    observationRows: observationRows,
    diveTypesById: diveTypesById,
  );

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
    Map<String, List<String>> componentNames = const {},
    List<ObservationExportRow> observationRows = const [],
    Map<String, DiveTypeEntity> diveTypesById = const {},
  }) => _excel.generateExcelBytes(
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
    componentNames: componentNames,
    observationRows: observationRows,
    diveTypesById: diveTypesById,
  );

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
    Map<String, List<String>> componentNames = const {},
    List<ObservationExportRow> observationRows = const [],
    Map<String, DiveTypeEntity> diveTypesById = const {},
  }) => _excel.saveExcelToFile(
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
    componentNames: componentNames,
    observationRows: observationRows,
    diveTypesById: diveTypesById,
  );

  // ==================== Maintenance Log Export ====================

  Future<String> exportMaintenanceLog({
    required List<MaintenanceLogRow> rows,
    required DateFormatPreference dateFormat,
  }) => _maintenance.exportToExcel(rows: rows, dateFormat: dateFormat);

  Future<String?> saveMaintenanceLogToFile({
    required List<MaintenanceLogRow> rows,
    required DateFormatPreference dateFormat,
  }) => _maintenance.saveToFile(rows: rows, dateFormat: dateFormat);

  // ==================== Equipment Reports ====================

  Future<String> exportEquipmentInventory(
    InventoryReport report, {
    required InventoryReportOptions options,
    required ReportPrintSettings settings,
  }) => _equipmentInventory.exportToPdf(
    report,
    options: options,
    settings: settings,
  );

  Future<String?> saveEquipmentInventoryToFile(
    InventoryReport report, {
    required InventoryReportOptions options,
    required ReportPrintSettings settings,
  }) => _equipmentInventory.saveToFile(
    report,
    options: options,
    settings: settings,
  );

  Future<String> exportServiceReport(
    ServiceReport report, {
    required ServiceReportOptions options,
    required ReportPrintSettings settings,
  }) =>
      _serviceReport.exportToPdf(report, options: options, settings: settings);

  Future<String?> saveServiceReportToFile(
    ServiceReport report, {
    required ServiceReportOptions options,
    required ReportPrintSettings settings,
  }) => _serviceReport.saveToFile(report, options: options, settings: settings);

  // ==================== KML Export ====================

  Future<(String, int)> exportToKml({
    required List<DiveSite> sites,
    required List<Dive> dives,
    required DepthUnit depthUnit,
    required DateFormatPreference dateFormat,
  }) => _kml.exportToKml(
    sites: sites,
    dives: dives,
    depthUnit: depthUnit,
    dateFormat: dateFormat,
  );

  Future<(String, int)> generateKmlContent({
    required List<DiveSite> sites,
    required List<Dive> dives,
    required DepthUnit depthUnit,
    required DateFormatPreference dateFormat,
  }) => _kml.generateKmlContent(
    sites: sites,
    dives: dives,
    depthUnit: depthUnit,
    dateFormat: dateFormat,
  );

  Future<(String?, int)> saveKmlToFile({
    required List<DiveSite> sites,
    required List<Dive> dives,
    required DepthUnit depthUnit,
    required DateFormatPreference dateFormat,
  }) => _kml.saveKmlToFile(
    sites: sites,
    dives: dives,
    depthUnit: depthUnit,
    dateFormat: dateFormat,
  );

  // ==================== UDDF Export ====================

  Future<String> exportDivesToUddf(
    List<Dive> dives, {
    List<DiveSite>? sites,
    Map<String, DiveTankPressureExport>? diveTankPressures,
    List<DiveSourceExport>? dataSources,
    CertificationCatalog? certificationCatalog,
    UddfDivesExtras extras = const UddfDivesExtras.empty(),
    UddfExportOptions options = const UddfExportOptions(),
    // Each run of dives' samples, tank pressures and sources, read as the
    // file is written instead of from the lists above (issue #4249).
    UddfDiveChunkLoader? loadDiveChunk,
  }) => _uddf.exportDivesToUddf(
    dives,
    sites: sites,
    diveTankPressures: diveTankPressures,
    dataSources: dataSources,
    certificationCatalog: certificationCatalog,
    extras: extras,
    options: options,
    loadDiveChunk: loadDiveChunk,
  );

  Future<String?> saveDivesToUddfFile(
    List<Dive> dives, {
    List<DiveSite>? sites,
    Map<String, DiveTankPressureExport>? diveTankPressures,
    List<DiveSourceExport>? dataSources,
    CertificationCatalog? certificationCatalog,
    UddfDivesExtras extras = const UddfDivesExtras.empty(),
    UddfExportOptions options = const UddfExportOptions(),
    // Each run of dives' samples, tank pressures and sources, read as the
    // file is written instead of from the lists above (issue #4249).
    UddfDiveChunkLoader? loadDiveChunk,
  }) => _uddf.saveDivesToUddfFile(
    dives,
    sites: sites,
    diveTankPressures: diveTankPressures,
    dataSources: dataSources,
    certificationCatalog: certificationCatalog,
    extras: extras,
    options: options,
    loadDiveChunk: loadDiveChunk,
  );

  Future<String> exportAllDataToUddf({
    required List<Dive> dives,
    List<DiveSite>? sites,
    List<EquipmentItem>? equipment,
    List<Buddy>? buddies,
    List<Certification>? certifications,
    CurrencyBackupData currency = const CurrencyBackupData(),
    CertificationCatalog? certificationCatalog,
    List<DiveCenter>? diveCenters,
    List<Species>? species,
    List<ServiceRecord>? serviceRecords,
    List<EquipmentObservation>? observations,
    List<CylinderFill>? fills,
    List<ServiceKind>? serviceKinds,
    Map<String, List<ServiceSchedule>> serviceSchedulesByItem = const {},
    Map<String, String>? settings,
    Map<String, List<BuddyWithRole>>? diveBuddies,
    Diver? owner,
    List<Trip>? trips,
    List<Tag>? tags,
    Map<String, List<Tag>>? diveTags,
    List<DiveTypeEntity>? customDiveTypes,
    List<SiteTypeEntity>? customSiteTypes,
    List<SiteTypeDiveTypeLink>? siteTypeDiveTypeLinks,
    Map<String, List<String>> siteTypeIdsBySite = const {},
    Map<String, List<String>> siteTagIdsBySite = const {},
    // Each exported site's own features (issue #2200).
    Map<String, List<SiteFeature>> siteFeaturesBySite = const {},
    // Each exported item's tag ids (issue #1942).
    Map<String, List<String>> equipmentTagIdsByItem = const {},
    List<DiveRole>? customDiveRoles,
    List<DiveComputer>? diveComputers,
    Map<String, List<ProfileEvent>>? diveProfileEvents,
    Map<String, List<DiveWeight>>? diveWeights,
    List<EquipmentSet>? equipmentSets,
    List<EquipmentComponent>? components,
    List<Course>? courses,
    Map<String, List<GasSwitchWithTank>>? diveGasSwitches,
    Map<String, DiveTankPressureExport>? diveTankPressures,
    List<DiveSourceExport>? dataSources,
    UddfExportOptions options = const UddfExportOptions(),
    // Each run of dives' samples, tank pressures and sources, read as the
    // backup is written instead of from the lists above (issue #4249).
    UddfDiveChunkLoader? loadDiveChunk,
  }) => _uddfFull.exportAllDataToUddf(
    dives: dives,
    sites: sites,
    equipment: equipment,
    buddies: buddies,
    certifications: certifications,
    currency: currency,
    certificationCatalog: certificationCatalog,
    diveCenters: diveCenters,
    species: species,
    serviceRecords: serviceRecords,
    observations: observations,
    fills: fills,
    serviceKinds: serviceKinds,
    serviceSchedulesByItem: serviceSchedulesByItem,
    settings: settings,
    diveBuddies: diveBuddies,
    owner: owner,
    trips: trips,
    tags: tags,
    diveTags: diveTags,
    customDiveTypes: customDiveTypes,
    customSiteTypes: customSiteTypes,
    siteTypeDiveTypeLinks: siteTypeDiveTypeLinks,
    siteTypeIdsBySite: siteTypeIdsBySite,
    siteTagIdsBySite: siteTagIdsBySite,
    siteFeaturesBySite: siteFeaturesBySite,
    equipmentTagIdsByItem: equipmentTagIdsByItem,
    customDiveRoles: customDiveRoles,
    diveComputers: diveComputers,
    diveProfileEvents: diveProfileEvents,
    diveWeights: diveWeights,
    equipmentSets: equipmentSets,
    components: components,
    courses: courses,
    diveGasSwitches: diveGasSwitches,
    diveTankPressures: diveTankPressures,
    dataSources: dataSources,
    options: options,
    loadDiveChunk: loadDiveChunk,
  );

  Future<String?> saveAllDataToUddfFile({
    required List<Dive> dives,
    List<DiveSite>? sites,
    List<EquipmentItem>? equipment,
    List<Buddy>? buddies,
    List<Certification>? certifications,
    CurrencyBackupData currency = const CurrencyBackupData(),
    CertificationCatalog? certificationCatalog,
    List<DiveCenter>? diveCenters,
    List<Species>? species,
    List<ServiceRecord>? serviceRecords,
    List<EquipmentObservation>? observations,
    List<CylinderFill>? fills,
    List<ServiceKind>? serviceKinds,
    Map<String, List<ServiceSchedule>> serviceSchedulesByItem = const {},
    Map<String, String>? settings,
    Map<String, List<BuddyWithRole>>? diveBuddies,
    Diver? owner,
    List<Trip>? trips,
    List<Tag>? tags,
    Map<String, List<Tag>>? diveTags,
    List<DiveTypeEntity>? customDiveTypes,
    List<SiteTypeEntity>? customSiteTypes,
    List<SiteTypeDiveTypeLink>? siteTypeDiveTypeLinks,
    Map<String, List<String>> siteTypeIdsBySite = const {},
    Map<String, List<String>> siteTagIdsBySite = const {},
    // Each exported site's own features (issue #2200).
    Map<String, List<SiteFeature>> siteFeaturesBySite = const {},
    // Each exported item's tag ids (issue #1942).
    Map<String, List<String>> equipmentTagIdsByItem = const {},
    List<DiveRole>? customDiveRoles,
    List<DiveComputer>? diveComputers,
    Map<String, List<ProfileEvent>>? diveProfileEvents,
    Map<String, List<DiveWeight>>? diveWeights,
    List<EquipmentSet>? equipmentSets,
    List<EquipmentComponent>? components,
    List<Course>? courses,
    Map<String, List<GasSwitchWithTank>>? diveGasSwitches,
    Map<String, DiveTankPressureExport>? diveTankPressures,
    List<DiveSourceExport>? dataSources,
    UddfExportOptions options = const UddfExportOptions(),
    // Each run of dives' samples, tank pressures and sources, read as the
    // backup is written instead of from the lists above (issue #4249).
    UddfDiveChunkLoader? loadDiveChunk,
  }) => _uddfFull.saveAllDataToUddfFile(
    dives: dives,
    sites: sites,
    equipment: equipment,
    buddies: buddies,
    certifications: certifications,
    currency: currency,
    certificationCatalog: certificationCatalog,
    diveCenters: diveCenters,
    species: species,
    serviceRecords: serviceRecords,
    observations: observations,
    fills: fills,
    serviceKinds: serviceKinds,
    serviceSchedulesByItem: serviceSchedulesByItem,
    settings: settings,
    diveBuddies: diveBuddies,
    owner: owner,
    trips: trips,
    tags: tags,
    diveTags: diveTags,
    customDiveTypes: customDiveTypes,
    customSiteTypes: customSiteTypes,
    siteTypeDiveTypeLinks: siteTypeDiveTypeLinks,
    siteTypeIdsBySite: siteTypeIdsBySite,
    siteTagIdsBySite: siteTagIdsBySite,
    siteFeaturesBySite: siteFeaturesBySite,
    equipmentTagIdsByItem: equipmentTagIdsByItem,
    customDiveRoles: customDiveRoles,
    diveComputers: diveComputers,
    diveProfileEvents: diveProfileEvents,
    diveWeights: diveWeights,
    equipmentSets: equipmentSets,
    components: components,
    courses: courses,
    diveGasSwitches: diveGasSwitches,
    diveTankPressures: diveTankPressures,
    dataSources: dataSources,
    options: options,
    loadDiveChunk: loadDiveChunk,
  );

  // ==================== UDDF Import ====================

  Future<UddfImportResult> importAllDataFromUddf(String uddfContent) =>
      _uddfFullImport.importAllDataFromUddf(uddfContent);

  // ==================== File Utilities ====================

  Future<String> getExportFilePath(String fileName) =>
      file_utils.getExportFilePath(fileName);

  Future<String> exportImageAsPng(
    List<int> pngBytes,
    String fileName, {
    Rect? sharePositionOrigin,
  }) => file_utils.exportImageAsPng(
    pngBytes,
    fileName,
    sharePositionOrigin: sharePositionOrigin,
  );

  Future<String> saveImageToPhotos(List<int> pngBytes, String fileName) =>
      file_utils.saveImageToPhotos(pngBytes, fileName);

  Future<String?> saveImageToFile(List<int> pngBytes, String fileName) =>
      file_utils.saveImageToFile(pngBytes, fileName);

  Future<String> sharePdfBytes(
    List<int> pdfBytes,
    String fileName, {
    Rect? sharePositionOrigin,
  }) => file_utils.sharePdfBytes(
    pdfBytes,
    fileName,
    sharePositionOrigin: sharePositionOrigin,
  );

  Future<String?> savePdfToFile(List<int> pdfBytes, String fileName) =>
      file_utils.savePdfToFile(pdfBytes, fileName);
}
