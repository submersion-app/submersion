import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_catalogue_review_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_identity_provider.dart';
import 'package:submersion/features/settings/presentation/providers/sync_success_provider.dart';

import '../../../../helpers/test_database.dart';

/// The gear catch-up's start (issue #5218): once the catalogue is read,
/// and with sync set up only after a pull completed.
const _record = EquipmentCatalogueRecord(
  id: 'apeks-mtx-r',
  manufacturer: 'Apeks',
  model: 'MTX-R',
  type: EquipmentType.secondStage,
);

final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 11, 29),
    records: const [_record],
  ),
);

void main() {
  late EquipmentRepository repo;

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    repo = EquipmentRepository();
    await repo.createEquipment(
      const EquipmentItem(
        id: 'a',
        name: 'Primary',
        type: EquipmentType.secondStage,
        brand: 'Apeks',
        model: 'MTX-R',
      ),
    );
    await repo.setCatalogueLink(
      'a',
      catalogueId: _record.id,
      answers: EquipmentCatalogueAnswers.empty,
    );
  });
  tearDown(tearDownTestDatabase);

  ProviderContainer container({required bool syncOn, required bool pulled}) {
    final c = ProviderContainer(
      overrides: [
        equipmentRepositoryProvider.overrideWithValue(repo),
        equipmentCatalogueProvider.overrideWith((ref) async => _catalogue),
        syncIdentityProvider.overrideWith((ref) => syncOn ? 's3|a' : ''),
        syncPullsCompletedProvider.overrideWith((ref) => pulled ? 1 : 0),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<bool> seeded() async =>
      (await repo.getEquipmentById('a'))!.catalogueAnswers.seen.isNotEmpty;

  test('runs at once with sync off', () async {
    final c = container(syncOn: false, pulled: false);
    await c.read(equipmentCatalogueProvider.future);
    await c.read(gearCatalogueSeenCatchUpProvider).idle;
    expect(await seeded(), isTrue);
  });

  test('waits for a completed pull', () async {
    final c = container(syncOn: true, pulled: false);
    await c.read(equipmentCatalogueProvider.future);
    await c.read(gearCatalogueSeenCatchUpProvider).idle;
    expect(await seeded(), isFalse);
  });
}
