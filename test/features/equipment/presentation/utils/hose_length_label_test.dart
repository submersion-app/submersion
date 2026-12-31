import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_units.dart';
import 'package:submersion/features/equipment/presentation/utils/hose_length_label.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The length a hose row shows while the Equipment page is sorted by hose
/// length (issue #2149).
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  const metric = UnitFormatter(AppSettings());
  const imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));

  EquipmentItem hose({
    double? metres = 0.5588,
    String? unit,
    EquipmentType type = EquipmentType.hose,
    bool withRow = true,
  }) => EquipmentItem(
    id: 'h',
    name: 'LP hose',
    type: type,
    attributes: [
      if (withRow)
        EquipmentAttribute.curated(
          equipmentId: 'h',
          key: EquipmentAttrKeys.hoseLength,
          valueNum: metres,
          valueUnit: unit,
        ),
    ],
  );

  String formatted(EquipmentItem item, UnitFormatter units) =>
      formatAttributeValue(
        item.attr(EquipmentAttrKeys.hoseLength)!,
        EquipmentAttributeCatalog.defFor(EquipmentAttrKeys.hoseLength),
        units,
        l10n,
      );

  test('reads in inches for an imperial diver', () {
    final item = hose();
    final label = hoseLengthLabel(item, imperial, l10n);
    expect(label, formatted(item, imperial));
    expect(label, contains('22'));
    expect(label, contains('in'));
  });

  test('reads in centimetres for a metric diver', () {
    // A hose sold as 56 cm (22 in is 55.88 cm, which reads as 55.9 cm).
    final item = hose(metres: 0.56);
    final label = hoseLengthLabel(item, metric, l10n);
    expect(label, formatted(item, metric));
    expect(label, contains('56'));
    expect(label, contains('cm'));
  });

  test("the hose's own unit wins over the diver's", () {
    final item = hose(unit: 'meters');
    final label = hoseLengthLabel(item, imperial, l10n);
    expect(label, contains('cm'));
  });

  test('a hose with no length row has no label', () {
    expect(hoseLengthLabel(hose(withRow: false), imperial, l10n), isNull);
  });

  test('a length row with no number has no label', () {
    expect(
      hoseLengthLabel(hose(metres: null, unit: 'feet'), imperial, l10n),
      isNull,
    );
  });

  test('gear that is not a hose has no label, even with a stray row', () {
    expect(
      hoseLengthLabel(hose(type: EquipmentType.fins), imperial, l10n),
      isNull,
    );
  });
}
