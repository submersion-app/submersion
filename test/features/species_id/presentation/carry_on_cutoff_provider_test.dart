import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/data/services/unfinished_scan_sweep.dart';
import 'package:submersion/features/species_id/presentation/providers/carry_on_providers.dart';

/// The carry-on cutoff is worked out once per app session, so sweeps that
/// overlap never write or use different ones (issue #5334).
void main() {
  test('overlapping reads share one cutoff, written once', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final reads = await Future.wait([
      container.read(carryOnCutoffProvider.future),
      container.read(carryOnCutoffProvider.future),
    ]);
    expect(reads[0], reads[1]);
    expect(prefs.getInt(carryOnCutoffKey), reads[0].millisecondsSinceEpoch);
  });
}
