import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';
import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/core/services/pdf_templates/pdf_profile_series.dart';
import 'package:submersion/core/utils/elapsed_duration_format.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/services/pdf_templates/pdf_fonts.dart';
import 'package:submersion/core/services/pdf_templates/pdf_shared_components.dart';
import 'package:submersion/core/services/pdf_templates/pdf_template_builder.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/dive_log/presentation/formatters/visibility_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/core/services/pdf_templates/pdf_notes_markdown.dart';

/// NAUI-style PDF template mimicking NAUI logbook format.
///
/// Uses NAUI's green/teal color scheme with emphasis on dive planning
/// data and decompression information. Displays 4 dives per page.
class PdfTemplateNaui extends PdfTemplateBuilder {
  // NAUI brand colors
  static const _nauiGreen = PdfColor.fromInt(0xFF006B5A);
  static const _nauiLightGreen = PdfColor.fromInt(0xFFE6F2F0);

  @override
  PdfTemplate get templateType => PdfTemplate.nauiStyle;

  @override
  Future<List<int>> buildPdf({
    required List<Dive> dives,
    required PdfPageSize pageSize,
    required PdfDateFormatter dates,
    required UnitFormatter units,
    Map<String, Map<String, String>> annotationTimesByDive = const {},
    String? title,
    Map<String, List<Signature>>? diveSignatures,
    List<Certification>? certifications,
    CertificationCatalog? certificationCatalog,
    Diver? diver,
    // Accepted for the shared builder contract; this template does not chart
    // profiles, show a portrait, or offer verification areas.
    Map<String, PdfProfileSeries>? profiles,
    Uint8List? diverPhoto,
    bool includeVerificationAreas = false,
    bool printCenterStamps = false,
    EquipmentArrangement gearArrangement = EquipmentArrangement.defaults,
    Map<String, DiveTypeEntity> diveTypesById = const {},
    Map<String, DiveRole> diveRolesById = const {},
    Map<String, String> equipmentSetNamesById = const {},
    DateTime? generatedAt,
    PdfLocalization? localization,
  }) async {
    final stamp = generatedAt ?? DateTime.now();
    final loc = localization ?? PdfLocalization.english();
    final l10n = loc.l10n;
    final documentTitle = title ?? l10n.settings_export_pdfDocumentTitle;
    final pdf = pw.Document(theme: await PdfFonts.instance.themeFor(loc));
    final pageFormat = getPageFormat(pageSize);

    // Cover page
    pdf.addPage(
      pw.Page(
        pageFormat: pageFormat,
        textDirection: loc.textDirection,
        build: (context) => _buildCoverPage(
          title: documentTitle,
          diveCount: dives.length,
          dates: dates,
          l10n: l10n,
          generatedAt: stamp,
          units: units,
          diver: diver,
          dives: dives,
        ),
      ),
    );

    // Certification cards page - highlight NAUI certs
    if (certifications != null && certifications.isNotEmpty) {
      pdf.addPage(
        pw.MultiPage(
          pageFormat: pageFormat,
          margin: const pw.EdgeInsets.all(32),
          textDirection: loc.textDirection,
          build: (context) => PdfSharedComponents.buildCertificationCardsBody(
            certifications: certifications,
            certificationCatalog: certificationCatalog,
            dates: dates,
            l10n: l10n,
            diver: diver,
            highlightAgency: 'naui',
            accentColor: _nauiGreen,
          ),
        ),
      );
    }

    // Dive log pages (4 dives per page)
    const divesPerPage = 4;
    for (var i = 0; i < dives.length; i += divesPerPage) {
      final pageDives = dives.skip(i).take(divesPerPage).toList();

      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: const pw.EdgeInsets.all(24),
          textDirection: loc.textDirection,
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Page header
              _buildPageHeader(diver: diver, l10n: l10n),
              pw.SizedBox(height: 8),
              // Dive entries
              ...pageDives.expand(
                (dive) => [
                  _buildNauiDiveEntry(
                    annotationTimes: annotationTimesByDive[dive.id] ?? const {},
                    dive,
                    dates: dates,
                    units: units,
                    l10n: l10n,
                    signatures: diveSignatures?[dive.id],
                  ),
                  pw.SizedBox(height: 8),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return await pdf.save();
  }

  pw.Widget _buildCoverPage({
    required String title,
    required int diveCount,
    required PdfDateFormatter dates,
    required DateTime generatedAt,
    required UnitFormatter units,
    required AppLocalizations l10n,
    Diver? diver,
    required List<Dive> dives,
  }) {
    // Summary stats come from the shared helpers so this cover page cannot
    // disagree with the summary the other templates print.
    final totalRuntime = pdfTotalRuntime(dives);
    final maxDepth = pdfMaxDepth(dives);

    return pw.Center(
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          // NAUI-style header
          pw.Container(
            width: 280,
            padding: const pw.EdgeInsets.all(30),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _nauiGreen, width: 3),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              children: [
                pw.Text(
                  'NAUI',
                  style: const pw.TextStyle(
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 6,
                    color: _nauiGreen,
                  ),
                ),
                pw.SizedBox(height: 8),
                pw.Text(
                  l10n.pdf_diveLogBanner,
                  style: const pw.TextStyle(
                    fontSize: 32,
                    fontWeight: pw.FontWeight.bold,
                    color: _nauiGreen,
                  ),
                ),
                pw.SizedBox(height: 16),
                pw.Divider(color: _nauiGreen, thickness: 1),
                pw.SizedBox(height: 16),
                if (diver != null) ...[
                  pw.Text(diver.name, style: const pw.TextStyle(fontSize: 18)),
                  pw.SizedBox(height: 8),
                ],
              ],
            ),
          ),
          pw.SizedBox(height: 30),
          // Stats boxes
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              _buildStatBox('$diveCount', l10n.pdf_statDives),
              pw.SizedBox(width: 20),
              _buildStatBox(
                '${totalRuntime.inHours}:${(totalRuntime.inMinutes % 60).toString().padLeft(2, '0')}',
                l10n.pdf_statHours,
              ),
              pw.SizedBox(width: 20),
              _buildStatBox(
                units.formatDepth(maxDepth, decimals: 0),
                l10n.pdf_maxDepth,
              ),
            ],
          ),
          pw.Spacer(),
          pw.Text(
            l10n.pdf_generated(dates.dateTime(generatedAt)),
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey500),
          ),
          pw.SizedBox(height: 20),
        ],
      ),
    );
  }

  pw.Widget _buildStatBox(String value, String label) {
    return pw.Container(
      width: 80,
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: _nauiLightGreen,
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        children: [
          pw.Text(
            value,
            style: const pw.TextStyle(
              fontSize: 18,
              fontWeight: pw.FontWeight.bold,
              color: _nauiGreen,
            ),
          ),
          pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildPageHeader({Diver? diver, required AppLocalizations l10n}) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      color: _nauiGreen,
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            l10n.pdf_nauiDiveLogBanner,
            style: const pw.TextStyle(
              fontSize: 12,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
          ),
          if (diver != null)
            pw.Text(
              diver.name,
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.white),
            ),
        ],
      ),
    );
  }

  pw.Widget _buildNauiDiveEntry(
    Dive dive, {
    required PdfDateFormatter dates,
    required UnitFormatter units,
    required AppLocalizations l10n,
    List<Signature>? signatures,
    Map<String, String> annotationTimes = const {},
  }) {
    // The dive's gas is its first breathing cylinder's, never a suit
    // inflation bottle's (issue #4243).
    final tank = dive.breathingTanks.firstOrNull;
    final selfSignature = signatures
        ?.where((s) => s.isSelfSignature)
        .firstOrNull;

    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _nauiGreen),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          // Header with dive number
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            color: _nauiLightGreen,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  l10n
                      .pdf_diveNumber('${dive.diveNumber ?? '-'}')
                      .toUpperCase(),
                  style: const pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                    color: _nauiGreen,
                  ),
                ),
                pw.Text(
                  dates.dateTime(dive.dateTime),
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ],
            ),
          ),
          // Content
          pw.Padding(
            padding: const pw.EdgeInsets.all(8),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                // Left column - Dive Planning Data
                pw.Expanded(
                  flex: 3,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      // Site
                      pw.Text(
                        dive.site?.name ?? l10n.pdf_unknownSite,
                        style: const pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      // Planning section
                      pw.Container(
                        padding: const pw.EdgeInsets.all(4),
                        decoration: pw.BoxDecoration(
                          color: PdfColors.grey50,
                          borderRadius: pw.BorderRadius.circular(2),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              l10n.pdf_diveDataHeading,
                              style: const pw.TextStyle(
                                fontSize: 7,
                                fontWeight: pw.FontWeight.bold,
                                color: _nauiGreen,
                              ),
                            ),
                            pw.SizedBox(height: 2),
                            pw.Row(
                              children: [
                                _buildNauiField(
                                  l10n.pdf_columnDepth,
                                  units.formatDepth(dive.maxDepth),
                                ),
                                _buildNauiField(
                                  l10n.pdf_avgShort,
                                  units.formatDepth(dive.avgDepth),
                                ),
                                _buildNauiField(
                                  l10n.pdf_columnTime,
                                  pdfDiveDurationCompact(dive, l10n),
                                ),
                              ],
                            ),
                            pw.SizedBox(height: 2),
                            pw.Row(
                              children: [
                                if (tank != null) ...[
                                  _buildNauiField(
                                    l10n.pdf_gas,
                                    tank.gasMix.localizedName(l10n),
                                  ),
                                  _buildNauiField(
                                    l10n.pdf_pressureStart,
                                    units.formatPressure(tank.startPressure),
                                  ),
                                  _buildNauiField(
                                    l10n.pdf_pressureEnd,
                                    units.formatPressure(tank.endPressure),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      // Conditions
                      pw.Row(
                        children: [
                          _buildNauiField(
                            l10n.pdf_columnTemp,
                            units.formatTemperature(dive.waterTemp),
                          ),
                          _buildNauiField(
                            l10n.pdf_visibilityShort,
                            // Measured distance from v144, a band-picked
                            // range (issue #3226), else the bucket label.
                            formatDiveVisibilityPlain(
                                  meters: dive.visibilityMeters,
                                  range: dive.visibilityRange,
                                  legacy: dive.visibility,
                                  l10n: l10n,
                                  units: units,
                                ) ??
                                '-',
                          ),
                          if (dive.currentStrength != null)
                            _buildNauiField(
                              l10n.pdf_current,
                              dive.currentStrength!.localizedName(l10n),
                            ),
                        ],
                      ),
                      // Surface interval if present
                      if (dive.surfaceInterval != null) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          l10n.pdf_surfaceIntervalSpan(
                            formatElapsed(l10n, dive.surfaceInterval!),
                          ),
                          style: const pw.TextStyle(
                            fontSize: 8,
                            color: PdfColors.grey600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                pw.SizedBox(width: 8),
                // Right column - Verification
                pw.Expanded(
                  flex: 2,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Container(
                        width: double.infinity,
                        padding: const pw.EdgeInsets.all(4),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: PdfColors.grey300),
                          borderRadius: pw.BorderRadius.circular(2),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              l10n.pdf_verificationHeading,
                              style: const pw.TextStyle(
                                fontSize: 7,
                                fontWeight: pw.FontWeight.bold,
                                color: _nauiGreen,
                              ),
                            ),
                            pw.SizedBox(height: 4),
                            _buildVerificationLine(
                              l10n.pdf_signerInstructor,
                              signatures
                                  ?.where((s) => s.isInstructorSignature)
                                  .firstOrNull,
                            ),
                            pw.SizedBox(height: 2),
                            _buildVerificationLine(
                              'NAUI #',
                              null,
                              placeholder: true,
                            ),
                            pw.SizedBox(height: 2),
                            _buildVerificationLine(
                              l10n.pdf_signerBuddy,
                              signatures
                                  ?.where((s) => s.isBuddySignature)
                                  .firstOrNull,
                            ),
                            // Only once the diver signed their own dive
                            // (issue #6303).
                            if (selfSignature != null) ...[
                              pw.SizedBox(height: 2),
                              _buildVerificationLine(
                                l10n.pdf_signerDiver,
                                selfSignature,
                              ),
                            ],
                          ],
                        ),
                      ),
                      // Notes
                      if (dive.notes.isNotEmpty) ...[
                        pw.SizedBox(height: 4),
                        notesMarkdownPdfInline(
                          dive.notes,
                          style: const pw.TextStyle(
                            fontSize: 7,
                            color: PdfColors.grey700,
                          ),
                          maxLines: 2,
                          annotationTimes: annotationTimes,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildNauiField(String label, String value) {
    return pw.Expanded(
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 6, color: PdfColors.grey600),
          ),
          pw.Text(value, style: const pw.TextStyle(fontSize: 8)),
        ],
      ),
    );
  }

  pw.Widget _buildVerificationLine(
    String label,
    Signature? signature, {
    bool placeholder = false,
  }) {
    return pw.Row(
      children: [
        pw.SizedBox(
          width: 50,
          child: pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600),
          ),
        ),
        pw.Expanded(
          child: pw.Container(
            height: 14,
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
              ),
            ),
            child: signature?.hasImage == true
                ? pw.Image(
                    pw.MemoryImage(signature!.imageData!),
                    fit: pw.BoxFit.contain,
                    height: 12,
                  )
                : placeholder
                ? pw.Text('', style: const pw.TextStyle(fontSize: 7))
                : signature != null
                ? pw.Text(
                    signature.signerName,
                    style: const pw.TextStyle(fontSize: 7),
                  )
                : pw.SizedBox(),
          ),
        ),
      ],
    );
  }
}
