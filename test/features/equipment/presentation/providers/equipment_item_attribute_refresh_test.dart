import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart'
    show AppDatabase, EquipmentAttributesCompanion, EquipmentCompanion;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/firmware/data/firmware_update_recorder.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// An item's page reads [equipmentItemProvider], which hydrates the item's
/// attributes. Logging a firmware update writes only `equipment_attributes`
/// (issue #5796), as do a cell slot, an install date and a sync pull, so the
/// provider must refresh on an attribute-only write, not just on `equipment`
/// writes.
void main() {
  late SharedPreferences prefs;
  late AppDatabase db;
  late String diverId;
  final now = DateTime(2026, 6, 1).millisecondsSinceEpoch;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = await setUpTestDatabase();
    final diver = await DiverRepository().createDiver(
      Diver(
        id: '',
        name: 'D',
        isDefault: true,
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
      ),
    );
    diverId = diver.id;
    await prefs.setString(currentDiverIdKey, diverId);
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertItem(
    String id,
    String type, {
    bool isActive = true,
    String status = 'active',
  }) => db
      .into(db.equipment)
      .insert(
        EquipmentCompanion(
          id: Value(id),
          diverId: Value(diverId),
          name: Value(id),
          type: Value(type),
          isActive: Value(isActive),
          status: Value(status),
          createdAt: Value(now),
          updatedAt: Value(now),
        ),
      );

  ProviderContainer newContainer() {
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 150 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  test('equipmentItemProvider shows a logged firmware update on an item '
      'with no dive computer registration', () async {
    await insertItem('rb', 'rebreather');
    final container = newContainer();
    final sub = container.listen(equipmentItemProvider('rb'), (_, _) {});
    addTearDown(sub.close);

    String? installed() =>
        container.read(equipmentItemProvider('rb')).value?.firmwareVersion;

    await until(() => container.read(equipmentItemProvider('rb')).hasValue);
    expect(container.read(equipmentItemProvider('rb')).value, isNotNull);
    expect(installed(), isNull);

    await FirmwareUpdateRecorder().logUpdate(
      equipmentId: 'rb',
      version: '97',
      date: DateTime(2026, 6, 2),
    );

    await until(() => installed() == '97');
    expect(installed(), '97');
  });

  test(
    'retiredEquipmentProvider refreshes on an attribute-only write',
    () async {
      await insertItem('old', 'hose', isActive: false, status: 'retired');
      final container = newContainer();
      final sub = container.listen(retiredEquipmentProvider, (_, _) {});
      addTearDown(sub.close);

      String? hoseType() => container
          .read(retiredEquipmentProvider)
          .value
          ?.singleOrNull
          ?.attrText('hose_type');

      await until(() => container.read(retiredEquipmentProvider).hasValue);
      expect(container.read(retiredEquipmentProvider).value, hasLength(1));
      expect(hoseType(), isNull);

      await db
          .into(db.equipmentAttributes)
          .insert(
            EquipmentAttributesCompanion(
              id: const Value('attr_old_hose_type'),
              equipmentId: const Value('old'),
              attrKey: const Value('hose_type'),
              valueText: const Value('hp'),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );

      await until(() => hoseType() == 'hp');
      expect(hoseType(), 'hp');
    },
  );
}
