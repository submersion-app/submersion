import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/serial_preference_writes.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/domain/entities/box_limit.dart';

/// The most animals one photo or video frame yields, or null for the
/// installed model's own. Per device: it trades this device's time for
/// finding more of a crowded scene (issue #5179).
class BoxLimitNotifier extends StateNotifier<int?> with SerialPreferenceWrites {
  BoxLimitNotifier(SharedPreferences prefs)
    : _prefs = prefs,
      super(boxLimitFromStored(prefs.getInt(SettingsKeys.speciesIdBoxLimit)));

  /// Fixed state with nothing behind it.
  BoxLimitNotifier.unstored(super.limit) : _prefs = null;

  final SharedPreferences? _prefs;

  /// Sets the limit; null goes back to the model's own. A limit outside 1
  /// to [maxBoxLimit] is refused: it would not read back.
  Future<void> setLimit(int? limit) {
    if (limit != null && boxLimitFromStored(limit) == null) {
      throw ArgumentError.value(limit, 'limit', 'must be 1 to $maxBoxLimit');
    }
    if (state == limit) return Future<void>.value();
    state = limit;
    final prefs = _prefs;
    if (prefs == null) return Future<void>.value();
    return writeInTurn(
      () => limit == null
          ? prefs.remove(SettingsKeys.speciesIdBoxLimit)
          : prefs.setInt(SettingsKeys.speciesIdBoxLimit, limit),
    );
  }
}

/// The model's own, with no storage behind it; `rootProviderOverrides`
/// gives it the stored preference.
final boxLimitNotifierProvider = StateNotifierProvider<BoxLimitNotifier, int?>(
  (ref) => BoxLimitNotifier.unstored(null),
);
