import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_list_folds_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

void main() {
  Future<(ProviderContainer, SharedPreferences)> setUpWith(
    Map<String, Object> stored,
  ) async {
    SharedPreferences.setMockInitialValues(stored);
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    return (container, prefs);
  }

  test('every country starts folded', () async {
    final (container, _) = await setUpWith({});
    expect(container.read(lakeListOpenCountriesProvider), isEmpty);
  });

  test('reads the countries opened before', () async {
    final (container, _) = await setUpWith({
      LakeListOpenCountriesNotifier.storageKey: ['CH', 'AT'],
    });
    expect(container.read(lakeListOpenCountriesProvider), {'CH', 'AT'});
  });

  test('opening and folding a country is saved', () async {
    final (container, prefs) = await setUpWith({});
    final notifier = container.read(lakeListOpenCountriesProvider.notifier);

    await notifier.toggle('CH');
    expect(container.read(lakeListOpenCountriesProvider), {'CH'});
    await notifier.toggle('AT');
    expect(prefs.getStringList(LakeListOpenCountriesNotifier.storageKey), [
      'AT',
      'CH',
    ]);

    await notifier.toggle('CH');
    expect(container.read(lakeListOpenCountriesProvider), {'AT'});
    expect(prefs.getStringList(LakeListOpenCountriesNotifier.storageKey), [
      'AT',
    ]);
  });

  test('quick taps save the last state', () async {
    final (container, prefs) = await setUpWith({});
    final notifier = container.read(lakeListOpenCountriesProvider.notifier);
    final first = notifier.toggle('CH');
    final second = notifier.toggle('CH');
    await Future.wait([first, second]);
    expect(container.read(lakeListOpenCountriesProvider), isEmpty);
    expect(prefs.getStringList(LakeListOpenCountriesNotifier.storageKey), []);
  });
}
