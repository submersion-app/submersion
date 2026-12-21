import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_editor.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// A Surface Supply row asks only for what a hose has (issue #5753).
void main() {
  Future<List<DiveTank>> pump(
    WidgetTester tester,
    DiveTank tank, {
    bool showRole = true,
    bool feedBack = false,
    Set<String> takenSlots = const {},
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final presets = [
      for (final p in TankPresets.all) TankPresetEntity.fromBuiltIn(p),
    ];
    final changes = <DiveTank>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          tankPresetListNotifierProvider.overrideWith(
            (ref) => _Presets(presets),
          ),
          tankPresetsProvider.overrideWith((ref) => Future.value(presets)),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              // With [feedBack], the host stores each reported tank and
              // hands it back, as the dive editor's rows do.
              child: StatefulBuilder(
                builder: (context, setState) => TankEditor(
                  tank: feedBack && changes.isNotEmpty ? changes.last : tank,
                  tankNumber: 1,
                  onChanged: (t) => setState(() => changes.add(t)),
                  onRemove: () {},
                  showRole: showRole,
                  takenTripCylinderIds: takenSlots,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return changes;
  }

  // The role menu is longer than the test window, so its last items are
  // never built: pick through the field's own callback, as a tap would.
  Future<void> pickRole(WidgetTester tester, TankRole to) async {
    tester
        .widget<DropdownButtonFormField<TankRole>>(
          find.byType(DropdownButtonFormField<TankRole>),
        )
        .onChanged!(to);
    await tester.pumpAndSettle();
  }

  testWidgets('a hose row shows role, regulator, gas and MOD only', (
    tester,
  ) async {
    await pump(tester, const DiveTank(id: 't', role: TankRole.surfaceSupply));

    expect(find.byKey(const Key('tank-preset-dropdown')), findsNothing);
    expect(find.widgetWithText(TextField, 'Volume'), findsNothing);
    expect(find.widgetWithText(TextField, 'Start Pressure'), findsNothing);
    expect(find.widgetWithText(TextField, 'End Pressure'), findsNothing);
    expect(find.text('Save as preset'), findsNothing);
    expect(find.byKey(const Key('tank-scan-tag')), findsNothing);
    expect(find.byKey(const Key('tank-from-own-cylinder')), findsNothing);

    expect(find.byKey(const ValueKey('tank-role-surfaceSupply')), findsOne);
    // Headed by what it is, not as a numbered cylinder.
    expect(find.text('Cylinder 1'), findsNothing);
    expect(find.text('Surface Supply'), findsWidgets);
    expect(find.widgetWithText(TextField, 'O2'), findsOneWidget);
    expect(find.textContaining('MOD'), findsWidgets);
  });

  testWidgets('switching back restores what was typed', (tester) async {
    final changes = await pump(
      tester,
      const DiveTank(
        id: 't',
        volume: 12,
        startPressure: 200,
        endPressure: 50,
        material: TankMaterial.steel,
      ),
    );

    await pickRole(tester, TankRole.surfaceSupply);
    expect(changes.last.role, TankRole.surfaceSupply);
    expect(changes.last.volume, isNull);
    expect(changes.last.startPressure, isNull);
    expect(changes.last.endPressure, isNull);
    expect(changes.last.material, isNull);

    await pickRole(tester, TankRole.backGas);
    expect(changes.last.role, TankRole.backGas);
    expect(changes.last.volume, 12);
    expect(changes.last.startPressure, 200);
    expect(changes.last.endPressure, 50);
    expect(changes.last.material, TankMaterial.steel);
  });

  testWidgets('a template whose role is hidden keeps its cylinder fields', (
    tester,
  ) async {
    // Bulk edit's "Role by position" hides the template's role: one left on
    // Surface Supply must not hide the size or report it as null, or the
    // bulk write clears every selected cylinder's size.
    final changes = await pump(
      tester,
      const DiveTank(id: 't', volume: 12, role: TankRole.surfaceSupply),
      showRole: false,
    );

    expect(find.widgetWithText(TextField, 'Volume'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'O2'), '32');
    expect(changes.last.volume, 12);
  });

  testWidgets('a slot taken while it was a hose is given up (#5753)', (
    tester,
  ) async {
    // A hose's link no longer counts as taken, so another tank may take the
    // slot; turned back into a cylinder, this row gives it up rather than
    // share it.
    final changes = await pump(
      tester,
      const DiveTank(
        id: 't',
        role: TankRole.surfaceSupply,
        tripCylinderId: 'slot',
      ),
      feedBack: true,
      takenSlots: {'slot'},
    );

    await pickRole(tester, TankRole.backGas);
    expect(changes.last.role, TankRole.backGas);
    expect(changes.last.tripCylinderId, isNull);
  });

  testWidgets('a trip-linked tank keeps its fields through a hose switch', (
    tester,
  ) async {
    // The dive editor feeds each reported tank back: a link change it saw
    // would read as the page filling the row and reload every field.
    final changes = await pump(
      tester,
      const DiveTank(
        id: 't',
        volume: 12,
        startPressure: 200,
        endPressure: 50,
        tripCylinderId: 'slot',
      ),
      feedBack: true,
    );

    await pickRole(tester, TankRole.surfaceSupply);
    expect(changes.last.volume, isNull);
    await pickRole(tester, TankRole.backGas);

    expect(changes.last.volume, 12);
    expect(changes.last.startPressure, 200);
    expect(changes.last.endPressure, 50);
    expect(changes.last.tripCylinderId, 'slot');
  });
}

class _Presets extends StateNotifier<AsyncValue<List<TankPresetEntity>>>
    implements TankPresetListNotifier {
  _Presets(List<TankPresetEntity> presets) : super(AsyncValue.data(presets));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
