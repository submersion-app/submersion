import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_query_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_content.dart';
import 'package:submersion/features/equipment/presentation/widgets/move_equipment_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Rental gear has no location (issue #5838), so the gear list's Move to
/// location is offered only for a selection it can move.
void main() {
  const rentalBcd = EquipmentItem(
    id: 'hire',
    name: 'Rental BCD',
    type: EquipmentType.bcd,
    status: EquipmentStatus.rental,
  );
  const fins = EquipmentItem(
    id: 'fin',
    name: 'Jet fins',
    type: EquipmentType.fins,
  );

  test('a rental cannot be moved to a location; the diver\'s own gear can', () {
    expect(canMoveToLocation(rentalBcd), isFalse);
    expect(canMoveToLocation(fins), isTrue);
  });

  Future<void> pumpList(WidgetTester tester, List<EquipmentItem> gear) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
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
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          allEquipmentProvider.overrideWith((ref) async => gear),
          queryFilteredEquipmentIdsProvider.overrideWith(
            (ref, key) async => {for (final e in gear) e.id},
          ),
          equipmentListViewModeProvider.overrideWith(
            (ref) => ListViewMode.detailed,
          ),
        ],
        child: const EquipmentListContent(showAppBar: true),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Whether Move to location can be invoked, wherever the bar put it.
  Future<bool> moveEnabled(WidgetTester tester) async {
    final inline = find.byKey(
      const ValueKey('selection_action_moveToLocation'),
    );
    if (inline.evaluate().isNotEmpty) {
      return tester.widget<IconButton>(inline).onPressed != null;
    }
    await tester.tap(find.byKey(const ValueKey('selection_overflow')));
    await tester.pumpAndSettle();
    final enabled = tester
        .widget<PopupMenuItem<String>>(
          find.byKey(const ValueKey('selection_menu_moveToLocation')),
        )
        .enabled;
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    return enabled;
  }

  testWidgets('Move to location is off for a selection of rentals and on '
      'for the diver\'s own gear', (tester) async {
    await pumpList(tester, const [rentalBcd, fins]);

    // A modifier click starts a selection, as on the desktop.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Rental BCD').first);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(await moveEnabled(tester), isFalse);

    // Swap the selection for the diver's own item.
    await tester.tap(find.text('Jet fins').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rental BCD').first);
    await tester.pumpAndSettle();
    expect(await moveEnabled(tester), isTrue);
  });
}
