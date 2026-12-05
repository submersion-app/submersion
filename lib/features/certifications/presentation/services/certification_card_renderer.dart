import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:flutter/widgets.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/certification_title_l10n.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';

/// Service for rendering certification cards to PNG images for sharing.
///
/// Uses programmatic Canvas drawing to generate images without requiring
/// widgets to be in the widget tree.
class CertificationCardRenderer {
  CertificationCardRenderer._();

  static final _log = LoggerService.forClass(CertificationCardRenderer);

  /// Standard credit card aspect ratio (CR80: 85.6mm × 53.98mm).
  static const double _cardAspectRatio = 1.586;

  /// Renders [date] in the diver's date order.
  ///
  /// Exposed for tests: both share images burn the date into pixels, so the
  /// ordering can only be asserted on the string, not on the PNG.
  @visibleForTesting
  static String formatDate(DateTime date, DateFormatPreference dateFormat) =>
      DateFormat(dateFormat.pattern).format(date);

  /// Generates a certification card image programmatically using Canvas.
  ///
  /// Creates a credit card-style image with:
  /// - Agency-branded gradient background
  /// - The agency's bundled logo on a white plate, or its name when it has
  ///   no logo or the logo cannot be read
  /// - Decorative wave pattern
  /// - Certification name and level
  /// - Diver name
  /// - Issue date and card number
  ///
  /// Returns the PNG bytes, or null if generation fails.
  static Future<Uint8List?> generateCardImage({
    required Certification certification,
    required String diverName,
    required AppLocalizations l10n,
    CertificationCatalog? catalog,
    @visibleForTesting AssetBundle? assetBundle,
  }) async {
    final cat = catalog ?? CertificationCatalog.builtInOnly;
    // Disposed in the finally, once the picture is rasterised or drawing
    // failed.
    ui.Image? logo;
    try {
      const width = 800.0;
      const height = width / _cardAspectRatio;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));

      final primaryColor = ui.Color(
        cat.agency(certification.agency).primaryColor.toARGB32(),
      );
      final secondaryColor = ui.Color(
        cat.agency(certification.agency).secondaryColor.toARGB32(),
      );

      // Draw gradient background
      final gradientPaint = Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 0),
          const Offset(width, height),
          [primaryColor, secondaryColor],
        );
      final cardRect = RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, width, height),
        const Radius.circular(24),
      );
      canvas.drawRRect(cardRect, gradientPaint);

      // Draw decorative circles (wave pattern)
      _drawDecorativeCircles(canvas, width, height, primaryColor);

      // The agency's logo on a white plate at top left, as on the e-card
      // (issue #5349); the agency name when it has no logo.
      final agency = cat.agency(certification.agency);
      final logoAsset = agency.builtIn?.logoAsset;
      logo = logoAsset == null
          ? null
          : await _loadLogo(logoAsset, assetBundle ?? rootBundle);
      if (logo != null) {
        _drawLogoPlate(canvas, logo, maxWidth: width / 2);
      } else {
        _drawText(
          canvas: canvas,
          text: agency.localizedName(l10n),
          x: 32,
          y: 32,
          fontSize: 24,
          fontWeight: FontWeight.bold,
          color: const ui.Color(0xFFFFFFFF),
          maxWidth: width - 64,
        );
      }

      // Draw certification name (large, centered vertically)
      _drawText(
        canvas: canvas,
        text: certificationTitleL10n(certification, l10n, catalog: cat),
        x: 32,
        y: height * 0.35,
        fontSize: 32,
        fontWeight: FontWeight.bold,
        color: const ui.Color(0xFFFFFFFF),
        maxWidth: width - 64,
      );

      // Only when the title above is a custom name -- otherwise it already
      // contains the certification.
      final subtitle = certificationSubtitleL10n(
        certification,
        l10n,
        catalog: cat,
      );
      if (subtitle != null) {
        _drawText(
          canvas: canvas,
          text: subtitle,
          x: 32,
          y: height * 0.35 + 44,
          fontSize: 20,
          fontWeight: FontWeight.normal,
          color: const ui.Color(0xCCFFFFFF),
          maxWidth: width - 64,
        );
      }

      // Draw diver name at bottom left
      _drawText(
        canvas: canvas,
        text: diverName.toUpperCase(),
        x: 32,
        y: height - 80,
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: const ui.Color(0xFFFFFFFF),
        maxWidth: width * 0.6,
      );

      // Draw card number if available (bottom left, below name)
      if (certification.cardNumber != null) {
        _drawText(
          canvas: canvas,
          text: certification.cardNumber!,
          x: 32,
          y: height - 48,
          fontSize: 16,
          fontWeight: FontWeight.normal,
          color: const ui.Color(0xAAFFFFFF),
          maxWidth: width * 0.6,
        );
      }

      // Draw issue date at bottom right. Month/year only, mirroring the
      // physical card this image imitates: there is no day to order, so the
      // diver's date preference has nothing to change here.
      if (certification.issueDate != null) {
        final dateStr = DateFormat('MM/yy').format(certification.issueDate!);
        _drawTextRightAligned(
          canvas: canvas,
          text: dateStr,
          x: width - 32,
          y: height - 48,
          fontSize: 18,
          fontWeight: FontWeight.w500,
          color: const ui.Color(0xFFFFFFFF),
        );
        _drawTextRightAligned(
          canvas: canvas,
          text: l10n.certifications_card_issued,
          x: width - 32,
          y: height - 70,
          fontSize: 12,
          fontWeight: FontWeight.normal,
          color: const ui.Color(0xAAFFFFFF),
        );
      }

      // End recording and convert to image
      final picture = recorder.endRecording();
      final image = await picture.toImage(width.toInt(), height.toInt());
      picture.dispose();
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();

      if (byteData == null) {
        return null;
      }

      return byteData.buffer.asUint8List();
    } catch (e, stackTrace) {
      _log.error(
        'Could not render the certification card image',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    } finally {
      logo?.dispose();
    }
  }

  /// The plate's height on the 800 px card, chosen to sit where the 24 px
  /// agency name used to, with room for a legible logo.
  static const double _plateHeight = 44;
  static const double _platePadding = 8;

  /// Decodes a bundled agency logo, or null when it cannot be read, so the
  /// card falls back to the agency name rather than failing to render.
  static Future<ui.Image?> _loadLogo(String asset, AssetBundle bundle) async {
    try {
      final data = await bundle.load(asset);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (e, stackTrace) {
      _log.warning(
        'Could not load agency logo $asset',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Draws [logo] fitted on a white rounded plate at the card's top left.
  static void _drawLogoPlate(
    Canvas canvas,
    ui.Image logo, {
    required double maxWidth,
  }) {
    const inner = _plateHeight - _platePadding * 2;
    final scale = inner / logo.height;
    final logoWidth = (logo.width * scale).clamp(
      0.0,
      maxWidth - _platePadding * 2,
    );
    final logoHeight = logo.height * (logoWidth / logo.width);
    final plate = Rect.fromLTWH(
      32,
      32,
      logoWidth + _platePadding * 2,
      _plateHeight,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(plate, const Radius.circular(8)),
      Paint()..color = AppColors.logoPlate,
    );
    final dst = Rect.fromLTWH(
      plate.left + _platePadding,
      plate.top + (_plateHeight - logoHeight) / 2,
      logoWidth,
      logoHeight,
    );
    canvas.drawImageRect(
      logo,
      Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
      dst,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  /// Draws decorative circles for the wave pattern effect.
  static void _drawDecorativeCircles(
    Canvas canvas,
    double width,
    double height,
    ui.Color primaryColor,
  ) {
    final circlePaint = Paint()
      ..color = const ui.Color(0x1AFFFFFF)
      ..style = PaintingStyle.fill;

    // Large circle in top right
    canvas.drawCircle(
      Offset(width * 0.85, height * 0.1),
      height * 0.4,
      circlePaint,
    );

    // Medium circle
    canvas.drawCircle(
      Offset(width * 0.7, height * 0.3),
      height * 0.25,
      circlePaint,
    );

    // Small accent circle
    canvas.drawCircle(
      Offset(width * 0.9, height * 0.45),
      height * 0.15,
      circlePaint,
    );
  }

  /// Draws left-aligned text on the canvas.
  static void _drawText({
    required Canvas canvas,
    required String text,
    required double x,
    required double y,
    required double fontSize,
    required FontWeight fontWeight,
    required ui.Color color,
    double? maxWidth,
  }) {
    final paragraphBuilder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: TextAlign.left,
              fontSize: fontSize,
              fontWeight: fontWeight,
              maxLines: 2,
              ellipsis: '...',
            ),
          )
          ..pushStyle(ui.TextStyle(color: color))
          ..addText(text);

    final paragraph = paragraphBuilder.build();
    paragraph.layout(ui.ParagraphConstraints(width: maxWidth ?? 500));

    canvas.drawParagraph(paragraph, Offset(x, y));
  }

  /// Draws right-aligned text on the canvas.
  static void _drawTextRightAligned({
    required Canvas canvas,
    required String text,
    required double x,
    required double y,
    required double fontSize,
    required FontWeight fontWeight,
    required ui.Color color,
  }) {
    final paragraphBuilder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: TextAlign.right,
              fontSize: fontSize,
              fontWeight: fontWeight,
            ),
          )
          ..pushStyle(ui.TextStyle(color: color))
          ..addText(text);

    final paragraph = paragraphBuilder.build();
    paragraph.layout(const ui.ParagraphConstraints(width: 200));

    // Position so that the right edge is at x
    canvas.drawParagraph(paragraph, Offset(x - 200, y));
  }

  /// Generates a formal certificate image programmatically using Canvas.
  ///
  /// Creates a 1200x800 certificate layout with:
  /// - White background with agency-colored border
  /// - Agency name at top
  /// - Diver name prominently displayed
  /// - Certification name and details
  /// - Issue date and card number at bottom
  ///
  /// Returns the PNG bytes, or null if generation fails.
  ///
  /// [dateFormat] is the diver's date order preference; the shared image is a
  /// static PNG, so the ordering is burned in and cannot be re-read later.
  static Future<Uint8List?> generateCertificateImage({
    required Certification certification,
    required String diverName,
    required AppLocalizations l10n,
    required DateFormatPreference dateFormat,
    CertificationCatalog? catalog,
  }) async {
    final cat = catalog ?? CertificationCatalog.builtInOnly;
    try {
      const width = 1200.0;
      const height = 800.0;
      const borderWidth = 8.0;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));

      final agencyColor = ui.Color(
        cat.agency(certification.agency).primaryColor.toARGB32(),
      );

      // Draw white background
      final backgroundPaint = Paint()..color = const ui.Color(0xFFFFFFFF);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, width, height),
        backgroundPaint,
      );

      // Draw agency color border
      final borderPaint = Paint()
        ..color = agencyColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth;
      canvas.drawRect(
        const Rect.fromLTWH(
          borderWidth / 2,
          borderWidth / 2,
          width - borderWidth,
          height - borderWidth,
        ),
        borderPaint,
      );

      // Draw inner decorative border
      final innerBorderPaint = Paint()
        ..color = agencyColor.withAlpha((0.3 * 255).round())
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawRect(
        const Rect.fromLTWH(20, 20, width - 40, height - 40),
        innerBorderPaint,
      );

      // Draw agency name at top
      _drawCenteredText(
        canvas: canvas,
        text: cat.agency(certification.agency).localizedName(l10n),
        y: 60,
        width: width,
        fontSize: 48,
        fontWeight: FontWeight.bold,
        color: agencyColor,
      );

      // Draw decorative line under agency name
      final linePaint = Paint()
        ..color = agencyColor
        ..strokeWidth = 2.0;
      canvas.drawLine(
        const Offset(width * 0.3, 120),
        const Offset(width * 0.7, 120),
        linePaint,
      );

      // Draw "This certifies that"
      _drawCenteredText(
        canvas: canvas,
        text: l10n.certifications_certificate_thisCertifies,
        y: 180,
        width: width,
        fontSize: 24,
        fontWeight: FontWeight.normal,
        color: const ui.Color(0xFF666666),
      );

      // Draw diver name (large, prominent)
      _drawCenteredText(
        canvas: canvas,
        text: diverName,
        y: 240,
        width: width,
        fontSize: 56,
        fontWeight: FontWeight.bold,
        color: const ui.Color(0xFF333333),
      );

      // Draw "has completed training as"
      _drawCenteredText(
        canvas: canvas,
        text: l10n.certifications_certificate_hasCompletedTraining,
        y: 330,
        width: width,
        fontSize: 24,
        fontWeight: FontWeight.normal,
        color: const ui.Color(0xFF666666),
      );

      // Draw certification name
      _drawCenteredText(
        canvas: canvas,
        text: certificationTitleL10n(certification, l10n, catalog: cat),
        y: 390,
        width: width,
        fontSize: 40,
        fontWeight: FontWeight.bold,
        color: agencyColor,
      );

      // Only when the title above is a custom name -- otherwise it already
      // contains the certification.
      final subtitle = certificationSubtitleL10n(
        certification,
        l10n,
        catalog: cat,
      );
      if (subtitle != null) {
        _drawCenteredText(
          canvas: canvas,
          text: subtitle,
          y: 450,
          width: width,
          fontSize: 28,
          fontWeight: FontWeight.normal,
          color: const ui.Color(0xFF555555),
        );
      }

      // Draw issue date and card number at bottom
      if (certification.issueDate != null) {
        final issueDateStr = l10n.certifications_certificate_issued(
          formatDate(certification.issueDate!, dateFormat),
        );
        _drawCenteredText(
          canvas: canvas,
          text: issueDateStr,
          y: 560,
          width: width,
          fontSize: 20,
          fontWeight: FontWeight.normal,
          color: const ui.Color(0xFF777777),
        );
      }

      if (certification.cardNumber != null) {
        final cardNumberStr = l10n.certifications_certificate_cardNumber(
          certification.cardNumber!,
        );
        _drawCenteredText(
          canvas: canvas,
          text: cardNumberStr,
          y: 600,
          width: width,
          fontSize: 20,
          fontWeight: FontWeight.normal,
          color: const ui.Color(0xFF777777),
        );
      }

      // Draw instructor info if available
      if (certification.instructorName != null) {
        _drawCenteredText(
          canvas: canvas,
          text: l10n.certifications_certificate_instructor(
            certification.instructorName!,
          ),
          y: 640,
          width: width,
          fontSize: 18,
          fontWeight: FontWeight.normal,
          color: const ui.Color(0xFF888888),
        );
      }

      // Draw decorative line above footer
      canvas.drawLine(
        const Offset(width * 0.2, 700),
        const Offset(width * 0.8, 700),
        linePaint,
      );

      // Draw footer
      _drawCenteredText(
        canvas: canvas,
        text: l10n.certifications_certificate_footer,
        y: 730,
        width: width,
        fontSize: 16,
        fontWeight: FontWeight.normal,
        color: const ui.Color(0xFF999999),
      );

      // End recording and convert to image
      final picture = recorder.endRecording();
      final image = await picture.toImage(width.toInt(), height.toInt());
      picture.dispose();
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();

      if (byteData == null) {
        return null;
      }

      return byteData.buffer.asUint8List();
    } catch (e, stackTrace) {
      _log.error(
        'Could not render the certificate image',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Draws centered text on the canvas at the specified y position.
  static void _drawCenteredText({
    required Canvas canvas,
    required String text,
    required double y,
    required double width,
    required double fontSize,
    required FontWeight fontWeight,
    required ui.Color color,
  }) {
    final paragraphBuilder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: TextAlign.center,
              fontSize: fontSize,
              fontWeight: fontWeight,
            ),
          )
          ..pushStyle(ui.TextStyle(color: color))
          ..addText(text);

    final paragraph = paragraphBuilder.build();
    paragraph.layout(ui.ParagraphConstraints(width: width));

    canvas.drawParagraph(paragraph, Offset(0, y));
  }
}
