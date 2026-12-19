import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/data/services/dive_computer_item_merge.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_item_merge_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/device_item_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

class _FakeService implements DiveComputerItemMerge {
  List<String>? mergedItemIds;

  /// Thrown by [merge], as when a fold is refused after the registrations
  /// merged.
  Object? failWith;

  @override
  Future<DiveComputerItemMergeResult> merge({
    required List<String> itemIds,
    required String keepItemId,
    List<String> looseComputerIds = const [],
  }) async {
    mergedItemIds = itemIds;
    if (failWith != null) throw failWith!;
    return DiveComputerItemMergeResult(
      keptItemId: keepItemId,
      foldedItemIds: [
        for (final id in itemIds)
          if (id != keepItemId) id,
      ],
      mergedComputerIds: const [],
    );
  }

  @override
  Future<int> countAffectedDives({
    required List<String> itemIds,
    required String keepItemId,
    List<String> looseComputerIds = const [],
  }) async => 7;

  @override
  Future<int> countItemDives(List<String> computerIds) async => 3;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ComputerNotifier extends StateNotifier<AsyncValue<List<DiveComputer>>>
    implements DiveComputerNotifier {
  _ComputerNotifier() : super(const AsyncValue.data([]));

  int refreshes = 0;

  @override
  Future<void> refresh() async => refreshes++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _EquipmentNotifier extends StateNotifier<AsyncValue<List<EquipmentItem>>>
    implements EquipmentListNotifier {
  _EquipmentNotifier() : super(const AsyncValue.data([]));

  int refreshes = 0;

  @override
  Future<void> refresh() async => refreshes++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The UI side of a Dive Computer item merge (issue #5840): the merger
/// refreshes what the merge changed, and the pages offer Merge only for an
/// item the merge accepts.
void main() {
  group('ComputerItemMerger', () {
    late _FakeService service;
    late _ComputerNotifier computers;
    late _EquipmentNotifier equipment;
    late ProviderContainer container;

    setUp(() {
      service = _FakeService();
      computers = _ComputerNotifier();
      equipment = _EquipmentNotifier();
      container = ProviderContainer(
        overrides: [
          diveComputerItemMergeProvider.overrideWithValue(service),
          diveComputerNotifierProvider.overrideWith((ref) => computers),
          equipmentListNotifierProvider.overrideWith((ref) => equipment),
        ],
      );
      addTearDown(container.dispose);
    });

    test(
      'merges through the service and refreshes computers and gear',
      () async {
        final result = await container
            .read(computerItemMergerProvider)
            .merge(itemIds: ['hand', 'ti'], keepItemId: 'hand');

        expect(service.mergedItemIds, ['hand', 'ti']);
        expect(result.foldedItemIds, ['ti']);
        expect(computers.refreshes, 1);
        expect(equipment.refreshes, 1);
      },
    );

    test(
      'a merge that fails partway still refreshes computers and gear',
      () async {
        // The service commits step by step, so a failure can follow writes
        // that the lists must show.
        service.failWith = StateError('Could not fold equipment ti');

        await expectLater(
          container
              .read(computerItemMergerProvider)
              .merge(itemIds: ['hand', 'ti'], keepItemId: 'hand'),
          throwsStateError,
        );

        expect(computers.refreshes, 1);
        expect(equipment.refreshes, 1);
      },
    );

    test('counts an item\'s dives through the service', () async {
      expect(
        await container.read(computerItemMergerProvider).countItemDives([
          'c1',
          'c2',
        ]),
        3,
      );
    });

    test('counts affected dives through the service', () async {
      expect(
        await container
            .read(computerItemMergerProvider)
            .countAffectedDives(itemIds: ['hand', 'ti'], keepItemId: 'hand'),
        7,
      );
    });
  });

  group('computerItemMergeableProvider', () {
    const hand = EquipmentItem(
      id: 'hand',
      diverId: 'me',
      name: 'Shearwater Perdix 2',
      type: EquipmentType.computer,
    );

    Future<bool> mergeable(
      String itemId,
      List<ComputerItem> items, {
      String? activeDiverId = 'me',
    }) async {
      final container = ProviderContainer(
        overrides: [
          computerItemsProvider.overrideWith((ref) async => items),
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => activeDiverId,
          ),
        ],
      );
      addTearDown(container.dispose);
      return container.read(computerItemMergeableProvider(itemId).future);
    }

    test('an owned computer item is mergeable', () async {
      expect(
        await mergeable('hand', [
          (item: hand, computers: const <DiveComputer>[]),
        ]),
        isTrue,
      );
    });

    test('an item the Dive Computers list leaves out is not', () async {
      expect(await mergeable('hand', const []), isFalse);
    });

    test("another diver's shared computer is not", () async {
      expect(
        await mergeable('hand', [
          (
            item: hand.copyWith(diverId: 'wife'),
            computers: const <DiveComputer>[],
          ),
        ]),
        isFalse,
      );
    });
  });
  test('the default provider builds the merge service', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      container.read(diveComputerItemMergeProvider),
      isA<DiveComputerItemMerge>(),
    );
  });
}
