import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/pdf/equipment_inventory_pdf_export_service.dart';
import 'package:submersion/core/services/export/pdf/equipment_report_pdf_parts.dart';
import 'package:submersion/core/services/export/pdf/inventory_photo_pdf_parts.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_location.dart';
import 'package:submersion/features/equipment/domain/reports/inventory_photos.dart';
import 'package:submersion/features/equipment/domain/reports/inventory_report.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/pdf_roboto.dart';
import '../../../../helpers/pdf_text.dart';

EquipmentItem _item(
  String name, {
  String? serial,
  double? price,
  DateTime? bought,
  String? parent,
  String? brand,
  String? model,
  String currency = 'USD',
}) => EquipmentItem(
  id: name,
  diverId: 'me',
  name: name,
  type: EquipmentType.regulator,
  serialNumber: serial,
  purchasePrice: price,
  purchaseDate: bought,
  parentEquipmentId: parent,
  brand: brand,
  model: model,
  purchaseCurrency: currency,
);

/// A real 8 x 8 JPEG, so the PDF embeds an image object.
final _jpeg = Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 8)));

/// A strip ten times taller than wide: at the section's 85 mm width it would
/// stand 850 mm, taller than a page.
final _tallJpeg = Uint8List.fromList(
  img.encodeJpg(img.Image(width: 8, height: 80)),
);

InventoryItemPhotos _photos(
  int count, {
  bool cover = false,
  int leftOut = 0,
  int unavailable = 0,
}) => InventoryItemPhotos(
  photos: [
    for (var i = 0; i < count; i++) InventoryPhoto(_jpeg),
    for (var i = 0; i < unavailable; i++) const InventoryPhoto.unavailable(),
  ],
  firstIsCover: cover,
  leftOut: leftOut,
);

InventoryReport _report(
  List<EquipmentItem> items, {
  InventoryReportOptions options = const InventoryReportOptions(),
  Map<String, EquipmentLocation> locations = const {},
}) => buildInventoryReport(
  items: items,
  locations: locations,
  options: options,
  diverId: 'me',
  fallbackCurrency: 'USD',
);

void main() {
  late EquipmentInventoryPdfExportService service;
  const units = UnitFormatter(AppSettings());

  setUpAll(loadPdfRoboto);
  tearDownAll(unloadPdfRoboto);

  setUp(
    () => service = EquipmentInventoryPdfExportService(
      loadTheme: (_) async => pw.ThemeData.withFont(
        base: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
      ),
    ),
  );

  Future<String> text(
    InventoryReport report, {
    InventoryReportOptions options = const InventoryReportOptions(),
    String? diverName = 'Sam Diver',
  }) async => pdfVisibleText(
    await service.generateBytes(
      report,
      options: options,
      settings: ReportPrintSettings(
        diverName: diverName,
        units: units,
        printedAt: DateTime(2026, 10, 30),
      ),
    ),
  );

  test('prints the title, diver, serial and total', () async {
    final out = await text(
      _report([
        _item(
          'Apex',
          serial: 'F-20419',
          price: 1290,
          bought: DateTime(2023, 3),
        ),
      ]),
    );

    expect(out, contains('Equipment inventory'));
    expect(out, contains('Sam Diver'));
    expect(out, contains('F-20419'));
    expect(out, contains('USD total'));
    expect(out, contains('1,290'));
    expect(out, contains('Regulator'));
    expect(out, contains('Prices are what was paid, not current value.'));
  });

  test('names the one location it covers', () async {
    final bag = EquipmentLocation(
      id: 'bag',
      name: 'Travel bag',
      kind: EquipmentLocationKind.storage,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    const options = InventoryReportOptions(locationId: 'bag');

    final out = await text(
      _report([_item('Apex')], options: options, locations: {'Apex': bag}),
      options: options,
    );

    expect(out, contains('Travel bag'));
  });

  test('prints brand and model under the item name', () async {
    final out = await text(
      _report([_item('Apex', brand: 'Apeks', model: 'XTX200')]),
    );
    expect(out, contains('Apeks XTX200'));
  });

  test('subtotals in two currencies never read as a sum', () async {
    final out = await text(
      _report([_item('a', price: 100), _item('b', price: 50, currency: 'EUR')]),
    );
    expect(out, isNot(contains(' + ')));
    expect(out, isNot(contains('+')));
  });

  test('a part prints with its own serial', () async {
    final out = await text(
      _report([
        _item('Apex'),
        _item('First stage', serial: 'F-1', parent: 'Apex'),
      ]),
    );
    expect(out, contains('First stage'));
    expect(out, contains('F-1'));
  });

  test('says how many items have no price', () async {
    final out = await text(_report([_item('a'), _item('b')]));
    expect(out, contains('2 items have no price.'));
  });

  test('a blank currency prints in the default currency', () async {
    final out = await text(_report([_item('a', price: 10, currency: '')]));
    expect(out, contains(r'$10'));
  });

  test('show prices off leaves out every amount and the note', () async {
    const options = InventoryReportOptions(showPrices: false);
    final out = await text(
      _report([_item('Apex', serial: 'S1', price: 1290)], options: options),
      options: options,
    );

    expect(out, contains('Apex'));
    expect(out, contains('S1'));
    expect(out, isNot(contains('1,290')));
    expect(out, isNot(contains('Paid')));
    expect(out, isNot(contains('total')));
    expect(out, isNot(contains('Prices are what was paid')));
  });

  test('300 items and a very long name flow onto several pages', () async {
    final out = await text(
      _report([
        for (var i = 0; i < 300; i++)
          _item('Item $i ${'with a long name ' * 6}', serial: 'SERIAL-$i'),
      ]),
    );

    expect(out, contains('SERIAL-299'));
  });

  test('the Paid column heading repeats on later pages', () async {
    final out = await text(
      _report([for (var i = 0; i < 200; i++) _item('Item $i', price: 1)]),
    );
    expect('Paid'.allMatches(out).length, greaterThan(1));
  });

  test('an Arabic localization still builds, with no diver name', () async {
    final bytes = await service.generateBytes(
      _report([_item('Apex')]),
      options: const InventoryReportOptions(),
      settings: ReportPrintSettings(
        diverName: null,
        units: units,
        printedAt: DateTime(2026, 10, 30),
        localization: PdfLocalization.forLanguageCode('ar'),
      ),
    );
    expect(bytes, isNotEmpty);
  });

  group('photos', () {
    Future<List<int>> bytes(
      InventoryReport report, {
      InventoryReportOptions options = const InventoryReportOptions(),
    }) => service.generateBytes(
      report,
      options: options,
      settings: ReportPrintSettings(
        diverName: 'Sam Diver',
        units: units,
        printedAt: DateTime(2026, 12, 6),
      ),
    );

    final reg = _item(
      'Primary regulator',
      brand: 'Apeks',
      model: 'XTX50',
      serial: 'SN-4471',
    );

    test('a very tall photo is capped to fit a page', () async {
      final report = _report([reg]).withPhotos({
        reg.id: InventoryItemPhotos(
          photos: [InventoryPhoto(_tallJpeg)],
          firstIsCover: false,
          leftOut: 0,
        ),
      });
      final pdf = await bytes(report);

      expect(pdfImageCount(pdf), 1);
      expect(pdfPageCount(pdf), 1);
    });

    test('photos off prints as before', () async {
      const off = InventoryReportOptions(includePhotos: false);
      final report = _report([
        reg,
      ], options: off).withPhotos({reg.id: _photos(1, cover: true)});
      final pdf = await bytes(report, options: off);

      expect(pdfVisibleText(pdf), isNot(contains('Photos')));
      expect(pdfImageCount(pdf), 0);
    });

    test('cover in table and section, embedded once', () async {
      final report = _report([
        reg,
      ]).withPhotos({reg.id: _photos(1, cover: true)});
      final pdf = await bytes(report);

      expect(pdfVisibleText(pdf), contains('Photos'));
      expect(pdfImageCount(pdf), 1);
    });

    test('every photo is embedded', () async {
      final report = _report([
        reg,
      ]).withPhotos({reg.id: _photos(3, cover: true)});

      expect(pdfImageCount(await bytes(report)), 3);
    });

    test('+N more', () async {
      final report = _report([
        reg,
      ]).withPhotos({reg.id: _photos(4, leftOut: 2)});

      expect(pdfVisibleText(await bytes(report)), contains('+2 more'));
    });

    test('unavailable photo', () async {
      final report = _report([
        reg,
      ]).withPhotos({reg.id: _photos(1, unavailable: 1)});
      final out = pdfVisibleText(await bytes(report));

      expect(out, contains('Not on this device'));
      expect(
        out,
        contains('1 photo is not on this device and prints as an empty frame.'),
      );
    });

    test(
      'a photo the PDF cannot read prints as a frame, not a failure',
      () async {
        final report = _report([reg]).withPhotos({
          reg.id: InventoryItemPhotos(
            // Claimed available, but not an image at all.
            photos: [
              InventoryPhoto(Uint8List.fromList([1, 2, 3])),
            ],
            firstIsCover: true,
            leftOut: 0,
          ),
        });
        final out = pdfVisibleText(await bytes(report));

        expect(out, contains('Not on this device'));
        expect(
          out,
          contains(
            '1 photo is not on this device and prints as an empty frame.',
          ),
        );
      },
    );

    test('the unavailable note prints with prices hidden', () async {
      const noPrices = InventoryReportOptions(showPrices: false);
      final report = _report([
        reg,
      ], options: noPrices).withPhotos({reg.id: _photos(0, unavailable: 2)});
      final out = pdfVisibleText(await bytes(report, options: noPrices));

      expect(
        out,
        contains('2 photos are not on this device and print as empty frames.'),
      );
    });

    test('no photos anywhere', () async {
      final pdf = await bytes(_report([reg]));
      final out = pdfVisibleText(pdf);

      expect(out, isNot(contains('Photos')));
      expect(out, isNot(contains('not on this device')));
      expect(pdfImageCount(pdf), 0);
    });

    test('part photos', () async {
      final hose = _item('Long hose', parent: reg.id, serial: 'H-77');
      final report = _report([reg, hose]).withPhotos({hose.id: _photos(1)});
      final out = pdfVisibleText(await bytes(report));
      final section = out.substring(out.indexOf('Photos'));

      expect(section, contains('Long hose'));
      expect(section, contains('H-77'));
      expect(section, isNot(contains('SN-4471')));
    });

    test('item heading carries make and serial', () async {
      final report = _report([reg]).withPhotos({reg.id: _photos(1)});
      final out = pdfVisibleText(await bytes(report));
      final section = out.substring(out.indexOf('Photos'));

      expect(section, contains('Primary regulator'));
      expect(section, contains('Apeks XTX50'));
      expect(section, contains('SN-4471'));
    });

    test('nothing in the section is left alone at a page foot', () {
      final wing = _item('Wing', serial: 'HC-30-552');
      final report = _report([
        reg,
        wing,
      ]).withPhotos({reg.id: _photos(4, leftOut: 2), wing.id: _photos(1)});
      final section = inventoryPhotoSection(
        l10n: AppLocalizationsEn(),
        report: report,
        groupTitle: (group) => 'Group',
        images: InventoryPdfImages(),
      );

      // The page may break only between these unsplittable pieces: the
      // title, group heading, first item heading and first row together;
      // the second row with its "+2 more"; the next item with its row.
      expect(section, hasLength(3));
      expect(section, everyElement(isA<pw.Inseparable>()));
    });
  });
}
