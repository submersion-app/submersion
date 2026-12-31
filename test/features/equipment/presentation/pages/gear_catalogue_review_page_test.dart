import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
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
import 'package:submersion/features/equipment/presentation/pages/gear_catalogue_review_page.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_catalogue_review_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The page that checks existing gear against the catalogue (issue #5196).
const _mtx = EquipmentCatalogueRecord(
  id: 'apeks-mtx-r',
  manufacturer: 'Apeks',
  model: 'MTX-R',
  type: EquipmentType.secondStage,
  attributes: {'dry_weight_kg': 0.2},
  links: EquipmentCatalogueLinks(product: 'https://example.com/mtx-r'),
);

final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 11, 29),
    records: const [_mtx],
  ),
);

EquipmentItem _item(String id, String name, String model) => EquipmentItem(
  id: id,
  name: name,
  type: EquipmentType.secondStage,
  brand: 'Apeks',
  model: model,
);

/// Applies what it is given to its items, as the real writes would.
class _FakeService implements GearCatalogueApplyService {
  _FakeService(this.items);

  List<EquipmentItem> items;
  final applied = <GearCatalogueApplyRequest>[];

  /// Skips every request, as the real write does for an item changed
  /// since the list was built.
  bool skipAll = false;

  /// Fails every write, as a full disk would.
  bool failAll = false;
  final rejected = <String>[];

  @override
  Future<int> apply(
    List<GearCatalogueApplyRequest> requests, {
    required EquipmentCatalogue catalogue,
    String? diverId,
    bool settleUnticked = true,
  }) async {
    if (failAll) throw StateError('disk full');
    if (skipAll) return 0;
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
  Future<void> notSame(GearCataloguePair pair, {String? diverId}) async {
    rejected.add(pair.item.id);
    items = [
      for (final item in items)
        item.id == pair.item.id
            ? item.copyWith(
                catalogueAnswers: item.catalogueAnswers.withNotSame(
                  pair.record.id,
                ),
              )
            : item,
    ];
  }

  final declined = <String>[];

  @override
  Future<void> noThanks(GearCataloguePair pair, {String? diverId}) async {
    declined.add(pair.item.id);
    items = [
      for (final item in items)
        item.id == pair.item.id
            ? item.copyWith(
                catalogueAnswers: item.catalogueAnswers
                    .withDeclined(pair.record.id, [
                      for (final row in pair.offer.rows)
                        if (row.startTicked) row.fieldName,
                    ]),
              )
            : item,
    ];
  }
}

void main() {
  late String? savedIntl;
  setUp(() {
    savedIntl = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
  });
  tearDown(() => Intl.defaultLocale = savedIntl);

  Future<_FakeService> pumpPage(
    WidgetTester tester,
    List<EquipmentItem> items, {
    WeightUnit weight = WeightUnit.kilograms,
    bool failing = false,
    EquipmentCatalogue? catalogue,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.reset);
    final service = _FakeService(items);
    final settings = MockSettingsNotifier();
    await settings.setWeightUnit(weight);
    final overrides = await getBaseOverrides(settingsNotifier: settings);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          allEquipmentProvider.overrideWith(
            (ref) async =>
                failing ? throw StateError('unreadable') : service.items,
          ),
          equipmentCatalogueProvider.overrideWith(
            (ref) async => catalogue ?? _catalogue,
          ),
          gearCatalogueApplyServiceProvider.overrideWithValue(service),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
        ].cast(),
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: GearCatalogueReviewPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return service;
  }

  final exact = _item('a', 'Primary', 'MTX-R');
  final near = _item('b', 'Octopus', 'MTX-R 2nd stage');

  testWidgets('the page lists both sections with counts', (tester) async {
    await pumpPage(tester, [exact, near]);
    expect(find.text('Catalogue details for your gear'), findsOneWidget);
    expect(find.text('Same model (1)'), findsOneWidget);
    expect(find.text('Check these (1)'), findsOneWidget);
    expect(find.text('Apply (1)'), findsOneWidget);
  });

  testWidgets("a row names item, record and what it adds, in the diver's "
      'units', (tester) async {
    await pumpPage(tester, [near], weight: WeightUnit.pounds);
    expect(find.text('Octopus'), findsOneWidget);
    expect(find.textContaining('Apeks MTX-R 2nd stage'), findsOneWidget);
    expect(find.text('Catalogue: Apeks MTX-R'), findsOneWidget);
    final adds = find.textContaining('Adds: manufacturer links, Dry weight');
    expect(adds, findsOneWidget);
    expect((tester.widget(adds) as Text).data, contains('lb'));
  });

  testWidgets('a misspelled item says what applying corrects', (tester) async {
    final service = await pumpPage(
      tester,
      [
        const EquipmentItem(
          id: 'c',
          name: 'Computer',
          type: EquipmentType.computer,
          brand: 'Shearwatr',
          model: 'Perdx 2',
        ),
      ],
      catalogue: EquipmentCatalogue(
        EquipmentCatalogueFile(
          format: 1,
          generatedAt: DateTime.utc(2026, 12, 23),
          records: const [
            EquipmentCatalogueRecord(
              id: 'perdix-2',
              manufacturer: 'Shearwater',
              model: 'Perdix 2',
              type: EquipmentType.computer,
              links: EquipmentCatalogueLinks(
                product: 'https://example.com/perdix-2',
              ),
            ),
          ],
        ),
      ),
    );
    expect(find.text('Check these (1)'), findsOneWidget);
    expect(find.text('Catalogue: Shearwater Perdix 2'), findsOneWidget);
    expect(
      find.text('Corrects: Brand Shearwater, Model Perdix 2'),
      findsOneWidget,
    );
    expect(find.text('Adds: manufacturer links'), findsOneWidget);
    // Never applied unasked: the row starts unticked.
    expect(find.text('Apply (0)'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply (1)'));
    await tester.pumpAndSettle();
    expect(service.applied.single.ticked, {'brand', 'model'});
  });

  testWidgets('an exact match does not repeat the record', (tester) async {
    await pumpPage(tester, [exact]);
    expect(find.textContaining('Catalogue:'), findsNothing);
  });

  testWidgets('Apply writes the ticked rows and shows the count', (
    tester,
  ) async {
    final service = await pumpPage(tester, [exact, near]);
    await tester.tap(find.text('Apply (1)'));
    await tester.pumpAndSettle();
    expect(service.applied.single.pair.item.id, 'a');
    expect(find.text('Updated 1 item'), findsOneWidget);
    expect(find.text('Same model (1)'), findsNothing);
    expect(find.text('Check these (1)'), findsOneWidget);
  });

  testWidgets('a section tick ticks its rows', (tester) async {
    await pumpPage(tester, [exact, near]);
    await tester.tap(
      find.byKey(const ValueKey('gear-review-section-checkThese')),
    );
    await tester.pump();
    expect(find.text('Apply (2)'), findsOneWidget);
  });

  testWidgets('tapping a row opens the review sheet and Not this model '
      'removes it', (tester) async {
    final service = await pumpPage(tester, [exact, near]);
    await tester.tap(find.text('Octopus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not this model'));
    await tester.pumpAndSettle();
    expect(service.rejected, ['b']);
    expect(find.text('Octopus'), findsNothing);
    expect(find.text('Primary'), findsOneWidget);
  });

  testWidgets("the sheet's Apply applies that row alone", (tester) async {
    final service = await pumpPage(tester, [exact, near]);
    await tester.tap(find.text('Octopus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply 1'));
    await tester.pumpAndSettle();
    expect(service.applied.single.pair.item.id, 'b');
    expect(find.text('Updated 1 item'), findsOneWidget);
  });

  testWidgets('the empty state shows with no pairs', (tester) async {
    await pumpPage(tester, [_item('c', 'Spare', 'Unknown 9')]);
    expect(
      find.text(
        'Nothing in the catalogue matches your gear yet. New models arrive '
        'with catalogue updates.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Apply'), findsNothing);
  });

  testWidgets('a linked item turns new details down with No thanks', (
    tester,
  ) async {
    final linked = exact.copyWith(catalogueId: 'apeks-mtx-r');
    final service = await pumpPage(tester, [linked]);
    expect(find.text('Same model (1)'), findsOneWidget);
    await tester.tap(find.text('Primary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No thanks'));
    await tester.pumpAndSettle();
    expect(service.declined, ['a']);
    expect(find.text('Primary'), findsNothing);
  });

  testWidgets('gear that cannot be read says so, not that nothing matches', (
    tester,
  ) async {
    await pumpPage(tester, [exact], failing: true);
    expect(
      find.text('Could not read your gear or the catalogue'),
      findsOneWidget,
    );
    expect(find.textContaining('Nothing in the catalogue'), findsNothing);
  });

  testWidgets('an Apply that writes nothing says why', (tester) async {
    final service = await pumpPage(tester, [exact]);
    service.skipAll = true;
    await tester.tap(find.text('Apply (1)'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Nothing was updated. The gear changed since this list was made, '
        'or needs its brand and model.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Updated'), findsNothing);
  });

  testWidgets("a row's tick adds it to the Apply", (tester) async {
    await pumpPage(tester, [exact, near]);
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is Checkbox && w.semanticLabel == 'Octopus',
      ),
    );
    await tester.pump();
    expect(find.text('Apply (2)'), findsOneWidget);
  });

  testWidgets('a write that fails says so and keeps the rows', (tester) async {
    final service = await pumpPage(tester, [exact]);
    service.failAll = true;
    await tester.tap(find.text('Apply (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Could not apply the changes'), findsOneWidget);
    expect(find.text('Primary'), findsOneWidget);
    // The list takes another write once the failed one is over.
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });

  group('updates (issue #5218)', () {
    const weighed = EquipmentCatalogueRecord(
      id: 'apeks-mtx-r',
      manufacturer: 'Apeks',
      model: 'MTX-R',
      type: EquipmentType.secondStage,
      attributes: {'dry_weight_kg': 0.25, 'cold_water_rated': true},
    );
    final corrected = EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 29),
        records: const [weighed],
      ),
    );

    /// Linked, dry weight typed as 0.22 kg while the record said 0.2 kg
    /// (it now says 0.25 kg), cold water rating empty.
    final updated = _item('u', 'Spare', 'MTX-R').copyWith(
      catalogueId: weighed.id,
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: 'u',
          key: 'dry_weight_kg',
          valueNum: 0.22,
        ),
      ],
      catalogueAnswers: EquipmentCatalogueAnswers.empty.withSeen(
        weighed.id,
        DateTime.utc(2026, 5, 1),
        {'brand': 'Apeks', 'model': 'MTX-R', 'dry_weight_kg': 0.2},
      ),
    );

    testWidgets('the Updated section sits between the others', (tester) async {
      await pumpPage(tester, [exact, near, updated], catalogue: corrected);
      final same = tester.getTopLeft(find.text('Same model (1)')).dy;
      final upd = tester
          .getTopLeft(find.text('Updated in the catalogue (1)'))
          .dy;
      final check = tester.getTopLeft(find.text('Check these (1)')).dy;
      expect(same < upd && upd < check, isTrue);
    });

    testWidgets("changes read in the diver's units", (tester) async {
      await pumpPage(
        tester,
        [updated],
        weight: WeightUnit.pounds,
        catalogue: corrected,
      );
      final changed = find.textContaining('Changed: Dry weight');
      expect(changed, findsOneWidget);
      final text = (tester.widget(changed) as Text).data!;
      expect(text, contains('lb'));
      expect(text, contains('yours'));
      expect(text, isNot(contains('kg')));
    });

    testWidgets('the list leaves an unticked update offered', (tester) async {
      final service = await pumpPage(tester, [updated], catalogue: corrected);
      // The empty cold water rating ticks the row; the update stays unticked.
      await tester.tap(find.text('Apply (1)'));
      await tester.pumpAndSettle();
      final stored = service.items.single;
      expect(
        stored.attributes
            .firstWhere((a) => a.key == 'cold_water_rated')
            .valueNum,
        1,
      );
      expect(
        stored.attributes.firstWhere((a) => a.key == 'dry_weight_kg').valueNum,
        0.22,
      );
      expect(find.text('Updated in the catalogue (1)'), findsOneWidget);
    });
  });
}
