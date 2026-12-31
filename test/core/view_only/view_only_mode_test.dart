import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/view_only/view_only_mode.dart';

import '../../helpers/global_test_defaults.dart';

void main() {
  tearDown(applyGlobalTestDefaults);

  Future<SharedPreferences> prefs([Map<String, Object> values = const {}]) {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  test('a browser that was never asked can edit', () async {
    ViewOnlyMode.instance.load(await prefs());
    expect(ViewOnlyMode.instance.isActive, isFalse);
  });

  test('the stored answer is taken up again', () async {
    ViewOnlyMode.instance.load(await prefs({viewOnlyPrefsKey: true}));
    expect(ViewOnlyMode.instance.isActive, isTrue);
  });

  test('turning it on and off is stored', () async {
    final store = await prefs();
    await ViewOnlyMode.instance.set(store, true);
    expect(store.getBool(viewOnlyPrefsKey), isTrue);
    expect(ViewOnlyMode.instance.isActive, isTrue);

    await ViewOnlyMode.instance.set(store, false);
    expect(store.containsKey(viewOnlyPrefsKey), isFalse);
    expect(ViewOnlyMode.instance.isActive, isFalse);
  });

  test('listeners hear a change, and only a change', () async {
    final store = await prefs();
    var heard = 0;
    void listener() => heard++;
    ViewOnlyMode.instance.addListener(listener);
    addTearDown(() => ViewOnlyMode.instance.removeListener(listener));

    await ViewOnlyMode.instance.set(store, true);
    await ViewOnlyMode.instance.set(store, true);
    expect(heard, 1);
  });
}
