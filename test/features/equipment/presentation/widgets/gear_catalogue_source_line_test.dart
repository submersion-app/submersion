import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_catalogue_review_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Where a catalogue record's facts came from, as the review sheet and the
/// manufacturer card say it (issue #5118).
EquipmentCatalogueRecord _record(List<EquipmentCatalogueSource> sources) =>
    EquipmentCatalogueRecord(
      id: 'maker-thing',
      manufacturer: 'Maker',
      model: 'Thing',
      type: EquipmentType.computer,
      sources: sources,
    );

EquipmentCatalogueSource _source(
  CataloguePublisher publisher,
  DateTime? checked, {
  Set<String> fields = const {'links.manual'},
}) => EquipmentCatalogueSource(
  url: 'https://example.com/${publisher.name}',
  publisher: publisher,
  checked: checked,
  fields: fields,
);

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  String date(DateTime d) => '${d.year}-${d.month}-${d.day}';

  test('the newest check date of the sources counts', () {
    final summary = catalogueSourceSummary(
      _record([
        _source(CataloguePublisher.libdivecomputer, DateTime.utc(2026, 10, 1)),
        _source(CataloguePublisher.thirdParty, DateTime.utc(2026, 11, 20)),
        _source(CataloguePublisher.thirdParty, null),
      ]),
    );
    expect(summary?.checked, DateTime.utc(2026, 11, 20));
    // The first publisher in rank order names the line.
    expect(summary?.publisher, CataloguePublisher.libdivecomputer);
  });

  test('a libdivecomputer source is named as such', () {
    expect(
      catalogueSourceLine(
        l10n,
        date,
        _record([
          _source(
            CataloguePublisher.libdivecomputer,
            DateTime.utc(2026, 11, 1),
          ),
        ]),
      ),
      l10n.equipment_catalogue_sheetSource(
        l10n.equipment_catalogue_publisher_libdivecomputer,
        '2026-11-1',
      ),
    );
  });

  test('a third-party source is named as such', () {
    expect(
      catalogueSourceLine(
        l10n,
        date,
        _record([
          _source(CataloguePublisher.thirdParty, DateTime.utc(2026, 11, 2)),
        ]),
      ),
      l10n.equipment_catalogue_sheetSource(
        l10n.equipment_catalogue_publisher_thirdParty,
        '2026-11-2',
      ),
    );
  });

  test('a manufacturer source without a url still names the maker', () {
    // A record read from a printed catalogue has no page to link to.
    final record = _record([
      EquipmentCatalogueSource(
        publisher: CataloguePublisher.manufacturer,
        checked: DateTime.utc(2026, 11, 29),
        fields: const {'manufacturer', 'model', 'attributes.lumens'},
      ),
    ]);
    expect(
      catalogueSourceLine(l10n, date, record),
      l10n.equipment_catalogue_sheetSource(
        l10n.equipment_catalogue_publisher_manufacturer,
        '2026-11-29',
      ),
    );
  });

  test('no dated source, no line', () {
    expect(
      catalogueSourceLine(
        l10n,
        date,
        _record([_source(CataloguePublisher.manufacturer, null)]),
      ),
      isNull,
    );
    expect(catalogueSourceLine(l10n, date, _record(const [])), isNull);
  });

  test('an offer row names its attribute key, and only an attribute row', () {
    const attribute = CatalogueOfferRow(
      kind: CatalogueOfferFieldKind.attribute,
      fieldName: 'mount',
      itemValue: null,
      recordValue: 'wrist',
      startTicked: true,
    );
    const brand = CatalogueOfferRow(
      kind: CatalogueOfferFieldKind.brand,
      fieldName: 'brand',
      itemValue: 'maker',
      recordValue: 'Maker',
      startTicked: false,
    );
    expect(attribute.attributeKey, 'mount');
    expect(brand.attributeKey, isNull);
  });
}
