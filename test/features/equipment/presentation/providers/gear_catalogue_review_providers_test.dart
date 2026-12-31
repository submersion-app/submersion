import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/catalogue/gear_catalogue_apply_service.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_apply.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_pairing.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_catalogue_review_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';

/// The review list's state and the gear list notice (issue #5196).
EquipmentCatalogueRecord _record(
  String id,
  String model, {
  Map<String, Object> attributes = const {'cold_water_rated': true},
}) => EquipmentCatalogueRecord(
  id: id,
  manufacturer: 'Apeks',
  model: model,
  type: EquipmentType.secondStage,
  attributes: attributes,
);

EquipmentCatalogue _catalogue(List<EquipmentCatalogueRecord> records) =>
    EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 29),
        records: records,
      ),
    );

EquipmentItem _item(String id, String model) => EquipmentItem(
  id: id,
  name: 'Reg $id',
  type: EquipmentType.secondStage,
  brand: 'Apeks',
  model: model,
);

/// Records what was applied and applies it to the items as the real write
/// would, so the pairs found again leave them out.
class _FakeService implements GearCatalogueApplyService {
  _FakeService(this.items);

  List<EquipmentItem> items;
  final applied = <GearCatalogueApplyRequest>[];

  @override
  Future<int> apply(
    List<GearCatalogueApplyRequest> requests, {
    required EquipmentCatalogue catalogue,
    String? diverId,
    bool settleUnticked = true,
  }) async {
    applied.addAll(requests);
    items = [
      for (final item in items)
        if (requests.where((r) => r.pair.item.id == item.id).firstOrNull
            case final r?)
          gearItemWithCatalogueApplied(
            item,
            r.pair.offer,
            r.ticked,
            settleUnticked: settleUnticked,
          )
        else
          item,
    ];
    return requests.length;
  }

  @override
  Future<void> notSame(GearCataloguePair pair, {String? diverId}) async {}

  @override
  Future<void> noThanks(GearCataloguePair pair, {String? diverId}) async {}
}

/// Preferences whose writes fail, as a full disk would.
class _FailingPrefs implements SharedPreferences {
  @override
  List<String>? getStringList(String key) => null;

  @override
  Future<bool> setStringList(String key, List<String> value) =>
      Future.error(StateError('disk full'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  ({ProviderContainer container, _FakeService service}) setUpContainer({
    required List<EquipmentItem> items,
    required EquipmentCatalogue catalogue,
    String diverId = 'd1',
    bool currentDiverSet = true,
    bool failRefresh = false,
    SharedPreferences? preferences,
  }) {
    final service = _FakeService(items);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences ?? prefs),
        currentDiverIdProvider.overrideWith((ref) {
          final notifier = MockCurrentDiverIdNotifier();
          if (currentDiverSet) notifier.setCurrentDiver(diverId);
          return notifier;
        }),
        // As the real list does: the gear is read for the validated diver.
        allEquipmentProvider.overrideWith((ref) async {
          await ref.watch(validatedCurrentDiverIdProvider.future);
          // After a write, when asked to: the gear cannot be read again.
          if (failRefresh && service.applied.isNotEmpty) {
            throw StateError('unreadable');
          }
          return service.items;
        }),
        equipmentCatalogueProvider.overrideWith((ref) async => catalogue),
        gearCatalogueApplyServiceProvider.overrideWithValue(service),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => diverId),
      ],
    );
    addTearDown(container.dispose);
    return (container: container, service: service);
  }

  Future<GearCatalogueReviewState> loaded(ProviderContainer container) async {
    container.listen(gearCatalogueReviewNotifierProvider, (_, _) {});
    await container.read(gearCataloguePairsProvider.future);
    return container.read(gearCatalogueReviewNotifierProvider);
  }

  final mtx = _record('apeks-mtx-r', 'MTX-R');

  test('Same model rows start ticked, Check these unticked', () async {
    final (:container, service: _) = setUpContainer(
      items: [_item('a', 'MTX-R'), _item('b', 'MTX-R 2nd stage')],
      catalogue: _catalogue([mtx]),
    );
    final state = await loaded(container);
    expect(state.pairs, hasLength(2));
    expect(state.ticked, {'a'});
  });

  test('gear not owned is left out of the review (#3326)', () async {
    final (:container, service: _) = setUpContainer(
      items: [
        _item('a', 'MTX-R'),
        _item(
          'rent',
          'MTX-R',
        ).copyWith(status: EquipmentStatus.rental, isActive: false),
      ],
      catalogue: _catalogue([mtx]),
    );
    final state = await loaded(container);
    expect([for (final p in state.pairs) p.item.id], ['a']);
  });

  group('a refresh while the review is open (issue #5770)', () {
    late ProviderContainer container;
    late _FakeService service;
    GearCatalogueReviewState state() =>
        container.read(gearCatalogueReviewNotifierProvider);

    /// The list for one item, found again after each [rename].
    Future<void> open(String model) async {
      (:container, :service) = setUpContainer(
        items: [_item('e1', model)],
        catalogue: _catalogue([_record('tericas', 'Tericas')]),
      );
      container.listen(gearCatalogueReviewNotifierProvider, (_, _) {});
      await container.read(gearCataloguePairsProvider.future);
      await pumpEventQueue();
    }

    Future<void> rename(String model) async {
      service.items = [_item('e1', model)];
      container.invalidate(allEquipmentProvider);
      await container.read(gearCataloguePairsProvider.future);
      await pumpEventQueue();
      expect(state().pairs.single.item.model, model);
    }

    void toggle() => container
        .read(gearCatalogueReviewNotifierProvider.notifier)
        .toggle('e1');

    test('a row that gains a correction loses its tick', () async {
      await open('Tericas');
      expect(state().ticked, {'e1'});

      await rename('Tericos');
      expect(state().pairs.single.kind, GearPairKind.checkThese);
      expect(state().ticked, isEmpty);
    });

    test('a correction the diver ticked stays ticked until it is over '
        'another spelling', () async {
      await open('Tericos');
      toggle();
      await rename('Tericos');
      expect(state().ticked, {'e1'});

      await rename('Tericus');
      expect(state().ticked, isEmpty);
    });

    test('a row the diver un-ticked stays so through a correction', () async {
      await open('Tericas');
      toggle();
      await rename('Tericos');
      await rename('Tericas');
      expect(state().ticked, isEmpty);
    });
  });

  test('applyTicked writes ticked rows and refreshes', () async {
    final (:container, :service) = setUpContainer(
      items: [_item('a', 'MTX-R'), _item('b', 'MTX-R 2nd stage')],
      catalogue: _catalogue([mtx]),
    );
    await loaded(container);
    final notifier = container.read(
      gearCatalogueReviewNotifierProvider.notifier,
    );
    expect(await notifier.applyTicked(), 1);
    expect(service.applied.single.pair.item.id, 'a');
    expect(service.applied.single.ticked, {'cold_water_rated'});
    final state = container.read(gearCatalogueReviewNotifierProvider);
    expect(state.pairs.map((p) => p.item.id), ['b']);
    expect(state.ticked, isEmpty);
    expect(state.isWriting, isFalse);
  });

  test('a section tick ticks every row, then none', () async {
    final (:container, service: _) = setUpContainer(
      items: [_item('a', 'MTX-R'), _item('b', 'MTX-R 2nd stage')],
      catalogue: _catalogue([mtx]),
    );
    await loaded(container);
    final notifier = container.read(
      gearCatalogueReviewNotifierProvider.notifier,
    );
    notifier.toggleSection(GearPairKind.checkThese);
    expect(container.read(gearCatalogueReviewNotifierProvider).ticked, {
      'a',
      'b',
    });
    notifier.toggleSection(GearPairKind.checkThese);
    expect(container.read(gearCatalogueReviewNotifierProvider).ticked, {'a'});
  });

  test('the notice counts only while a pair is unseen', () async {
    final (:container, service: _) = setUpContainer(
      items: [_item('a', 'MTX-R')],
      catalogue: _catalogue([mtx]),
    );
    await container.read(gearCataloguePairsProvider.future);
    expect(container.read(gearCatalogueNoticeCountProvider), 1);
    final pairs = container.read(gearCataloguePairsProvider).value!;
    container
        .read(gearCatalogueNoticeSeenNotifierProvider.notifier)
        .dismiss(pairs.map((p) => p.key));
    expect(container.read(gearCatalogueNoticeCountProvider), 0);
  });

  test('dismissing remembers the pairs per diver', () async {
    final first = setUpContainer(
      items: [_item('a', 'MTX-R')],
      catalogue: _catalogue([mtx]),
    );
    final pairs = await first.container.read(gearCataloguePairsProvider.future);
    first.container
        .read(gearCatalogueNoticeSeenNotifierProvider.notifier)
        .dismiss(pairs.map((p) => p.key));
    await pumpEventQueue();
    expect(prefs.getStringList('gear_catalogue_notice_seen_d1'), [
      pairs.single.key,
    ]);
    final other = setUpContainer(
      items: [_item('a', 'MTX-R')],
      catalogue: _catalogue([mtx]),
      diverId: 'd2',
    );
    await other.container.read(gearCataloguePairsProvider.future);
    expect(other.container.read(gearCatalogueNoticeCountProvider), 1);
    final again = setUpContainer(
      items: [_item('a', 'MTX-R')],
      catalogue: _catalogue([mtx]),
    );
    await again.container.read(gearCataloguePairsProvider.future);
    expect(again.container.read(gearCatalogueNoticeCountProvider), 0);
  });

  test('a grown offer shows the notice again', () async {
    final before = setUpContainer(
      items: [_item('a', 'MTX-R')],
      catalogue: _catalogue([mtx]),
    );
    final pairs = await before.container.read(
      gearCataloguePairsProvider.future,
    );
    before.container
        .read(gearCatalogueNoticeSeenNotifierProvider.notifier)
        .dismiss(pairs.map((p) => p.key));
    await pumpEventQueue();
    final grown = setUpContainer(
      items: [_item('a', 'MTX-R')],
      catalogue: _catalogue([
        _record(
          'apeks-mtx-r',
          'MTX-R',
          attributes: const {'cold_water_rated': true, 'dry_weight_kg': 0.2},
        ),
      ]),
    );
    await grown.container.read(gearCataloguePairsProvider.future);
    expect(grown.container.read(gearCatalogueNoticeCountProvider), 1);
  });

  // With no diver chosen the pairs are the default diver's, so the
  // dismissal is kept under that diver, not the shared key.
  test('a dismissal is kept under the diver whose pairs they are', () async {
    final (:container, service: _) = setUpContainer(
      items: [_item('a', 'MTX-R')],
      catalogue: _catalogue([mtx]),
      currentDiverSet: false,
    );
    final pairs = await container.read(gearCataloguePairsProvider.future);
    container
        .read(gearCatalogueNoticeSeenNotifierProvider.notifier)
        .dismiss(pairs.map((p) => p.key));
    await pumpEventQueue();
    expect(prefs.getStringList('gear_catalogue_notice_seen_d1'), [
      pairs.single.key,
    ]);
    expect(prefs.getStringList('gear_catalogue_notice_seen'), isNull);
  });

  test('applyTicked with nothing ticked writes nothing', () async {
    final (:container, :service) = setUpContainer(
      items: [_item('b', 'MTX-R 2nd stage')],
      catalogue: _catalogue([mtx]),
    );
    await loaded(container);
    final notifier = container.read(
      gearCatalogueReviewNotifierProvider.notifier,
    );
    expect(await notifier.applyTicked(), isNull);
    expect(service.applied, isEmpty);
  });

  test('a write stands when the pairs cannot be found again', () async {
    final (:container, :service) = setUpContainer(
      items: [_item('a', 'MTX-R')],
      catalogue: _catalogue([mtx]),
      failRefresh: true,
    );
    await loaded(container);
    final notifier = container.read(
      gearCatalogueReviewNotifierProvider.notifier,
    );
    expect(await notifier.applyTicked(), 1);
    expect(service.applied, hasLength(1));
    expect(
      container.read(gearCatalogueReviewNotifierProvider).isWriting,
      isFalse,
    );
  });

  test('a dismissal that cannot be stored still hides the notice', () async {
    final (:container, service: _) = setUpContainer(
      items: [_item('a', 'MTX-R')],
      catalogue: _catalogue([mtx]),
      preferences: _FailingPrefs(),
    );
    final pairs = await container.read(gearCataloguePairsProvider.future);
    container
        .read(gearCatalogueNoticeSeenNotifierProvider.notifier)
        .dismiss(pairs.map((p) => p.key));
    await pumpEventQueue();
    expect(container.read(gearCatalogueNoticeCountProvider), 0);
  });

  test('the apply service is built on the gear repository', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(gearCatalogueApplyServiceProvider),
      isA<GearCatalogueApplyService>(),
    );
    expect(GearCatalogueApplyService(), isA<GearCatalogueApplyService>());
  });

  test('Apply counts only rows that apply something (issue #5218)', () {
    final weighed = _record(
      'apeks-mtx-r',
      'MTX-R',
      attributes: const {'dry_weight_kg': 0.25},
    );
    // Linked, with a dry weight the diver typed: its only change is an
    // update that starts unticked.
    final typed = _item('a', 'MTX-R').copyWith(
      catalogueId: weighed.id,
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: 'a',
          key: 'dry_weight_kg',
          valueNum: 0.22,
        ),
      ],
      catalogueAnswers: EquipmentCatalogueAnswers.empty.withSeen(
        weighed.id,
        DateTime.utc(2026, 5, 1),
        {'dry_weight_kg': 0.2},
      ),
    );
    final pair = findGearCataloguePairs([typed], _catalogue([weighed])).single;
    expect(pair.kind, GearPairKind.updated);
    final state = GearCatalogueReviewState(pairs: [pair], ticked: {'a'});
    expect(state.tickedCount, 0);
  });

  test(
    'a row whose correction changes again starts afresh (issue #5218)',
    () async {
      EquipmentCatalogueRecord weighed(double kg) =>
          _record('apeks-mtx-r', 'MTX-R', attributes: {'dry_weight_kg': kg});
      // Linked, holding the 0.2 kg the record said in May.
      final item = _item('a', 'MTX-R').copyWith(
        catalogueId: 'apeks-mtx-r',
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: 'a',
            key: 'dry_weight_kg',
            valueNum: 0.2,
          ),
        ],
        catalogueAnswers: EquipmentCatalogueAnswers.empty.withSeen(
          'apeks-mtx-r',
          DateTime.utc(2026, 5, 1),
          {'dry_weight_kg': 0.2},
        ),
      );
      var catalogue = _catalogue([weighed(0.25)]);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          allEquipmentProvider.overrideWith((ref) async => [item]),
          equipmentCatalogueProvider.overrideWith((ref) async => catalogue),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
        ],
      );
      addTearDown(container.dispose);
      var state = await loaded(container);
      expect(state.ticked, {'a'});
      // The diver unticks the 0.25 kg correction.
      container.read(gearCatalogueReviewNotifierProvider.notifier).toggle('a');
      // A newer catalogue says 0.3 kg: a correction the diver has not judged.
      catalogue = _catalogue([weighed(0.3)]);
      container.invalidate(equipmentCatalogueProvider);
      await container.read(gearCataloguePairsProvider.future);
      await Future<void>.delayed(Duration.zero);
      state = container.read(gearCatalogueReviewNotifierProvider);
      expect(state.pairs.single.offer.updates.single.recordValue, 0.3);
      expect(state.ticked, {'a'});
    },
  );
}
