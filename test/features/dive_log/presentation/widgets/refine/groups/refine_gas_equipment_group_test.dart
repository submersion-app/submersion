import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_log/presentation/widgets/searchable_filter_dropdown.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/refine/groups/refine_gas_equipment_group.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/models/equipment_attr_condition.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';

import '../../../../../../helpers/mock_providers.dart';
import 'group_test_host.dart';

bool _allSelected(WidgetTester tester, Key key) => tester
    .widget<FilterChip>(
      find.descendant(of: find.byKey(key), matching: find.byType(FilterChip)),
    )
    .selected;

void main() {
  const hoseHp = EquipmentAttrCondition(
    key: 'hose_type',
    choices: {'hp'},
    types: {EquipmentType.hose},
  );
  const hoseItem = EquipmentItem(
    id: 'h',
    name: 'Gauge hose',
    type: EquipmentType.hose,
  );
  final now = DateTime(2026, 6, 1);
  final computers = [
    // No serial (#1064): firmware that never reports one must still be
    // offered, since attribution rides the computer id.
    DiveComputer(id: 'c1', name: 'Perdix', createdAt: now, updatedAt: now),
    DiveComputer(
      id: 'c2',
      name: 'Teric',
      serialNumber: 'SN9',
      createdAt: now,
      updatedAt: now,
    ),
  ];
  final diveTypes = [
    DiveTypeEntity(id: 'wreck', name: 'Wreck', createdAt: now, updatedAt: now),
    DiveTypeEntity(id: 'shore', name: 'Shore', createdAt: now, updatedAt: now),
    DiveTypeEntity(id: 'night', name: 'Night', createdAt: now, updatedAt: now),
  ];

  Future<GroupHarness> pump(
    WidgetTester tester, {
    DiveFilterState initial = const DiveFilterState(),
    List<EquipmentItem> gear = const [],
    AppSettings settings = const AppSettings(),
  }) async => pumpGroup(
    tester,
    (d, on) => RefineGasEquipmentGroup(draft: d, onChanged: on),
    initial: initial,
    baseOverrides: await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(settings),
    ),
    overrides: [
      diveTypesProvider.overrideWith((ref) async => diveTypes),
      allDiveComputersProvider.overrideWith((ref) async => computers),
      allEquipmentProvider.overrideWith((ref) async => gear),
    ],
  );

  // The chips pick a dive's gas class from its bottom gas (issue #5510).
  testWidgets('gas chips: Air, Nitrox, Trimix, All', (tester) async {
    final h = await pump(tester);
    expect(find.text('Gas Mix'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Air'));
    await tester.pump();
    expect(h.draft.gasClass, DiveGasClass.air);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Nitrox'));
    await tester.pump();
    expect(h.draft.gasClass, DiveGasClass.nitrox);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Trimix'));
    await tester.pump();
    expect(h.draft.gasClass, DiveGasClass.trimix);
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pump();
    expect(h.draft.gasClass, isNull);
  });

  testWidgets('suit thickness writes beside a gear condition', (tester) async {
    final h = await pump(
      tester,
      initial: const DiveFilterState(equipmentAttrConditions: [hoseHp]),
      gear: [hoseItem],
    );
    await tester.enterText(
      find.byKey(const ValueKey('refine-suit-min')),
      '2.5',
    );
    await tester.pump();
    expect(h.draft.equipmentAttrConditions, [
      EquipmentAttrCondition.suitThickness(min: 2.5),
      hoseHp,
    ]);
  });

  testWidgets('suit thickness hydrates and a typo keeps the bound', (
    tester,
  ) async {
    final h = await pump(
      tester,
      initial: DiveFilterState(
        equipmentAttrConditions: [
          EquipmentAttrCondition.suitThickness(min: 5, max: 7),
        ],
      ),
    );
    final min = find.byKey(const ValueKey('refine-suit-min'));
    expect(
      tester
          .widget<TextField>(
            find.descendant(of: min, matching: find.byType(TextField)),
          )
          .controller!
          .text,
      '5',
    );
    await tester.enterText(min, '5..');
    await tester.pump();
    expect(h.draft.equipmentAttrConditions, [
      EquipmentAttrCondition.suitThickness(min: 5, max: 7),
    ]);
  });

  testWidgets('switching the gear category clears its chips', (tester) async {
    final h = await pump(
      tester,
      initial: const DiveFilterState(equipmentAttrConditions: [hoseHp]),
      gear: [
        hoseItem,
        const EquipmentItem(
          id: 'g',
          name: 'Gloves',
          type: EquipmentType.gloves,
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('diveFilter_gearCategory')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gloves').last);
    await tester.pumpAndSettle();
    expect(h.draft.equipmentAttrConditions, isEmpty);
  });

  testWidgets('equipment chips toggle; a duplicated id deselects fully', (
    tester,
  ) async {
    final h = await pump(
      tester,
      initial: const DiveFilterState(equipmentIds: ['h', 'h']),
      gear: [hoseItem],
    );
    await tester.tap(find.widgetWithText(FilterChip, 'Gauge hose'));
    await tester.pump();
    expect(h.draft.equipmentIds, isEmpty);
    await tester.tap(find.widgetWithText(FilterChip, 'Gauge hose'));
    await tester.pump();
    expect(h.draft.equipmentIds, ['h']);
  });

  testWidgets('the equipment All chip clears a duplicated id fully', (
    tester,
  ) async {
    final h = await pump(
      tester,
      initial: const DiveFilterState(equipmentIds: ['h', 'h']),
      gear: [hoseItem],
    );
    expect(_allSelected(tester, kRefineEquipmentAllChipKey), isFalse);
    await tester.tap(find.byKey(kRefineEquipmentAllChipKey));
    await tester.pump();
    expect(h.draft.equipmentIds, isEmpty);
    expect(_allSelected(tester, kRefineEquipmentAllChipKey), isTrue);
  });

  testWidgets('a held item with no gear left keeps the row and its All chip', (
    tester,
  ) async {
    final h = await pump(
      tester,
      initial: const DiveFilterState(equipmentIds: ['gone']),
    );
    expect(_allSelected(tester, kRefineEquipmentAllChipKey), isFalse);
    await tester.tap(find.byKey(kRefineEquipmentAllChipKey));
    await tester.pump();
    expect(h.draft.equipmentIds, isEmpty);
  });

  // Review Focus 3 (the sheet's #1064 rules).
  test('a deleted computer resolves to all computers on apply', () {
    const d = DiveFilterState(computerId: 'gone');
    expect(
      RefineGasEquipmentGroup.resolveOnApply(
        d,
        AsyncValue.data(computers),
      ).computerId,
      isNull,
    );
    expect(
      RefineGasEquipmentGroup.resolveOnApply(
        const DiveFilterState(computerId: 'c1'),
        AsyncValue.data(computers),
      ).computerId,
      'c1',
    );
    expect(
      RefineGasEquipmentGroup.resolveOnApply(
        d,
        const AsyncValue<List<DiveComputer>>.loading(),
      ).computerId,
      'gone',
    );
  });

  test('declares its fields', () {
    expect(RefineGasEquipmentGroup.fields, {
      'diveTypeId',
      'gasClass',
      'tankConfigurations',
      'tankExtras',
      'equipmentIds',
      'equipmentAttrConditions',
      'computerId',
    });
  });

  // #1091 (ported from the Filter sheet): suit thickness keeps decimals, and
  // a comma means what the diver's locale says it means.
  testWidgets('suit thickness keeps decimals and reads a decimal comma', (
    tester,
  ) async {
    final h = await pump(
      tester,
      initial: DiveFilterState(
        equipmentAttrConditions: [
          EquipmentAttrCondition.suitThickness(min: 2.5),
        ],
      ),
    );
    expect(find.widgetWithText(TextField, '2.5'), findsOneWidget);
    final previousLocale = Intl.defaultLocale;
    addTearDown(() => Intl.defaultLocale = previousLocale);
    Intl.defaultLocale = 'fr';
    await tester.enterText(
      find.byKey(const ValueKey('refine-suit-max')),
      '7,5',
    );
    await tester.pump();
    expect(h.draft.equipmentAttrConditions, [
      EquipmentAttrCondition.suitThickness(min: 2.5, max: 7.5),
    ]);
  });

  testWidgets('a comma is thousands under a dot-decimal locale', (
    tester,
  ) async {
    final previousLocale = Intl.defaultLocale;
    addTearDown(() => Intl.defaultLocale = previousLocale);
    Intl.defaultLocale = 'en_US';
    final h = await pump(tester);
    await tester.enterText(
      find.byKey(const ValueKey('refine-suit-max')),
      '1,250',
    );
    await tester.pump();
    expect(h.draft.equipmentAttrConditions.single.max, 1250);
  });

  Finder fieldShowing(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(TextField));

  Future<void> pick(WidgetTester tester, String all, String hit) async {
    await tester.tap(fieldShowing(all));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(searchableFilterOptionsKey),
        matching: find.text(hit),
      ),
    );
    await tester.pumpAndSettle();
  }

  // #1064: every computer is offered, serial or not.
  const wishItem = EquipmentItem(
    id: 'w',
    name: 'Dream wing',
    type: EquipmentType.bcd,
    status: EquipmentStatus.wanted,
    isActive: false,
  );

  testWidgets('wishlist gear gets no equipment chip (#2025)', (tester) async {
    await pump(tester, gear: [hoseItem, wishItem]);
    expect(find.widgetWithText(FilterChip, 'Gauge hose'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Dream wing'), findsNothing);
  });

  testWidgets('wishlist gear already in the filter keeps its chip (#2025)', (
    tester,
  ) async {
    await pump(
      tester,
      initial: const DiveFilterState(equipmentIds: ['w']),
      gear: [hoseItem, wishItem],
    );
    // Shown so the diver can see, and clear, what the filter holds.
    expect(find.widgetWithText(FilterChip, 'Dream wing'), findsOneWidget);
  });

  testWidgets('a computer with no serial is offered and picks', (tester) async {
    final h = await pump(tester);
    await pick(tester, 'All computers', 'Perdix');
    expect(h.draft.computerId, 'c1');
  });

  group('tank configuration (#3804)', () {
    const configurations = [
      'Single backmount',
      'Twin backmount',
      'Sidemount',
      'Sidemount rebreather',
      'Rebreather',
      'Other',
      'No cylinders logged',
    ];
    const extras = ['Stage(s)', 'Deco gas', 'Multi-gas'];

    testWidgets('every option is offered with nothing selected', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Cylinder configuration'), findsOneWidget);
      expect(find.text('Cylinder extras'), findsOneWidget);
      for (final label in [...configurations, ...extras]) {
        final chip = tester.widget<FilterChip>(
          find.widgetWithText(FilterChip, label),
        );
        expect(chip.selected, isFalse, reason: label);
      }
    });

    // Issue #5785: one chip per card row, Sidemount rebreather beside
    // Sidemount so the two read together.
    testWidgets('tank configuration chips include Sidemount rebreather after '
        'Sidemount', (tester) async {
      await pump(tester);
      final labels = [
        for (final chip in tester.widgetList<FilterChip>(
          find.byType(FilterChip),
        ))
          if (chip.label case Text(:final data?)) data,
      ];
      final sidemount = labels.indexOf('Sidemount');
      expect(sidemount, isNonNegative);
      expect(labels[sidemount + 1], 'Sidemount rebreather');
    });

    testWidgets('chips add and remove on one axis', (tester) async {
      final h = await pump(tester);
      await tester.tap(find.widgetWithText(FilterChip, 'Sidemount'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilterChip, 'Rebreather'));
      await tester.pump();
      expect(h.draft.tankConfigurations, [
        TankBaseConfiguration.sidemount,
        TankBaseConfiguration.rebreather,
      ]);

      await tester.tap(find.widgetWithText(FilterChip, 'Sidemount'));
      await tester.pump();
      expect(h.draft.tankConfigurations, [TankBaseConfiguration.rebreather]);
    });

    testWidgets('an extra writes its own axis', (tester) async {
      final h = await pump(tester);
      await tester.ensureVisible(find.widgetWithText(FilterChip, 'Deco gas'));
      await tester.tap(find.widgetWithText(FilterChip, 'Deco gas'));
      await tester.pump();
      expect(h.draft.tankExtras, [TankConfigurationExtra.decoGas]);
      expect(h.draft.tankConfigurations, isEmpty);
    });

    testWidgets('each axis leads with an All chip, ticked when clear', (
      tester,
    ) async {
      await pump(tester);
      expect(_allSelected(tester, kRefineTankConfigAllChipKey), isTrue);
      expect(_allSelected(tester, kRefineTankExtrasAllChipKey), isTrue);
    });

    testWidgets('an axis All chip clears only its own axis', (tester) async {
      final h = await pump(
        tester,
        initial: const DiveFilterState(
          tankConfigurations: [TankBaseConfiguration.sidemount],
          tankExtras: [TankConfigurationExtra.stages],
        ),
      );
      await tester.tap(find.byKey(kRefineTankConfigAllChipKey));
      await tester.pump();
      expect(h.draft.tankConfigurations, isEmpty);
      expect(h.draft.tankExtras, [TankConfigurationExtra.stages]);

      await tester.ensureVisible(find.byKey(kRefineTankExtrasAllChipKey));
      await tester.tap(find.byKey(kRefineTankExtrasAllChipKey));
      await tester.pump();
      expect(h.draft.tankExtras, isEmpty);
    });

    test('each axis counts once toward the group', () {
      expect(
        RefineGasEquipmentGroup.activeCount(
          const DiveFilterState(
            tankConfigurations: [
              TankBaseConfiguration.sidemount,
              TankBaseConfiguration.other,
            ],
            tankExtras: [TankConfigurationExtra.stages],
          ),
        ),
        2,
      );
    });
  });

  testWidgets('a dive type pick writes its id', (tester) async {
    final h = await pump(tester);
    await pick(tester, 'All types', 'Wreck');
    expect(h.draft.diveTypeId, 'wreck');
  });

  testWidgets('favourite dive types lead the type options (#4413)', (
    tester,
  ) async {
    await pump(
      tester,
      settings: const AppSettings(favouriteDiveTypeIds: {'night'}),
    );
    final dropdown = tester.widget<SearchableFilterDropdown<String>>(
      find.byWidgetPredicate(
        (w) =>
            w is SearchableFilterDropdown<String> &&
            w.allOptionLabel == 'All types',
      ),
    );
    expect(
      [for (final o in dropdown.options) o.label],
      ['Night', 'Wreck', 'Shore'],
    );
  });

  testWidgets('a hidden favourite keeps its place in the type options', (
    tester,
  ) async {
    await pump(
      tester,
      settings: const AppSettings(
        favouriteDiveTypeIds: {'night'},
        hiddenBuiltInIds: {
          'diveTypes': {'night'},
        },
      ),
    );
    final dropdown = tester.widget<SearchableFilterDropdown<String>>(
      find.byWidgetPredicate(
        (w) =>
            w is SearchableFilterDropdown<String> &&
            w.allOptionLabel == 'All types',
      ),
    );
    expect(
      [for (final o in dropdown.options) o.label],
      ['Wreck', 'Shore', 'Night'],
    );
  });
}
