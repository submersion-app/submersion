import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart' hide TankPresets;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/export/pdf/passport_label_pdf_export_service.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_passport_repository.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_payload_codec.dart';
import 'package:submersion/features/cylinder_passports/presentation/utils/print_passport_labels.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  Future<void> seed(
    String id,
    String type, {
    String? serial,
    String? brand,
    String? model,
    String status = 'active',
  }) async {
    final t = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: id,
            name: id == 'tank' ? 'Faber 12' : 'Apeks',
            type: type,
            serialNumber: Value(serial),
            brand: Value(brand),
            model: Value(model),
            status: Value(status),
            createdAt: t,
            updatedAt: t,
          ),
        );
  }

  // UnitFormatter localises the decimal separator from Intl.defaultLocale,
  // so pin it for the English-formatted spec lines below.
  late String? savedIntlLocale;
  setUp(() async {
    savedIntlLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
    db = await setUpTestDatabase();
    await seed('tank', 'tank', serial: 'F123');
    await seed('reg', 'regulator');
    await EquipmentRepository().saveAttributes('tank', [
      EquipmentAttribute.curated(
        equipmentId: 'tank',
        key: EquipmentAttrKeys.identifier,
        valueText: 'S12-A',
      ),
      EquipmentAttribute.curated(
        equipmentId: 'tank',
        key: EquipmentAttrKeys.volumeL,
        valueNum: 12,
      ),
      EquipmentAttribute.curated(
        equipmentId: 'tank',
        key: EquipmentAttrKeys.workingPressureBar,
        valueNum: 232,
      ),
      EquipmentAttribute.curated(
        equipmentId: 'tank',
        key: EquipmentAttrKeys.tankMaterial,
        valueText: 'steel',
      ),
    ]);
  });
  tearDown(() async {
    Intl.defaultLocale = savedIntlLocale;
    await tearDownTestDatabase();
  });

  /// Pumps a button that prints labels for [ids] and returns what reached
  /// the exporter, or null when it was never called.
  Future<List<PassportLabelData>?> printVia(
    WidgetTester tester,
    List<String> ids, {
    MockSettingsNotifier? settings,
  }) async {
    List<PassportLabelData>? exported;
    final overrides = await getBaseOverrides(settingsNotifier: settings);
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => printPassportLabels(
              context,
              ref,
              ids,
              export: (labels, origin, _) async => exported = labels,
            ),
            child: const Text('print'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('print'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    return exported;
  }

  testWidgets('a mixed selection prints both kinds (issue #2652)', (
    tester,
  ) async {
    await tester.runAsync(
      () => seed(
        'reg2',
        'regulator',
        serial: 'AB1',
        brand: 'Apeks',
        model: 'XTX50',
      ),
    );
    final labels = await printVia(tester, ['reg2', 'tank']);
    expect(labels, hasLength(2));
    final gear = labels!.first;
    expect(gear.title, 'Apeks');
    expect(gear.subtitle, 'Apeks XTX50');
    expect(gear.specLine, 'Regulator, AB1');
    final gearId = await tester.runAsync(
      () => CylinderPassportRepository().getPassportId('reg2'),
    );
    expect(gearId, isNotNull);
    expect(gear.url, startsWith('https://submersion.app/g#f=1&p=$gearId'));
    final label = labels.last;
    expect(label.title, 'Faber 12');
    expect(label.subtitle, 'S12-A F123');
    expect(label.specLine, '12 L, 232 bar, Steel');

    final minted = await tester.runAsync(
      () => CylinderPassportRepository().getPassportId('tank'),
    );
    expect(minted, isNotNull);
    expect(
      label.url,
      startsWith('${PassportPayloadCodec.httpsPrefix}#f=1&p=$minted'),
    );
  });

  /// Seeds an 11.1 L / 207 bar aluminium 80 with no material, so its spec
  /// line is the tank size and working pressure alone.
  Future<void> seedAl80(WidgetTester tester) => tester.runAsync(() async {
    await seed('al80', 'tank');
    await EquipmentRepository().saveAttributes('al80', [
      EquipmentAttribute.curated(
        equipmentId: 'al80',
        key: EquipmentAttrKeys.volumeL,
        valueNum: 11.1,
      ),
      EquipmentAttribute.curated(
        equipmentId: 'al80',
        key: EquipmentAttrKeys.workingPressureBar,
        valueNum: 207,
      ),
    ]);
  });

  testWidgets('tank volume keeps its decimal in liters', (tester) async {
    await seedAl80(tester);
    final labels = await printVia(tester, ['al80']);
    expect(labels!.single.specLine, '11.1 L, 207 bar');
  });

  testWidgets('tank volume reads as rated gas capacity in cubic feet', (
    tester,
  ) async {
    await seedAl80(tester);
    final settings = MockSettingsNotifier();
    await settings.setVolumeUnit(VolumeUnit.cubicFeet);
    final labels = await printVia(tester, ['al80'], settings: settings);
    final rated = TankPresets.matchBySpecs(11.1, 207)!.ratedCapacityCuft!;
    expect(labels!.single.specLine, startsWith('${rated.round()} cuft, '));
  });

  testWidgets('a label reads in the cylinder\'s own units for a metric diver '
      '(issue #4534)', (tester) async {
    await tester.runAsync(() async {
      await seed('al80', 'tank');
      await EquipmentRepository().saveAttributes('al80', [
        EquipmentAttribute.curated(
          equipmentId: 'al80',
          key: EquipmentAttrKeys.volumeL,
          valueNum: 11.1,
          valueUnit: 'cubicFeet',
        ),
        EquipmentAttribute.curated(
          equipmentId: 'al80',
          key: EquipmentAttrKeys.workingPressureBar,
          valueNum: 207,
          valueUnit: 'psi',
        ),
      ]);
    });
    final labels = await printVia(tester, ['al80']);
    final rated = TankPresets.matchBySpecs(11.1, 207)!.ratedCapacityCuft!;
    expect(labels!.single.specLine, '${rated.round()} cuft, 3002 psi');
  });

  testWidgets('a cylinder not owned prints from its passport (#5838)', (
    tester,
  ) async {
    await tester.runAsync(() => seed('shop', 'tank', status: 'rental'));
    expect(await printVia(tester, ['shop']), hasLength(1));
  });

  for (final status in ['wanted', 'rental']) {
    testWidgets('a selection of only $status gear exports nothing', (
      tester,
    ) async {
      await tester.runAsync(() => seed('wish', 'regulator', status: status));
      expect(await printVia(tester, ['wish']), isNull);
    });
  }

  testWidgets('labels follow the selection order', (tester) async {
    await tester.runAsync(() => seed('spare', 'tank', serial: 'S9'));
    final labels = await printVia(tester, ['spare', 'reg', 'tank']);
    expect(
      [for (final l in labels!) Uri.parse(l.url).path],
      ['/c', '/g', '/c'],
    );
  });

  testWidgets('the share sheet anchors on the given widget', (tester) async {
    Rect? origin;
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Consumer(
          builder: (context, ref, _) => Center(
            child: Builder(
              builder: (buttonContext) => SizedBox(
                width: 120,
                height: 40,
                child: TextButton(
                  onPressed: () => printPassportLabels(
                    context,
                    ref,
                    ['tank'],
                    anchor: buttonContext,
                    export: (labels, at, _) async => origin = at,
                  ),
                  child: const Text('print'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('print'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(origin, tester.getRect(find.byType(SizedBox).last));
  });
}
