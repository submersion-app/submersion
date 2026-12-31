import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/core/services/pdf_templates/pdf_stamp.dart';
import 'package:submersion/core/services/pdf_templates/pdf_stamp_placement.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/certifications/domain/certification_title.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';

/// Minutes string for a logbook Duration field (#644).
///
/// Uses [Dive.measuredRuntime] (runtime, then exit-entry, then profile), never
/// bottomTime: the logbook Duration must show the total dive duration, which
/// bottom time understates.
String pdfDiveDurationMinutes(Dive dive) =>
    '${dive.measuredRuntime?.inMinutes ?? '-'}';

/// [pdfDiveDurationMinutes] with its unit, for a template's Time field, or a
/// bare dash when no runtime is known: a dash takes no unit.
String pdfDiveDurationCompact(Dive dive, AppLocalizations l10n) {
  final minutes = dive.measuredRuntime?.inMinutes;
  return minutes == null ? '-' : l10n.pdf_minutesCompact('$minutes');
}

/// Sum of measured runtimes for summary and total rows (#644, #3304).
Duration pdfTotalRuntime(List<Dive> dives) => dives.fold<Duration>(
  Duration.zero,
  (sum, d) => sum + (d.measuredRuntime ?? Duration.zero),
);

/// Deepest recorded depth in meters, or 0 when no dive records one.
///
/// Shared so the summary page and the templates that print their own stat
/// boxes cannot drift apart on what "max depth" means.
double pdfMaxDepth(List<Dive> dives) => dives
    .where((d) => d.maxDepth != null)
    .map((d) => d.maxDepth!)
    .fold<double>(0, (max, depth) => depth > max ? depth : max);

/// A cylinder's start-to-end pressure range, with the unit printed once.
///
/// The range prints whatever the diver recorded, so one endpoint may be the
/// formatter's `--` placeholder. Both endpoints are therefore rendered as
/// bare values around a spaced separator: appending an already-united
/// `formatPressure` to a bare `formatPressureValue` produced `200---` on a
/// half-filled pair (the separator and the placeholder running together) and
/// dropped the unit entirely, since the placeholder carries none.
///
/// Returns the plain placeholder when the cylinder records no pressure at
/// all, rather than a unit with nothing in front of it.
String pdfPressureRange(UnitFormatter units, double? start, double? end) {
  if (start == null && end == null) return '--';
  return '${units.formatPressureValue(start)} - '
      '${units.formatPressureValue(end)} ${units.pressureSymbol}';
}

/// Letter-spacing for [text]: [spacing], or none when [text] is in a script
/// whose letters join (#2252).
///
/// Tracked-out headings are a Latin typographic habit. Spacing Arabic letters
/// apart breaks the joins between them, so a heading printed that way reads
/// as a row of isolated letters.
double pdfTracking(String text, double spacing) =>
    _joiningScript.hasMatch(text) ? 0 : spacing;

/// Arabic, Arabic Supplement, Arabic Extended-A and the presentation forms.
final _joiningScript = RegExp(
  '[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
);

/// Shared PDF components used across multiple templates.
///
/// These helper methods provide consistent styling and layout for
/// common elements like headers, info chips, signatures, and
/// certification cards.
class PdfSharedComponents {
  /// Build a small info chip with label and value.
  static pw.Widget buildInfoChip(String label, String value) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label,
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
        ),
        pw.Text(
          value,
          style: const pw.TextStyle(
            fontSize: 11,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      ],
    );
  }

  /// Build a stat row for summary pages.
  static pw.Widget buildStatRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 14)),
          pw.Text(
            value,
            style: const pw.TextStyle(
              fontSize: 14,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  /// The signatures a dive prints, of all it holds, [newestFirst]: of the
  /// diver's own only the newest, as the dive page shows it. One is the
  /// rule, and a merge or a sync can leave more (issue #6303).
  static List<Signature> printedSignatures(List<Signature> newestFirst) {
    final self = newestFirst.where((s) => s.isSelfSignature).firstOrNull;
    return [
      for (final s in newestFirst)
        if (!s.isSelfSignature || identical(s, self)) s,
    ];
  }

  /// Build a signature block for display in PDF.
  static pw.Widget buildSignatureBlock(
    Signature signature, {
    required PdfDateFormatter dates,
    required AppLocalizations l10n,
  }) {
    pw.ImageProvider? signatureImage;
    if (signature.hasImage) {
      try {
        signatureImage = pw.MemoryImage(signature.imageData!);
      } catch (_) {
        // Ignore image load errors
      }
    }

    return pw.Container(
      width: 80,
      padding: const pw.EdgeInsets.all(4),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          if (signatureImage != null)
            pw.SizedBox(
              height: 30,
              child: pw.Image(signatureImage, fit: pw.BoxFit.contain),
            )
          else
            pw.SizedBox(
              height: 30,
              child: pw.Center(
                child: pw.Text(
                  l10n.pdf_signaturePlaceholder,
                  style: const pw.TextStyle(
                    fontSize: 8,
                    color: PdfColors.grey500,
                  ),
                ),
              ),
            ),
          pw.SizedBox(height: 2),
          pw.Text(
            signature.signerName,
            style: const pw.TextStyle(
              fontSize: 7,
              fontWeight: pw.FontWeight.bold,
            ),
            textAlign: pw.TextAlign.center,
          ),
          pw.Text(
            switch (signature.type) {
              SignatureType.buddy => l10n.pdf_signerBuddy,
              SignatureType.self => l10n.pdf_signerDiver,
              SignatureType.instructor || null => l10n.pdf_signerInstructor,
            },
            style: const pw.TextStyle(fontSize: 6, color: PdfColors.grey600),
            textAlign: pw.TextAlign.center,
          ),
          pw.Text(
            dates.date(signature.signedAt),
            style: const pw.TextStyle(fontSize: 6, color: PdfColors.grey600),
            textAlign: pw.TextAlign.center,
          ),
        ],
      ),
    );
  }

  /// Build a larger signature block for professional template.
  static pw.Widget buildLargeSignatureBlock({
    required String label,
    Signature? signature,
    double width = 150,
    double height = 60,
  }) {
    pw.ImageProvider? signatureImage;
    if (signature?.hasImage == true) {
      try {
        signatureImage = pw.MemoryImage(signature!.imageData!);
      } catch (_) {
        // Ignore image load errors
      }
    }

    return pw.Container(
      width: width,
      height: height + 20,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: const pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.grey700,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Container(
            width: width,
            height: height,
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: signatureImage != null
                ? pw.Padding(
                    padding: const pw.EdgeInsets.all(4),
                    child: pw.Image(signatureImage, fit: pw.BoxFit.contain),
                  )
                : pw.Center(
                    child: pw.Text(
                      '',
                      style: const pw.TextStyle(
                        fontSize: 10,
                        color: PdfColors.grey400,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// The Official Stamp box: empty for a hand stamp, or holding [stamp], a
  /// dive center's own (issue #6013), fitted inside it and shifted and tilted
  /// by [placement] the way a hand stamp lands a little off centre and askew.
  /// It is small enough to stay clear of the border wherever it lands.
  static pw.Widget buildStampArea({
    required String label,
    double size = 100,
    PdfStamp? stamp,
    StampPlacement placement = StampPlacement.centred,
  }) {
    const borderWidth = 1.5;
    return pw.Container(
      width: size,
      height: size + 16,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Text(
            label,
            style: const pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.grey700,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Container(
            width: size,
            height: size,
            decoration: pw.BoxDecoration(
              border: pw.Border.all(
                color: PdfColors.grey400,
                width: borderWidth,
              ),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: stamp == null
                ? pw.Center(
                    child: pw.Text(
                      '',
                      style: const pw.TextStyle(
                        fontSize: 10,
                        color: PdfColors.grey300,
                      ),
                    ),
                  )
                : pw.Transform.translate(
                    offset: PdfPoint(placement.dx, -placement.dy),
                    // PDF space has y pointing up, so a positive angle turns
                    // counter-clockwise: negate it for a clockwise tilt.
                    child: pw.Transform.rotate(
                      angle: -placement.tilt * math.pi / 180,
                      child: pw.Center(
                        child: pw.SizedBox.square(
                          dimension: StampPlacement.sideWithin(
                            size - 2 * borderWidth,
                            width: stamp.width,
                            height: stamp.height,
                          ),
                          child: stamp.widget(),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// Build the certification cards page.
  ///
  /// Displays certifications with their scanned card images (if available).
  /// For agency-specific templates, certifications from that agency are
  /// highlighted.
  /// Certification cards as a flat widget list for a [pw.MultiPage] body.
  ///
  /// Returns a list rather than a single column so the pdf package can break
  /// between cards. Callers previously placed one `pw.Column` on a fixed
  /// `pw.Page`, which cannot paginate: a diver with more certifications than
  /// fit on one page silently lost the remainder (#1017).
  static List<pw.Widget> buildCertificationCardsBody({
    required List<Certification> certifications,
    CertificationCatalog? certificationCatalog,
    required PdfDateFormatter dates,
    required AppLocalizations l10n,
    Diver? diver,
    String? highlightAgency,
    PdfColor accentColor = PdfColors.blue800,
  }) {
    return [
      pw.Text(
        l10n.pdf_certifications,
        style: pw.TextStyle(
          fontSize: 24,
          fontWeight: pw.FontWeight.bold,
          color: accentColor,
        ),
      ),
      if (diver != null) ...[
        pw.SizedBox(height: 8),
        pw.Text(
          diver.name,
          style: const pw.TextStyle(fontSize: 14, color: PdfColors.grey700),
        ),
      ],
      pw.SizedBox(height: 16),
      pw.Divider(color: PdfColors.grey300),
      pw.SizedBox(height: 16),
      ...certifications.map(
        (cert) => _buildCertificationCard(
          cert,
          dates: dates,
          l10n: l10n,
          catalog: certificationCatalog ?? CertificationCatalog.builtInOnly,
          isHighlighted:
              highlightAgency != null &&
              cert.agency.toLowerCase().contains(highlightAgency.toLowerCase()),
          accentColor: accentColor,
        ),
      ),
    ];
  }

  static pw.Widget _buildCertificationCard(
    Certification cert, {
    required PdfDateFormatter dates,
    required CertificationCatalog catalog,
    required AppLocalizations l10n,
    bool isHighlighted = false,
    PdfColor accentColor = PdfColors.blue800,
  }) {
    // Try to load card images
    pw.ImageProvider? frontImage;
    pw.ImageProvider? backImage;

    if (cert.photoFront != null) {
      try {
        frontImage = pw.MemoryImage(cert.photoFront!);
      } catch (_) {
        // Ignore load errors
      }
    }
    if (cert.photoBack != null) {
      try {
        backImage = pw.MemoryImage(cert.photoBack!);
      } catch (_) {
        // Ignore load errors
      }
    }

    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 16),
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(
          color: isHighlighted ? accentColor : PdfColors.grey300,
          width: isHighlighted ? 2 : 1,
        ),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          // Header row
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      certificationTitle(cert, catalog: catalog),
                      style: pw.TextStyle(
                        fontSize: 14,
                        fontWeight: pw.FontWeight.bold,
                        color: isHighlighted ? accentColor : PdfColors.black,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      catalog.agency(cert.agency).localizedName(l10n),
                      style: const pw.TextStyle(
                        fontSize: 12,
                        color: PdfColors.grey600,
                      ),
                    ),
                  ],
                ),
              ),
              // Only when the title above is a custom name -- otherwise the
              // title already is the certification.
              if (certificationSubtitle(cert, catalog: catalog) != null)
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: pw.BoxDecoration(
                    color: isHighlighted ? accentColor : PdfColors.grey200,
                    borderRadius: pw.BorderRadius.circular(4),
                  ),
                  child: pw.Text(
                    certificationSubtitle(cert, catalog: catalog)!,
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: isHighlighted
                          ? PdfColors.white
                          : PdfColors.grey700,
                    ),
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 8),
          // Details row
          pw.Row(
            children: [
              if (cert.cardNumber != null) ...[
                pw.Text(
                  l10n.pdf_cardNumber(cert.cardNumber!),
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColors.grey600,
                  ),
                ),
                pw.SizedBox(width: 16),
              ],
              if (cert.issueDate != null)
                pw.Text(
                  l10n.pdf_certIssued(dates.date(cert.issueDate!)),
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColors.grey600,
                  ),
                ),
              if (cert.expiryDate != null) ...[
                pw.SizedBox(width: 16),
                pw.Text(
                  l10n.pdf_certExpires(dates.date(cert.expiryDate!)),
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColors.grey600,
                  ),
                ),
              ],
            ],
          ),
          // Card images
          if (frontImage != null || backImage != null) ...[
            pw.SizedBox(height: 12),
            pw.Row(
              children: [
                if (frontImage != null)
                  pw.Expanded(
                    child: pw.Column(
                      children: [
                        pw.Text(
                          l10n.pdf_cardFront,
                          style: const pw.TextStyle(
                            fontSize: 8,
                            color: PdfColors.grey500,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Container(
                          height: 100,
                          decoration: pw.BoxDecoration(
                            border: pw.Border.all(color: PdfColors.grey200),
                            borderRadius: pw.BorderRadius.circular(4),
                          ),
                          child: pw.ClipRRect(
                            horizontalRadius: 4,
                            verticalRadius: 4,
                            child: pw.Image(frontImage, fit: pw.BoxFit.contain),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (frontImage != null && backImage != null)
                  pw.SizedBox(width: 12),
                if (backImage != null)
                  pw.Expanded(
                    child: pw.Column(
                      children: [
                        pw.Text(
                          l10n.pdf_cardBack,
                          style: const pw.TextStyle(
                            fontSize: 8,
                            color: PdfColors.grey500,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Container(
                          height: 100,
                          decoration: pw.BoxDecoration(
                            border: pw.Border.all(color: PdfColors.grey200),
                            borderRadius: pw.BorderRadius.circular(4),
                          ),
                          child: pw.ClipRRect(
                            horizontalRadius: 4,
                            verticalRadius: 4,
                            child: pw.Image(backImage, fit: pw.BoxFit.contain),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Build a cover page for the logbook.
  static pw.Widget buildCoverPage({
    required String title,
    required int diveCount,
    required PdfPageFormat pageFormat,
    required PdfDateFormatter dates,
    required AppLocalizations l10n,
    required DateTime generatedAt,
    DateTime? firstDiveDate,
    DateTime? lastDiveDate,
    Diver? diver,
    PdfColor accentColor = PdfColors.blue800,
  }) {
    // Callers pass dives newest-first (getAllDives) or oldest-first depending
    // on the path, so order the pair here rather than trusting the caller.
    // Otherwise the cover contradicts the summary page, which sorts. Ordering
    // once here fixes every template at the same time, which is why it lives
    // on the shared cover rather than at the call sites.
    final reversed =
        firstDiveDate != null &&
        lastDiveDate != null &&
        firstDiveDate.isAfter(lastDiveDate);
    final rangeStart = reversed ? lastDiveDate : firstDiveDate;
    final rangeEnd = reversed ? firstDiveDate : lastDiveDate;

    return pw.Center(
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 36,
              fontWeight: pw.FontWeight.bold,
              color: accentColor,
            ),
          ),
          if (diver != null) ...[
            pw.SizedBox(height: 16),
            pw.Text(
              diver.name,
              style: const pw.TextStyle(fontSize: 20, color: PdfColors.grey700),
            ),
          ],
          pw.SizedBox(height: 24),
          pw.Text(
            l10n.pdf_coverDiveCount(diveCount),
            style: const pw.TextStyle(fontSize: 24),
          ),
          pw.SizedBox(height: 10),
          if (rangeStart != null && rangeEnd != null)
            pw.Text(
              '${dates.date(rangeStart)} - ${dates.date(rangeEnd)}',
              style: const pw.TextStyle(fontSize: 16),
            ),
          pw.SizedBox(height: 40),
          pw.Text(
            l10n.pdf_generatedOn(dates.dateTime(generatedAt)),
            style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey600),
          ),
        ],
      ),
    );
  }

  /// Build a summary page with dive statistics.
  static pw.Widget buildSummaryPage({
    required List<Dive> dives,
    required PdfDateFormatter dates,
    required UnitFormatter units,
    required AppLocalizations l10n,
    PdfColor accentColor = PdfColors.blue800,
  }) {
    if (dives.isEmpty) {
      return pw.Center(child: pw.Text(l10n.pdf_noDivesToSummarize));
    }

    // Sorted rather than taken from the ends of the list: callers pass dives
    // newest-first (getAllDives) or oldest-first depending on the path, and
    // the summary must report the true range either way.
    final orderedDates = dives.map((d) => d.dateTime).toList()..sort();
    final firstDive = orderedDates.first;
    final lastDive = orderedDates.last;

    final totalDiveTime = pdfTotalRuntime(dives);
    final maxDepth = pdfMaxDepth(dives);
    final avgDepth = dives.where((d) => d.avgDepth != null).isEmpty
        ? 0.0
        : dives
                  .where((d) => d.avgDepth != null)
                  .map((d) => d.avgDepth!)
                  .reduce((a, b) => a + b) /
              dives.where((d) => d.avgDepth != null).length;

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          l10n.pdf_summary,
          style: pw.TextStyle(
            fontSize: 24,
            fontWeight: pw.FontWeight.bold,
            color: accentColor,
          ),
        ),
        pw.SizedBox(height: 20),
        pw.Divider(),
        pw.SizedBox(height: 20),
        buildStatRow(l10n.pdf_totalDives, '${dives.length}'),
        buildStatRow(l10n.pdf_firstDive, dates.date(firstDive)),
        buildStatRow(l10n.pdf_lastDive, dates.date(lastDive)),
        buildStatRow(
          l10n.pdf_totalDiveTime,
          l10n.pdf_hoursMinutes(
            '${totalDiveTime.inHours}',
            '${totalDiveTime.inMinutes % 60}',
          ),
        ),
        buildStatRow(l10n.pdf_deepestDive, units.formatDepth(maxDepth)),
        buildStatRow(l10n.pdf_averageDepth, units.formatDepth(avgDepth)),
        buildStatRow(
          l10n.pdf_uniqueSites,
          '${dives.map((d) => d.site?.id).where((id) => id != null).toSet().length}',
        ),
      ],
    );
  }

  /// Build star rating display.
  ///
  /// Uses asterisks instead of Unicode stars for better font compatibility.
  static pw.Widget buildRating(int? rating) {
    if (rating == null || rating <= 0) {
      return pw.SizedBox.shrink();
    }
    // Use asterisks for compatibility - Unicode stars may not render with default fonts
    return pw.Text(
      '${'*' * rating}${'.' * (5 - rating)}',
      style: const pw.TextStyle(
        fontSize: 12,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.amber,
      ),
    );
  }
}
