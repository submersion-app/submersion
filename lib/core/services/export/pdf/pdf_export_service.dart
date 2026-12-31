import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:submersion/core/services/export/shared/export_file_name.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/features/dive_log/data/services/dive_sightings_hydration.dart';
import 'package:submersion/features/dive_log/data/services/dive_surface_interval_hydration.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';
import 'package:submersion/core/services/export/pdf/pdf_annotation_times.dart';
import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/core/services/pdf_templates/pdf_fonts.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/services/pdf_templates/pdf_template_builder.dart';
import 'package:submersion/core/services/pdf_templates/pdf_profile_series.dart';
import 'package:submersion/core/services/pdf_templates/pdf_template_factory.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/signatures/data/services/signature_storage_service.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/core/services/pdf_templates/pdf_notes_markdown.dart';

/// Handles PDF export for dive logbooks and trip reports.
class PdfExportService {
  /// [templateFor] picks the builder for a template; tests pass one that
  /// records what it was handed. [now] is the clock a logbook export is
  /// stamped with, injectable so tests can pin it (#2446).
  PdfExportService({
    PdfTemplateBuilder Function(PdfTemplate)? templateFor,
    DateTime Function()? now,
  }) : _templateFor = templateFor ?? PdfTemplateFactory().getBuilder,
       _now = now ?? DateTime.now;

  final PdfTemplateBuilder Function(PdfTemplate) _templateFor;
  final DateTime Function() _now;

  /// File names stay ISO no matter what the diver reads in the document, so a
  /// folder of exports still sorts chronologically (#964).
  static final _fileNameDate = DateFormat('yyyy-MM-dd');

  // ==================== Trip PDF ====================

  /// Export trip with dives to PDF, in [localization]'s language (#2252).
  /// Null prints English.
  Future<String> exportTripToPdf(
    Trip trip,
    List<Dive> dives, {
    required PdfDateFormatter dates,
    required UnitFormatter units,
    TripWithStats? stats,
    PdfLocalization? localization,
    Rect? sharePositionOrigin,
  }) async {
    final loc = localization ?? PdfLocalization.english();
    final l10n = loc.l10n;
    // Month names and AM/PM in the report's language (#2252).
    final localDates = dates.inLanguage(loc.languageCode);
    // Roboto, not the built-in Helvetica: Helvetica stops at U+00FF, so a
    // translated label such as Hungarian "Időtartam" would print boxes.
    await PdfFonts.instance.initialize();
    final pdf = pw.Document(theme: await PdfFonts.instance.themeFor(loc));
    final annotationTimesByDive = await annotationTimesForPdf(dives);

    // Title page
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        textDirection: loc.textDirection,
        build: (context) => pw.Center(
          child: pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.Text(
                trip.name,
                style: const pw.TextStyle(
                  fontSize: 36,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 20),
              pw.Text(switch ((trip.startDate, trip.endDate)) {
                (final start?, final end?) =>
                  '${localDates.date(start)} - ${localDates.date(end)}',
                // A trip not dated yet (issue #5287).
                _ => l10n.trips_list_datesNotSet,
              }, style: const pw.TextStyle(fontSize: 18)),
              if (trip.location != null) ...[
                pw.SizedBox(height: 10),
                pw.Text(
                  trip.location!,
                  style: const pw.TextStyle(fontSize: 16),
                ),
              ],
              if (trip.resortName != null) ...[
                pw.SizedBox(height: 10),
                pw.Text(
                  l10n.pdf_labelValue(l10n.pdf_resort, trip.resortName!),
                  style: const pw.TextStyle(fontSize: 14),
                ),
              ],
              if (trip.liveaboardName != null) ...[
                pw.SizedBox(height: 10),
                pw.Text(
                  l10n.pdf_labelValue(
                    l10n.pdf_liveaboard,
                    trip.liveaboardName!,
                  ),
                  style: const pw.TextStyle(fontSize: 14),
                ),
              ],
              pw.SizedBox(height: 30),
              pw.Text(
                l10n.pdf_coverDiveCount(dives.length),
                style: const pw.TextStyle(
                  fontSize: 24,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              if (stats != null) ...[
                pw.SizedBox(height: 10),
                pw.Text(
                  l10n.pdf_labelValue(
                    // The report lists every trip entry, but statistics omit
                    // excluded dives, plans and drafts.
                    stats.diveCount == dives.length
                        ? l10n.pdf_totalRuntime
                        : '${l10n.pdf_totalRuntime} (${l10n.pdf_coverDiveCount(stats.diveCount)})',
                    stats.formattedRuntime,
                  ),
                  style: const pw.TextStyle(fontSize: 14),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    // Dive pages. A MultiPage, not a fixed pw.Page, so long notes continue
    // onto another sheet instead of being dropped from the export.
    for (final dive in dives) {
      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          textDirection: loc.textDirection,
          build: (context) => [
            pw.Text(
              l10n.pdf_tripDiveTitle('${dive.diveNumber ?? ""}'),
              style: const pw.TextStyle(
                fontSize: 24,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 10),
            pw.Text(
              l10n.pdf_labelValue(
                l10n.pdf_date,
                localDates.dateTime(dive.dateTime),
              ),
            ),
            if (dive.site != null)
              pw.Text(l10n.pdf_labelValue(l10n.pdf_site, dive.site!.name)),
            pw.SizedBox(height: 10),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                if (dive.maxDepth != null)
                  pw.Text(
                    l10n.pdf_labelValue(
                      l10n.pdf_maxDepth,
                      units.formatDepth(dive.maxDepth),
                    ),
                  ),
                if (dive.measuredRuntime != null)
                  pw.Text(
                    l10n.pdf_labelValue(
                      l10n.pdf_duration,
                      l10n.pdf_minutes('${dive.measuredRuntime!.inMinutes}'),
                    ),
                  ),
              ],
            ),
            if (dive.waterTemp != null)
              pw.Text(
                l10n.pdf_labelValue(
                  l10n.pdf_waterTemp,
                  units.formatTemperature(dive.waterTemp),
                ),
              ),
            if (dive.notes.isNotEmpty) ...[
              pw.SizedBox(height: 10),
              pw.Text(l10n.pdf_notesLabel),
              // One widget per block, each able to break across sheets.
              // 12 pt, the theme size the plain notes text used.
              ...notesMarkdownPdfBlocks(
                dive.notes,
                style: const pw.TextStyle(fontSize: 12),
                annotationTimes: annotationTimesByDive[dive.id] ?? const {},
              ),
            ],
          ],
        ),
      );
    }

    final bytes = await pdf.save();
    return saveAndShareFileBytes(
      bytes,
      tripPdfFileName(trip.name),
      'application/pdf',
      sharePositionOrigin: sharePositionOrigin,
    );
  }

  // ==================== Dive Logbook PDF ====================

  /// Generate PDF dive logbook bytes without sharing.
  ///
  /// Routes through [PdfTemplateFactory] like the Transfer page export does,
  /// so the dive-list bulk export and the single-dive export produce the same
  /// document the diver picked. This replaced a duplicated copy of the old
  /// layout that hardcoded A4 and shipped without a Unicode font theme.
  ///
  /// The gear follows [gearArrangement], the active diver's own (#1486,
  /// #1576, #3748): callers resolve it with `resolveEquipmentArrangement`,
  /// since it lives in the diver's settings rather than anywhere this
  /// service can read.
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
  }) async {
    // The detailed logbook prints marine life, which the dive list does not
    // load (issue #4337 follow-up).
    final withSightings = options.template == PdfTemplate.detailed
        ? await hydrateMarineSightings(dives)
        : dives;
    // A dive carries only a stored surface interval; the templates that
    // print one show the gap the dive page shows (issue #5999 follow-up).
    final exported = options.template.printsSurfaceInterval
        ? await hydrateSurfaceIntervals(withSightings)
        : withSightings;
    final diveSignatures = await SignatureStorageService()
        .getSignaturesForDives([for (final dive in exported) dive.id]);

    // The legacy builder never did this, so accented site names were dropped.
    await PdfFonts.instance.initialize();

    // Names the sets a dive's gear came from (#2031), read here for the same
    // reason as the arrangement above.
    final equipmentSetNamesById = await equipmentSetNamesOrEmpty(
      EquipmentSetRepository(),
    );

    // Read once, so the cover's stamp and the file name show the same moment.
    final generatedAt = _now();

    final builder = _templateFor(options.template);
    final annotationTimesByDive = await annotationTimesForPdf(exported);
    // The language picked in the export sheet (#2252). A null title lets the
    // template head the document in that language, and dates name months in
    // it too.
    final localization = PdfLocalization.forLanguageCode(options.languageCode);
    final pdfBytes = await builder.buildPdf(
      generatedAt: generatedAt,
      gearArrangement: gearArrangement,
      equipmentSetNamesById: equipmentSetNamesById,
      dives: exported,
      pageSize: options.pageSize,
      dates: dates.inLanguage(localization.languageCode),
      units: units,
      annotationTimesByDive: annotationTimesByDive,
      title: title,
      diveSignatures: diveSignatures.isNotEmpty ? diveSignatures : null,
      profiles: profiles,
      // Only honored when the diver asked for the cards, matching the
      // settings export path.
      certifications: options.includeCertificationCards ? certifications : null,
      certificationCatalog: certificationCatalog,
      diver: diver,
      diverPhoto: diverPhoto,
      includeVerificationAreas: options.includeVerificationAreas,
      printCenterStamps: options.printCenterStamps,
      diveTypesById: diveTypesById,
      diveRolesById: diveRolesById,
      localization: localization,
    );

    final fileName =
        'dive_logbook_${options.template.name}_'
        '${_fileNameDate.format(generatedAt)}.pdf';
    return (bytes: pdfBytes, fileName: fileName);
  }

  /// Generate PDF dive logbook and share via system share sheet.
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
  }) async {
    final result = await generateDivePdfBytes(
      dives,
      dates: dates,
      units: units,
      options: options,
      title: title,
      profiles: profiles,
      certifications: certifications,
      certificationCatalog: certificationCatalog,
      diver: diver,
      diverPhoto: diverPhoto,
      diveTypesById: diveTypesById,
      diveRolesById: diveRolesById,
      gearArrangement: gearArrangement,
    );
    return saveAndShareFileBytes(
      result.bytes,
      result.fileName,
      'application/pdf',
    );
  }

  /// Save PDF logbook to a user-selected location.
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
  }) async {
    final result = await generateDivePdfBytes(
      dives,
      dates: dates,
      units: units,
      options: options,
      title: title,
      profiles: profiles,
      certifications: certifications,
      certificationCatalog: certificationCatalog,
      diver: diver,
      diverPhoto: diverPhoto,
      diveTypesById: diveTypesById,
      diveRolesById: diveRolesById,
      gearArrangement: gearArrangement,
    );
    return savePdfBytesToFile(result.bytes, result.fileName);
  }

  /// Save already-built PDF bytes to a user-selected location.
  ///
  /// Used by the template-aware export path so the save-to-file flow honors
  /// the selected detail level instead of falling back to the legacy
  /// single-layout builder (#644).
  Future<String?> savePdfBytesToFile(List<int> bytes, String fileName) async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.export);
    final saveResult = await FilePicker.saveFile(
      dialogTitle: 'Save PDF File',
      fileName: fileName,
      type: FileType.custom,
      bytes: Uint8List.fromList(bytes),
      mimeType: 'application/pdf',
    );

    if (saveResult == null) return null;
    return savedFileLocation(saveResult);
  }
}

/// `trip_<trip>.pdf`, the trip name as a [fileNameSegment].
String tripPdfFileName(String tripName) =>
    exportFileName(['trip', fileNameSegment(tripName)], 'pdf');
