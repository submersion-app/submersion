import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/shared/widgets/master_detail/master_pane_width_provider.dart';

Future<SharedPreferences> _prefs(Map<String, Object> values) {
  SharedPreferences.setMockInitialValues(values);
  addTearDown(() => SharedPreferences.setMockInitialValues({}));
  return SharedPreferences.getInstance();
}

void main() {
  test('starts at the default with nothing stored', () async {
    expect(MasterPaneWidthNotifier(await _prefs({})).state, kMasterPaneWidth);
  });

  test('starts at the stored width', () async {
    final prefs = await _prefs({kMasterPaneWidthKey: 555.5});
    expect(MasterPaneWidthNotifier(prefs).state, 555.5);
  });

  test('reads a width stored as a whole number', () async {
    final prefs = await _prefs({kMasterPaneWidthKey: 500});
    expect(MasterPaneWidthNotifier(prefs).state, 500);
  });

  for (final (label, stored) in <(String, Object)>[
    ('text', 'wide'),
    ('NaN', double.nan),
    ('infinity', double.infinity),
    ('a width below the minimum', 279.0),
    ('a width above the maximum', 701.0),
  ]) {
    test('falls back to the default for $label', () async {
      final prefs = await _prefs({kMasterPaneWidthKey: stored});
      expect(MasterPaneWidthNotifier(prefs).state, kMasterPaneWidth);
    });
  }

  test('stores the width on save, not on every resize', () async {
    final prefs = await _prefs({});
    final notifier = MasterPaneWidthNotifier(prefs)..resize(600);

    expect(notifier.state, 600);
    expect(prefs.get(kMasterPaneWidthKey), isNull);

    await notifier.save();
    expect(prefs.get(kMasterPaneWidthKey), 600);
  });

  test('reset goes back to the default and forgets the stored width', () async {
    final prefs = await _prefs({kMasterPaneWidthKey: 600.0});
    final notifier = MasterPaneWidthNotifier(prefs);

    await notifier.reset();

    expect(notifier.state, kMasterPaneWidth);
    expect(prefs.containsKey(kMasterPaneWidthKey), isFalse);
  });

  test('works without storage', () async {
    final notifier = MasterPaneWidthNotifier.unstored()..resize(600);
    await notifier.save();
    expect(notifier.state, 600);
    await notifier.reset();
    expect(notifier.state, kMasterPaneWidth);
  });
}
