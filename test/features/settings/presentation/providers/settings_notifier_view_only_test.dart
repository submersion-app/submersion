import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/first_day_of_week.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/database/view_only_write_guard.dart';
import 'package:submersion/core/presentation/startup_brightness.dart';
import 'package:submersion/core/utils/coordinates/coordinate_format.dart';
import 'package:submersion/core/view_only/trusted_writes.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/data/view_only_settings_overlay.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';
import '../../../../helpers/view_only_database.dart';

/// Units, language and theme are this browser's own in view only (issue
/// #4165); every other setting follows the library, and none is written.
void main() {
  late SharedPreferences prefs;
  late AppDatabase db;
  late String diverId;
  late List<String> refused;
  final repository = DiverSettingsRepository();

  Future<String> addDiver(String name) async {
    final now = DateTime.now();
    final diver = await DiverRepository().createDiver(
      Diver(id: '', name: name, createdAt: now, updatedAt: now),
    );
    return diver.id;
  }

  setUp(() async {
    db = await setUpViewOnlyTestDatabase();
    diverId = await addDiver('A');
    await repository.getOrCreateSettingsForDiver(diverId);
    SharedPreferences.setMockInitialValues({currentDiverIdKey: diverId});
    prefs = await SharedPreferences.getInstance();
    refused = [];
    final refusals = ViewOnlyRefusals.instance.stream.listen(refused.add);
    addTearDown(refusals.cancel);
    ViewOnlyMode.instance.debugActive = true;
  });
  tearDown(() async {
    applyGlobalTestDefaults();
    await tearDownTestDatabase();
  });

  /// The app as it starts: a fresh container over the same browser.
  Future<ProviderContainer> open() async {
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    container.listen(settingsProvider, (_, _) {});
    await container.read(settingsProvider.notifier).settingsLoaded;
    return container;
  }

  /// Another device's change arriving with an update.
  Future<void> update(AppSettings Function(AppSettings) change) async {
    final row = (await repository.getSettingsForDiver(diverId))!;
    await trustedWrites(
      TrustedWriter.sync,
      () => repository.updateSettingsForDiver(diverId, change(row)),
    );
  }

  test('a unit, the language and the theme chosen here survive an update '
      'and a reload, and never reach the library', () async {
    var app = await open();
    final settings = app.read(settingsProvider.notifier);
    await settings.setDepthUnit(DepthUnit.feet);
    await settings.setLocale('de');
    await settings.setThemeMode(ThemeMode.dark);
    await settings.setThemePresetId('deep');

    void expectChosen() {
      final shown = app.read(settingsProvider);
      expect(shown.depthUnit, DepthUnit.feet);
      expect(shown.locale, 'de');
      expect(shown.themeMode, ThemeMode.dark);
      expect(shown.themePresetId, 'deep');
    }

    expectChosen();

    await update((s) => s.copyWith(weightUnit: WeightUnit.pounds));
    await pumpEventQueue();
    expect(app.read(settingsProvider).weightUnit, WeightUnit.pounds);
    expectChosen();

    app = await open();
    expectChosen();

    final stored = (await repository.getSettingsForDiver(diverId))!;
    expect(stored.depthUnit, DepthUnit.meters);
    expect(stored.locale, const AppSettings().locale);
    expect(stored.themeMode, const AppSettings().themeMode);
    expect(refused, isEmpty);
  });

  test('each choice comes back as itself and changes nothing else', () async {
    const library = AppSettings();
    E other<E extends Enum>(List<E> values, E current) =>
        values.lastWhere((v) => v != current);
    final fields = <String, Object? Function(AppSettings)>{
      'depth': (s) => s.depthUnit,
      'temperature': (s) => s.temperatureUnit,
      'pressure': (s) => s.pressureUnit,
      'volume': (s) => s.volumeUnit,
      'weight': (s) => s.weightUnit,
      'altitude': (s) => s.altitudeUnit,
      'distance': (s) => s.distanceUnit,
      'gas consumption': (s) => s.gasConsumptionDisplay,
      'coordinates': (s) => s.coordinateFormat,
      'time': (s) => s.timeFormat,
      'date': (s) => s.dateFormat,
      'first day': (s) => s.firstDayOfWeek,
      'theme mode': (s) => s.themeMode,
      'theme': (s) => s.themePresetId,
      'language': (s) => s.locale,
    };
    final chosen = library.copyWith(
      depthUnit: other(DepthUnit.values, library.depthUnit),
      temperatureUnit: other(TemperatureUnit.values, library.temperatureUnit),
      pressureUnit: other(PressureUnit.values, library.pressureUnit),
      volumeUnit: other(VolumeUnit.values, library.volumeUnit),
      weightUnit: other(WeightUnit.values, library.weightUnit),
      altitudeUnit: other(AltitudeUnit.values, library.altitudeUnit),
      distanceUnit: other(DistanceUnit.values, library.distanceUnit),
      gasConsumptionDisplay: other(
        GasConsumptionDisplay.values,
        library.gasConsumptionDisplay,
      ),
      coordinateFormat: other(
        CoordinateFormat.values,
        library.coordinateFormat,
      ),
      timeFormat: other(TimeFormat.values, library.timeFormat),
      dateFormat: other(DateFormatPreference.values, library.dateFormat),
      firstDayOfWeek: other(FirstDayOfWeek.values, library.firstDayOfWeek),
      themeMode: other(ThemeMode.values, library.themeMode),
      themePresetId: 'deep',
      locale: 'de',
    );

    final overlay = ViewOnlySettingsOverlay(prefs);
    await overlay.keep(library, chosen);
    final shown = overlay.over(library);

    for (final MapEntry(key: name, value: read) in fields.entries) {
      expect(read(chosen), isNot(read(library)), reason: '$name is changed');
      expect(read(shown), read(chosen), reason: name);
    }
    expect(shown.gfHigh, library.gfHigh);
  });

  test('a choice of what the library already holds still stays', () async {
    await update((s) => s.copyWith(depthUnit: DepthUnit.feet));
    final app = await open();
    final settings = app.read(settingsProvider.notifier);
    await settings.setDepthUnit(DepthUnit.meters);
    await settings.setDepthUnit(DepthUnit.feet);

    await update((s) => s.copyWith(depthUnit: DepthUnit.meters));
    await pumpEventQueue();

    expect(app.read(settingsProvider).depthUnit, DepthUnit.feet);
  });

  test('every other setting follows the library', () async {
    final app = await open();
    final settings = app.read(settingsProvider.notifier);
    final reserve = app.read(settingsProvider).plannerReservePressure;
    await settings.setImperial();
    await settings.setPressureUnit(PressureUnit.psi);
    expect(app.read(settingsProvider).plannerReservePressure, reserve);

    await settings.setGfHigh(95);
    final reopened = await open();
    expect(reopened.read(settingsProvider).gfHigh, const AppSettings().gfHigh);
    expect(reopened.read(settingsProvider).depthUnit, DepthUnit.feet);

    await update((s) => s.copyWith(gfHigh: 75));
    await pumpEventQueue();
    expect(reopened.read(settingsProvider).gfHigh, 75);
    expect(refused, isEmpty);
  });

  test('a diver with no settings gets no row', () async {
    ViewOnlyMode.instance.debugActive = false;
    final other = await addDiver('B');
    await db.delete(db.diverSettings).go();
    ViewOnlyMode.instance.debugActive = true;
    await prefs.setString(currentDiverIdKey, other);

    final app = await open();
    expect(app.read(settingsProvider).depthUnit, DepthUnit.meters);
    expect(await repository.getSettingsForDiver(other), isNull);
    expect(refused, isEmpty);
  });

  test('the choice follows a switch of diver', () async {
    ViewOnlyMode.instance.debugActive = false;
    final other = await addDiver('B');
    ViewOnlyMode.instance.debugActive = true;
    final app = await open();
    await app
        .read(settingsProvider.notifier)
        .setTemperatureUnit(TemperatureUnit.fahrenheit);

    await app.read(currentDiverIdProvider.notifier).setCurrentDiver(other);
    await app.read(settingsProvider.notifier).settingsLoaded;
    expect(
      app.read(settingsProvider).temperatureUnit,
      TemperatureUnit.fahrenheit,
    );
  });

  test('the splash opens in the theme chosen here', () async {
    final app = await open();
    await app.read(settingsProvider.notifier).setThemeMode(ThemeMode.dark);

    expect(prefs.getString(cachedThemeModeKey), 'dark');
  });

  test('a damaged choice is passed over', () async {
    await prefs.setString(
      'view_only_settings',
      '{"depthUnit":"furlongs","locale":7,"themeMode":"dark"}',
    );
    var app = await open();
    expect(app.read(settingsProvider).depthUnit, DepthUnit.meters);
    expect(app.read(settingsProvider).themeMode, ThemeMode.dark);

    await prefs.setString('view_only_settings', 'not json');
    app = await open();
    expect(app.read(settingsProvider).themeMode, const AppSettings().themeMode);
  });

  test('a browser that may edit uses none of it', () async {
    await prefs.setString('view_only_settings', '{"depthUnit":"feet"}');
    ViewOnlyMode.instance.debugActive = false;
    final app = await open();

    expect(app.read(settingsProvider).depthUnit, DepthUnit.meters);
  });
}
