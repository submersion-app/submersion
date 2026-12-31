import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Preferences whose writes finish only when the test says, so the order
/// the notifier issues them in can be observed.
class _HeldPrefs implements SharedPreferences {
  final List<bool> started = [];
  final List<Completer<bool>> _pending = [];

  @override
  bool? getBool(String key) => null;

  @override
  Future<bool> setBool(String key, bool value) {
    expect(key, SettingsKeys.equipmentCatalogueUpdates);
    started.add(value);
    final done = Completer<bool>();
    _pending.add(done);
    return done.future;
  }

  void finishNext() => _pending.removeAt(0).complete(true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The equipment catalogue updates switch (issue #5118): a quick second
/// toggle never lets the older value land after the newer one.
void main() {
  test(
    'writes run one at a time, in the order the toggles were made',
    () async {
      final prefs = _HeldPrefs();
      final notifier = EquipmentCatalogueUpdatesNotifier(prefs);
      addTearDown(notifier.dispose);

      final first = notifier.setEnabled(false);
      final second = notifier.setEnabled(true);
      await pumpEventQueue();
      // The switch shows the latest choice at once.
      expect(notifier.state, isTrue);
      // The second write waits for the first.
      expect(prefs.started, [false]);

      prefs.finishNext();
      await pumpEventQueue();
      expect(prefs.started, [false, true]);
      prefs.finishNext();
      await Future.wait([first, second]);
    },
  );
}
