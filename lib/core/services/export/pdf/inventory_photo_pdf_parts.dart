import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:submersion/core/services/export/pdf/equipment_report_pdf_parts.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/equipment/domain/reports/inventory_photos.dart';
import 'package:submersion/features/equipment/domain/reports/inventory_report.dart';
import 'package:submersion/features/equipment/domain/reports/report_gear_sets.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The cover column's width, and the thumbnail inside it.
const inventoryCoverColumnWidth = 14 * PdfPageFormat.mm;
const _thumbSize = 10 * PdfPageFormat.mm;

/// A photo in the Photos section: two to a row, and never so tall that one
/// row cannot share a page with its item's heading.
const _photoWidth = 85 * PdfPageFormat.mm;
const _photoMaxHeight = 110 * PdfPageFormat.mm;
const _photoGap = 4 * PdfPageFormat.mm;

const _frameColor = PdfColors.grey400;

const _log = LoggerService('InventoryPhotoPdf');

/// One PDF image per printed photo, so the cover drawn in the table and in
/// the Photos section is embedded once: the pdf package caches the image
/// object on the [pw.MemoryImage] instance.
class InventoryPdfImages {
  final _images = Map<InventoryPhoto, pw.MemoryImage?>.identity();

  /// [photo]'s image, or null when it is unavailable or its bytes are not an
  /// image the PDF can hold: one bad photo prints as a frame and never fails
  /// the export.
  pw.MemoryImage? of(InventoryPhoto photo) {
    final jpeg = photo.jpeg;
    if (jpeg == null) return null;
    return _images.putIfAbsent(photo, () {
      try {
        return pw.MemoryImage(jpeg);
      } on Object catch (e) {
        _log.warning('Inventory photo not printable: ${e.runtimeType}');
        return null;
      }
    });
  }
}

pw.Widget _frame({
  required double width,
  required double height,
  String? label,
}) => pw.Container(
  width: width,
  height: height,
  alignment: pw.Alignment.center,
  decoration: pw.BoxDecoration(
    border: pw.Border.all(color: _frameColor, width: 0.5),
  ),
  child: label == null
      ? null
      : pw.Text(
          label,
          style: const pw.TextStyle(fontSize: 8, color: reportMutedColor),
        ),
);

/// The table's cover cell: the item's cover, square-cropped, or an empty
/// frame when it has none or this device could not read it.
pw.Widget inventoryCoverCell(
  InventoryItemPhotos? photos,
  InventoryPdfImages images,
) {
  final cover = photos?.cover;
  final image = cover == null ? null : images.of(cover);
  if (image == null) return _frame(width: _thumbSize, height: _thumbSize);
  return pw.SizedBox(
    width: _thumbSize,
    height: _thumbSize,
    child: pw.Image(image, fit: pw.BoxFit.cover),
  );
}

/// The photos of a report printed with photos: a heading, then the report's
/// groups, each item with a photo under its name, make and serial. Empty
/// when no printed item has a photo.
///
/// Every piece is a [pw.Inseparable], since a [pw.Column] alone may be split
/// across pages: the page may break between two rows of photos, but never
/// under a heading or between the last row and its "+N more".
List<pw.Widget> inventoryPhotoSection({
  required AppLocalizations l10n,
  required InventoryReport report,
  required String Function(InventoryGroup group) groupTitle,
  required InventoryPdfImages images,
}) {
  final title = pw.Padding(
    padding: const pw.EdgeInsets.only(top: 16),
    child: pw.Text(
      l10n.equipmentReport_pdf_photosHeading,
      style: const pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
    ),
  );
  final widgets = <pw.Widget>[];
  for (final group in report.groups) {
    final shown = [
      for (final row in group.rows)
        if (report.photos[row.item.id] case final photos?
            when photos.photos.isNotEmpty)
          (row: row, photos: photos),
    ];
    for (final (index, entry) in shown.indexed) {
      widgets.addAll(
        _itemBlock(
          l10n,
          entry.row,
          entry.photos,
          images,
          // The section's title and the group's heading ride with the first
          // item under them, so neither is left alone at the foot of a page.
          lead: [
            if (widgets.isEmpty) title,
            if (index == 0) groupHeading(groupTitle(group), null),
          ],
        ),
      );
    }
  }
  return widgets;
}

List<pw.Widget> _itemBlock(
  AppLocalizations l10n,
  ReportRow row,
  InventoryItemPhotos photos,
  InventoryPdfImages images, {
  List<pw.Widget> lead = const [],
}) {
  final item = row.item;
  final make = [
    ?item.brand,
    ?item.model,
  ].where((part) => part.trim().isNotEmpty).join(' ');
  final serial = item.serialNumber?.trim() ?? '';
  final detail = [make, serial].where((part) => part.isNotEmpty).join(' · ');
  final heading = pw.Padding(
    padding: pw.EdgeInsetsDirectional.only(
      top: 8,
      bottom: 4,
      start: row.depth * 10.0,
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          item.name,
          style: const pw.TextStyle(
            fontSize: 10,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        if (detail.isNotEmpty) reportCell(detail, color: reportMutedColor),
      ],
    ),
  );

  final rows = <pw.Widget>[
    for (var i = 0; i < photos.photos.length; i += 2)
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: _photoGap),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (final (index, photo)
                in photos.photos.skip(i).take(2).indexed) ...[
              if (index > 0) pw.SizedBox(width: _photoGap),
              _photo(l10n, photo, images),
            ],
          ],
        ),
      ),
  ];
  final more = photos.leftOut > 0
      ? pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 4),
          child: reportCell(
            l10n.equipmentReport_pdf_morePhotos(photos.leftOut),
            color: reportMutedColor,
          ),
        )
      : null;
  pw.Widget piece(List<pw.Widget> children) => pw.Inseparable(
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: children,
    ),
  );
  final last = rows.length - 1;
  return [
    for (final (index, photoRow) in rows.indexed)
      piece([
        if (index == 0) ...[...lead, heading],
        photoRow,
        if (index == last) ?more,
      ]),
  ];
}

/// One photo at its own aspect ratio within the section's box, or a frame
/// saying it is not on this device.
pw.Widget _photo(
  AppLocalizations l10n,
  InventoryPhoto photo,
  InventoryPdfImages images,
) {
  final image = images.of(photo);
  final width = image?.width;
  final height = image?.height;
  if (image == null || width == null || height == null || width == 0) {
    return _frame(
      width: _photoWidth,
      height: _photoWidth * 3 / 4,
      label: l10n.equipmentReport_pdf_photoUnavailable,
    );
  }
  var boxWidth = _photoWidth;
  var boxHeight = _photoWidth * height / width;
  if (boxHeight > _photoMaxHeight) {
    boxWidth = _photoMaxHeight * width / height;
    boxHeight = _photoMaxHeight;
  }
  return pw.SizedBox(
    width: boxWidth,
    height: boxHeight,
    child: pw.Image(image, fit: pw.BoxFit.contain),
  );
}

/// How many of [report]'s printed photos print as empty frames: those this
/// device could not read, and any whose bytes [images] cannot print.
int inventoryUnavailablePhotos(
  InventoryReport report,
  InventoryPdfImages images,
) => [
  for (final photos in report.photos.values)
    for (final photo in photos.photos)
      if (images.of(photo) == null) photo,
].length;
