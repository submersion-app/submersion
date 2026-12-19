import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_connection_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_item_merge_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_field.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/device_item_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/models/entity_table_config.dart';
import 'package:submersion/shared/providers/entity_table_config_providers.dart';
import 'package:submersion/shared/selection/selection_controller.dart';

import '../../../../helpers/equipment_query_fakes.dart';
import '../../../../helpers/fake_computer_item_merger.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

class _TableConfig extends EntityTableConfigNotifier<EquipmentField> {
  _TableConfig()
    : super(
        defaultConfig: EntityTableViewConfig<EquipmentField>(
          columns: [
            EntityTableColumnConfig(
              field: EquipmentField.itemName,
              isPinned: true,
            ),
          ],
        ),
        fieldFromName: EquipmentFieldAdapter.instance.fieldFromName,
      );
}

class _Notifier extends StateNotifier<AsyncValue<List<EquipmentItem>>>
    implements EquipmentListNotifier {
  _Notifier() : super(const AsyncValue.data([]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The Equipment list's Merge (issue #5840): Dive Computer items the diver
/// owns can be merged where the duplicates are seen.
void main() {
  final perdix = DiveComputer(
    id: 'c1',
    name: 'Shearwater Research Perdix 2 Ti',
    serialNumber: '1A2B3C4D',
    equipmentId: 'ti',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
  const hand = EquipmentItem(
    id: 'hand',
    diverId: 'me',
    name: 'Shearwater Perdix 2',
    type: EquipmentType.computer,
  );
  const ti = EquipmentItem(
    id: 'ti',
    diverId: 'me',
    name: 'Shearwater Research Perdix 2 Ti',
    type: EquipmentType.computer,
  );
  const reg = EquipmentItem(
    id: 'reg',
    diverId: 'me',
    name: 'Apeks XTX50',
    type: EquipmentType.regulator,
  );
  const shared = EquipmentItem(
    id: 'theirs',
    diverId: 'wife',
    name: 'Teric',
    type: EquipmentType.computer,
  );
  const wanted = EquipmentItem(
    id: 'wish',
    diverId: 'me',
    name: 'Perdix X',
    type: EquipmentType.computer,
    status: EquipmentStatus.wanted,
  );
  const items = [hand, ti, reg, shared, wanted];

  late FakeComputerItemMerger merger;
  late SelectionController selection;

  Future<void> pump(WidgetTester tester) async {
    merger = FakeComputerItemMerger();
    selection = SelectionController();
    addTearDown(selection.dispose);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          equipmentListNotifierProvider.overrideWith((ref) => _Notifier()),
          allDiversProvider.overrideWith((ref) async => const []),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          equipmentByStatusProvider.overrideWith((ref, status) => items),
          activeEquipmentProvider.overrideWith((ref) async => items),
          allEquipmentProvider.overrideWith((ref) async => items),
          fakeEquipmentQueryIds(),
          equipmentListViewModeProvider.overrideWith(
            (ref) => ListViewMode.detailed,
          ),
          equipmentTableConfigProvider.overrideWith((ref) => _TableConfig()),
          highlightedEquipmentIdProvider.overrideWith((ref) => null),
          computerItemsProvider.overrideWith(
            (ref) async => [
              (item: hand, computers: const <DiveComputer>[]),
              (item: ti, computers: [perdix]),
              (item: shared, computers: const <DiveComputer>[]),
            ],
          ),
          computerItemMergerProvider.overrideWithValue(merger),
          allDiveComputerConnectionsProvider.overrideWith(
            (ref) async => const <String, List<DiveComputerConnection>>{},
          ),
        ],
        child: EquipmentListContent(
          showAppBar: true,
          selectionController: selection,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> check(WidgetTester tester, List<String> ids) async {
    selection.enterExplicit();
    for (final id in ids) {
      selection.toggle(id);
    }
    await tester.pumpAndSettle();
  }

  Future<PopupMenuItem<String>?> mergeItem(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('selection_overflow')));
    await tester.pumpAndSettle();
    final finder = find.byKey(const ValueKey('selection_menu_merge'));
    final item = finder.evaluate().isEmpty
        ? null
        : tester.widget<PopupMenuItem<String>>(finder);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    return item;
  }

  testWidgets('Merge is enabled for two owned computer items', (tester) async {
    await pump(tester);
    await check(tester, ['hand', 'ti']);

    expect((await mergeItem(tester))?.enabled, isTrue);
  });

  testWidgets('Merge is disabled when a regulator is checked', (tester) async {
    await pump(tester);
    await check(tester, ['hand', 'ti', 'reg']);

    expect((await mergeItem(tester))?.enabled, isFalse);
  });

  testWidgets("Merge is disabled for another diver's shared computer", (
    tester,
  ) async {
    await pump(tester);
    await check(tester, ['hand', 'theirs']);

    expect((await mergeItem(tester))?.enabled, isFalse);
  });

  testWidgets('Merge is disabled for a Wanted hand-added computer', (
    tester,
  ) async {
    await pump(tester);
    await check(tester, ['hand', 'wish']);

    expect((await mergeItem(tester))?.enabled, isFalse);
  });

  testWidgets('Merge opens the sheet and ends the selection', (tester) async {
    await pump(tester);
    await check(tester, ['hand', 'ti']);

    await tester.tap(find.byKey(const ValueKey('selection_overflow')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection_menu_merge')));
    await tester.pumpAndSettle();

    expect(find.text('Added by hand'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('merge_keep_hand')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merge_confirm')));
    await tester.pumpAndSettle();

    expect(merger.keptItemId, 'hand');
    expect(merger.itemIds, unorderedEquals(['hand', 'ti']));
    expect(selection.value.isActive, isFalse);
  });
}
