import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/equipment_picker_sheet.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/models/equipment_picker_filter.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/not_owned_gear_provider.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_owner_chip.dart';
import 'package:submersion/features/equipment/presentation/widgets/not_owned_badge.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_status_indicator.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/folded_groups.dart';
import '../../../../../helpers/mock_providers.dart';

const _reg = EquipmentItem(
  id: 'reg',
  name: 'Apeks Reg',
  type: EquipmentType.regulator,
);
const _jets = EquipmentItem(
  id: 'jets',
  name: 'Jet Fins',
  type: EquipmentType.fins,
);

EquipmentItem _rental(
  String id, {
  String? name,
  EquipmentType type = EquipmentType.fins,
  String? from,
  String? diverId,
}) => EquipmentItem(
  id: id,
  name: name ?? id,
  type: type,
  diverId: diverId,
  status: EquipmentStatus.rental,
  isActive: false,
  attributes: [
    if (from != null)
      EquipmentAttribute.curated(
        equipmentId: id,
        key: EquipmentAttrKeys.borrowedFrom,
        valueText: from,
      ),
  ],
);

NotOwnedGear _used(EquipmentItem item, [int dives = 0]) => (
  item: item,
  dives: dives,
  lastDive: dives == 0 ? null : DateTime.utc(2026, 12, 3),
);

List<NotOwnedGear> _rentals(int count) => [
  for (var i = 1; i <= count; i++) _used(_rental('Rental $i'), 1),
];

class _FakeRepository extends EquipmentRepository {
  final created = <EquipmentItem>[];

  /// Holds a save until it completes, as a busy database would.
  Completer<void>? gate;

  @override
  Future<EquipmentItem> createEquipmentWithTags(
    EquipmentItem equipment,
    List<String> tagIds,
  ) async {
    await gate?.future;
    created.add(equipment);
    return equipment.copyWith(id: 'created');
  }
}

/// The picker's add row and Not owned section (issue #3326).
void main() {
  final addRow = find.byKey(const ValueKey('equipment-picker-add-not-owned'));
  final showAll = find.byKey(
    const ValueKey('equipment-picker-not-owned-show-all'),
  );
  final scrollable = find
      .descendant(
        of: find.byType(EquipmentPickerSheet),
        matching: find.byType(Scrollable),
      )
      .last;

  late _FakeRepository repository;
  setUp(() => repository = _FakeRepository());

  Future<List<List<EquipmentItem>>> open(
    WidgetTester tester, {
    List<EquipmentItem> owned = const [_reg, _jets],
    List<NotOwnedGear> rentals = const [],
    bool rentalsFail = false,
    bool ownedFail = false,
    bool offer = true,
    EquipmentType? typeFilter,
    Set<String> selected = const {},
    EquipmentPickerFilter filter = EquipmentPickerFilter.none,
    List<Diver> divers = const [],
    Size size = const Size(900, 2400),
    double textScale = 1,
    bool unfold = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final confirmed = <List<EquipmentItem>>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeEquipmentProvider.overrideWith(
            (ref) async => ownedFail ? throw StateError('disk full') : owned,
          ),
          // The dive is Reed's, so their gear is asked for.
          notOwnedGearProvider.overrideWith(
            (ref, diverId) async => rentalsFail
                ? throw StateError('disk full')
                : diverId == 'reed'
                ? rentals
                : const [],
          ),
          equipmentPickerFilterProvider.overrideWith((ref) => filter),
          equipmentRepositoryProvider.overrideWithValue(repository),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          allDiversProvider.overrideWith((ref) async => divers),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          allBuddiesProvider.overrideWith((ref) async => const []),
          allDiveCentersProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (sheetContext) => EquipmentPickerSheet(
                    scrollController: ScrollController(),
                    selectedEquipmentIds: selected,
                    offerNotOwned: offer,
                    typeFilter: typeFilter,
                    notOwnedDiverId: 'reed',
                    onEquipmentConfirmed: (items) {
                      Navigator.of(sheetContext).pop();
                      confirmed.add(items);
                    },
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    if (unfold) await openFoldedGroups(tester);
    return confirmed;
  }

  double top(WidgetTester tester, Finder finder) =>
      tester.getTopLeft(finder).dy;

  testWidgets('a caller that does not ask gets neither row nor section', (
    tester,
  ) async {
    await open(tester, rentals: _rentals(2), offer: false);
    expect(addRow, findsNothing);
    expect(find.text('Not owned'), findsNothing);
    expect(find.text('Rental 1'), findsNothing);
    expect(find.text('Apeks Reg'), findsOneWidget);
  });

  testWidgets('the add row leads, and the section follows the diver\'s gear', (
    tester,
  ) async {
    await open(
      tester,
      rentals: [
        _used(_rental('avanti', name: 'Avanti', from: 'Reef Divers'), 4),
        _used(_rental('bcd', name: 'Zeagle', type: EquipmentType.bcd)),
      ],
    );

    final order = [
      top(tester, addRow),
      top(tester, find.text('Apeks Reg')),
      top(tester, find.text('Not owned')),
      top(tester, find.text('Avanti')),
      top(tester, find.text('Zeagle')),
    ];
    expect(order, [...order]..sort());
    expect(top(tester, find.text('Jet Fins')), lessThan(order[2]));

    expect(find.text('Fins · From Reef Divers · 4 dives'), findsOneWidget);
    // Never used, and from nowhere in particular: the type alone.
    expect(find.text('BCD'), findsOneWidget);
  });

  // One kept with the diver's own gear, so the kit's provider lists it.
  final kept = _rental(
    'kept',
    name: 'Training BCD',
    type: EquipmentType.bcd,
  ).copyWith(isActive: true);
  Finder inRow(String name, Type type) => find.descendant(
    of: find.widgetWithText(CheckboxListTile, name),
    matching: find.byType(type),
  );

  testWidgets('one kept with the diver\'s gear is there, marked', (
    tester,
  ) async {
    await open(tester, owned: [_reg, kept], rentals: _rentals(1));

    expect(find.text('Training BCD'), findsOneWidget);
    // The section's title is a third "Not owned", after the kept one's badge.
    expect(
      top(tester, find.text('Training BCD')),
      lessThan(top(tester, find.text('Not owned').last)),
    );
    expect(inRow('Training BCD', NotOwnedBadge), findsOneWidget);
    expect(inRow('Training BCD', ServiceStatusIndicatorFor), findsNothing);
    expect(inRow('Apeks Reg', NotOwnedBadge), findsNothing);
    // Its section says it already.
    expect(inRow('Rental 1', NotOwnedBadge), findsNothing);
  });

  testWidgets('the Not owned filter lists both kinds, once each', (
    tester,
  ) async {
    await open(
      tester,
      owned: [_reg, kept],
      rentals: _rentals(1),
      filter: const EquipmentPickerFilter(status: EquipmentStatus.rental),
    );
    expect(find.text('Training BCD'), findsOneWidget);
    expect(find.text('Rental 1'), findsOneWidget);
    expect(find.text('Apeks Reg'), findsNothing);
  });

  testWidgets('a planner or a trip offers the kept one alone', (tester) async {
    await open(tester, owned: [_reg, kept], rentals: _rentals(1), offer: false);
    expect(find.text('Training BCD'), findsOneWidget);
    expect(inRow('Training BCD', NotOwnedBadge), findsOneWidget);
    expect(find.text('Rental 1'), findsNothing);
  });

  testWidgets('five show, then all of them', (tester) async {
    await open(tester, rentals: _rentals(7));
    expect(find.textContaining('Rental '), findsNWidgets(5));
    expect(find.text('Show all (7)'), findsOneWidget);

    await tester.tap(showAll);
    await tester.pumpAndSettle();
    expect(find.textContaining('Rental '), findsNWidgets(7));
    expect(showAll, findsNothing);
  });

  testWidgets('five or fewer need no Show all, and none no section', (
    tester,
  ) async {
    await open(tester, rentals: _rentals(5));
    expect(find.textContaining('Rental '), findsNWidgets(5));
    expect(showAll, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester);
    expect(find.text('Not owned'), findsNothing);
    expect(addRow, findsOneWidget);
  });

  testWidgets('a filter lists every match', (tester) async {
    await open(
      tester,
      rentals: [
        _used(_rental('bcd', name: 'Zeagle', type: EquipmentType.bcd), 9),
        ..._rentals(7),
      ],
      filter: const EquipmentPickerFilter(type: EquipmentType.fins),
    );
    expect(find.textContaining('Rental '), findsNWidgets(7));
    expect(find.text('Zeagle'), findsNothing);
    expect(showAll, findsNothing);
  });

  testWidgets('the status filter offers Not owned and lists only it', (
    tester,
  ) async {
    await open(tester, rentals: _rentals(2));

    await tester.tap(find.byIcon(Icons.filter_list));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Not owned'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();

    expect(find.textContaining('Rental '), findsNWidgets(2));
    expect(find.text('Apeks Reg'), findsNothing);
    expect(find.textContaining('No equipment'), findsNothing);
  });

  testWidgets('a tick made under a filter is not hidden by Show all', (
    tester,
  ) async {
    await open(
      tester,
      rentals: [
        ..._rentals(5),
        _used(_rental('bcd', name: 'Zeagle', type: EquipmentType.bcd)),
      ],
      filter: const EquipmentPickerFilter(type: EquipmentType.bcd),
    );
    await tester.tap(find.text('Zeagle'));
    await tester.pumpAndSettle();

    ProviderScope.containerOf(
          tester.element(find.byType(EquipmentPickerSheet)),
        ).read(equipmentPickerFilterProvider.notifier).state =
        EquipmentPickerFilter.none;
    await tester.pumpAndSettle();
    expect(find.text('Zeagle'), findsOneWidget);

    // Unticking it does not pull the row from under the finger.
    await tester.tap(find.text('Zeagle'));
    await tester.pumpAndSettle();
    expect(find.text('Zeagle'), findsOneWidget);
  });

  testWidgets('gear already on the dive is not offered', (tester) async {
    await open(tester, rentals: _rentals(2), selected: {'Rental 1'});
    expect(find.text('Rental 1'), findsNothing);
    expect(find.text('Rental 2'), findsOneWidget);
  });

  testWidgets('a caller after one type is offered only that type', (
    tester,
  ) async {
    await open(
      tester,
      rentals: [
        _used(_rental('Rental fins')),
        _used(_rental('Rental wing', type: EquipmentType.bcd)),
      ],
      typeFilter: EquipmentType.fins,
    );
    expect(find.text('Rental fins'), findsOneWidget);
    expect(find.text('Rental wing'), findsNothing);
  });

  testWidgets('a diver who owns nothing sees what they rented', (tester) async {
    await open(tester, owned: const [], rentals: _rentals(1));
    expect(addRow, findsOneWidget);
    expect(find.text('No equipment yet'), findsOneWidget);
    expect(find.text('Rental 1'), findsOneWidget);
  });

  testWidgets('a diver with no gear at all can still add', (tester) async {
    await open(tester, owned: const []);
    expect(addRow, findsOneWidget);
    expect(find.text('No equipment yet'), findsOneWidget);
    expect(find.text('Not owned'), findsNothing);
  });

  testWidgets('owned and rented gear go on together', (tester) async {
    final confirmed = await open(tester, rentals: _rentals(2));
    await tester.tap(find.text('Apeks Reg'));
    await tester.tap(find.text('Rental 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add 2'));
    await tester.pumpAndSettle();
    expect(confirmed.single.map((e) => e.id), ['reg', 'Rental 2']);
  });

  testWidgets('gear added through the sheet goes on with the ticks', (
    tester,
  ) async {
    final confirmed = await open(
      tester,
      filter: const EquipmentPickerFilter(type: EquipmentType.fins),
    );
    await tester.tap(find.text('Jet Fins'));
    await tester.pumpAndSettle();
    await tester.tap(addRow);
    await tester.pumpAndSettle();

    // The filter's type is already picked.
    await tester.enterText(
      find.byKey(const ValueKey('not-owned-name')),
      'Avanti',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('not-owned-add')));
    await tester.pumpAndSettle();

    expect(confirmed.single.map((e) => e.id), ['jets', 'created']);
    final created = repository.created.single;
    expect((created.type, created.diverId), (EquipmentType.fins, 'reed'));
    expect(find.byType(EquipmentPickerSheet), findsNothing);
  });

  group('closed while the new item is still being saved', () {
    final add = find.byKey(const ValueKey('not-owned-add'));

    /// Asks for the item, then goes back to the picker before it is stored.
    Future<List<List<EquipmentItem>>> addAndGoBack(WidgetTester tester) async {
      repository.gate = Completer<void>();
      final confirmed = await open(
        tester,
        filter: const EquipmentPickerFilter(type: EquipmentType.fins),
      );
      await tester.tap(addRow);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('not-owned-name')),
        'Avanti',
      );
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(add, findsNothing);
      expect(find.byType(EquipmentPickerSheet), findsOneWidget);
      return confirmed;
    }

    testWidgets('it goes on the dive once stored', (tester) async {
      final confirmed = await addAndGoBack(tester);
      repository.gate!.complete();
      await tester.pumpAndSettle();

      expect(confirmed.single.map((e) => e.id), ['created']);
      expect(find.byType(EquipmentPickerSheet), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('a picker closing too leaves the page behind it', (
      tester,
    ) async {
      final confirmed = await addAndGoBack(tester);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Still sliding away.
      expect(find.byType(EquipmentPickerSheet), findsOneWidget);
      repository.gate!.complete();
      await tester.pumpAndSettle();

      expect(repository.created, hasLength(1));
      expect(find.byType(EquipmentPickerSheet), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(confirmed, isEmpty);
    });

    testWidgets('a sheet opened meanwhile stays, and the item is ticked', (
      tester,
    ) async {
      final confirmed = await addAndGoBack(tester);
      await tester.tap(addRow);
      await tester.pumpAndSettle();
      repository.gate!.complete();
      await tester.pumpAndSettle();

      expect(add, findsOneWidget);
      expect(confirmed, isEmpty);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add 1'));
      await tester.pumpAndSettle();
      expect(confirmed.single.map((e) => e.id), ['created']);
    });
  });

  testWidgets('dismissing the sheet keeps the ticks', (tester) async {
    final confirmed = await open(tester);
    await tester.tap(find.text('Apeks Reg'));
    await tester.pumpAndSettle();
    await tester.tap(addRow);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(450, 5));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('not-owned-add')), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Add 1'), findsOneWidget);
    expect(confirmed, isEmpty);
  });

  testWidgets('rentals that cannot be read hide nothing else', (tester) async {
    await open(tester, rentalsFail: true);
    expect(addRow, findsOneWidget);
    expect(find.text('Apeks Reg'), findsOneWidget);
    expect(find.text('Not owned'), findsNothing);
  });

  testWidgets('gear of the diver\'s own that cannot be read leaves the '
      'rest', (tester) async {
    final confirmed = await open(
      tester,
      ownedFail: true,
      rentals: _rentals(1),
      unfold: false,
    );
    expect(find.textContaining('disk full'), findsOneWidget);
    expect(find.text('Rental 1'), findsOneWidget);

    await tester.tap(addRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('not-owned-add')), findsOneWidget);
    expect(confirmed, isEmpty);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
  });

  testWidgets('a rental another profile shared names its owner', (
    tester,
  ) async {
    final t = DateTime(2025);
    await open(
      tester,
      rentals: [_used(_rental('avanti', name: 'Avanti', diverId: 'anna'), 1)],
      divers: [
        Diver(id: 'me', name: 'Me', createdAt: t, updatedAt: t),
        Diver(id: 'anna', name: 'Anna', createdAt: t, updatedAt: t),
      ],
    );
    expect(
      find.descendant(
        of: find.widgetWithText(CheckboxListTile, 'Avanti'),
        matching: find.byType(EquipmentOwnerChip),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a rental shows no service state', (tester) async {
    await open(tester, rentals: _rentals(1));
    Finder serviceIn(String name) => find.descendant(
      of: find.widgetWithText(CheckboxListTile, name),
      matching: find.byType(ServiceStatusIndicatorFor),
    );
    expect(serviceIn('Apeks Reg'), findsOneWidget);
    expect(serviceIn('Rental 1'), findsNothing);
  });

  for (final width in [320.0, 1200.0]) {
    testWidgets('many items fit at $width with large text', (tester) async {
      const long = 'Aqualung Pro HD with integrated weights, size XL';
      await open(
        tester,
        owned: [
          for (var i = 0; i < 100; i++)
            EquipmentItem(id: 'o$i', name: '$long $i', type: EquipmentType.bcd),
        ],
        rentals: [
          for (var i = 0; i < 60; i++)
            _used(
              _rental('r$i', name: '$long r$i', from: 'Blue Hole Dive Center'),
              1200,
            ),
        ],
        size: Size(width, 800),
        textScale: 2,
        unfold: false,
      );
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        showAll,
        700,
        scrollable: scrollable,
        maxScrolls: 200,
      );
      await tester.tap(showAll);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('$long r59'),
        600,
        scrollable: scrollable,
        maxScrolls: 200,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(CheckboxListTile).evaluate().length, lessThan(20));
    });
  }
}
