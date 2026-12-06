import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_editor.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// A cylinder's fields show rounded values; editing one of them must not
/// write the others back rounded. The dive page's Save marks every value
/// that changed as set by hand (issue #5057), so a rounded transmitter
/// reading would become the diver's and outlast every re-parse.
void main() {
  // A transmitter's 3000 psi and 750 psi, and a size no preset rounds to.
  const tank = DiveTank(
    id: 't',
    volume: 11.0947,
    workingPressure: 206.843,
    startPressure: 206.843,
    endPressure: 51.7107,
    gasMix: GasMix(o2: 32),
  );

  Future<List<DiveTank>> pump(
    WidgetTester tester, {
    AppSettings settings = const AppSettings(),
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
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(settings),
          ),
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
              child: TankEditor(
                tank: tank,
                tankNumber: 1,
                onChanged: changes.add,
                onRemove: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return changes;
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  testWidgets('an edit to one field keeps the others exact', (tester) async {
    final changes = await pump(tester);

    await tester.enterText(field('End Pressure'), '40');

    final edited = changes.last;
    expect(edited.endPressure, 40);
    expect(edited.startPressure, 206.843);
    expect(edited.volume, 11.0947);
    expect(edited.workingPressure, 206.843);
  });

  testWidgets('a value typed back to what it showed keeps the stored one', (
    tester,
  ) async {
    final changes = await pump(tester);

    await tester.enterText(field('Start Pressure'), '200');
    await tester.enterText(field('Start Pressure'), '207');

    expect(changes.last.startPressure, 206.843);
  });

  testWidgets('imperial fields keep the stored bar and litres too', (
    tester,
  ) async {
    final changes = await pump(
      tester,
      settings: const AppSettings(
        pressureUnit: PressureUnit.psi,
        volumeUnit: VolumeUnit.cubicFeet,
      ),
    );

    await tester.enterText(field('End Pressure'), '700');

    final edited = changes.last;
    expect(edited.endPressure, closeTo(48.263, 0.001));
    expect(edited.startPressure, 206.843);
    expect(edited.volume, 11.0947);
    expect(edited.workingPressure, 206.843);
  });
}

class _Presets extends StateNotifier<AsyncValue<List<TankPresetEntity>>>
    implements TankPresetListNotifier {
  _Presets(List<TankPresetEntity> presets) : super(AsyncValue.data(presets));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
