import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_hide_done_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

void main() {
  test('Hide done starts off and remembers a change', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ProviderContainer open() {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      return container;
    }

    final first = open();
    expect(first.read(preDiveHideDoneProvider), isFalse);
    await first.read(preDiveHideDoneProvider.notifier).set(true);
    expect(first.read(preDiveHideDoneProvider), isTrue);
    expect(open().read(preDiveHideDoneProvider), isTrue);
  });
}
