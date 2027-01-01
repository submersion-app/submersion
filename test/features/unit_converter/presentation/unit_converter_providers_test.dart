import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/features/unit_converter/presentation/providers/unit_converter_providers.dart';

void main() {
  test('quick taps store the category chosen last', () async {
    final previous = SharedPreferencesStorePlatform.instance;
    addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
    final store = _FirstWriteLate();
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(unitConverterCategoryProvider.notifier);

    final first = notifier.select(ConverterCategory.depth);
    final second = notifier.select(ConverterCategory.cylinder);
    store.release();
    await Future.wait([first, second]);

    expect(
      container.read(unitConverterCategoryProvider),
      ConverterCategory.cylinder,
    );
    final values = await store.getAll();
    expect(values['flutter.$kUnitConverterCategoryPrefKey'], 'cylinder');
  });
}

/// Holds its first write back until [release], so a later write lands first
/// unless the writes are serialized.
class _FirstWriteLate extends SharedPreferencesStorePlatform {
  final _values = <String, Object>{};
  final _held = Completer<void>();
  var _writes = 0;

  void release() => _held.complete();

  Future<void> _turn() async {
    if (_writes++ == 0) await _held.future;
  }

  @override
  Future<bool> clear() async {
    _values.clear();
    return true;
  }

  @override
  Future<Map<String, Object>> getAll() async => Map.of(_values);

  @override
  Future<bool> remove(String key) async {
    await _turn();
    _values.remove(key);
    return true;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    await _turn();
    _values[key] = value;
    return true;
  }
}
