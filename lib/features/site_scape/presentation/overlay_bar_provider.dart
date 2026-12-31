import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/serial_preference_writes.dart';

/// Whether the overlay buttons below the 3D terrain views are unfolded, null
/// until the diver folds or unfolds them: the screen's size decides then.
///
/// Kept per device, not with the synced seascape appearance: how much room
/// the terrain needs depends on the screen, so a phone must not fold the
/// buttons of a desktop.
class OverlayBarOpenNotifier extends StateNotifier<bool?>
    with SerialPreferenceWrites {
  OverlayBarOpenNotifier(SharedPreferences prefs)
    : _prefs = prefs,
      super(prefs.getBool(storageKey));

  /// With nothing stored and nothing kept.
  OverlayBarOpenNotifier.unstored() : _prefs = null, super(null);

  static const storageKey = 'terrain_overlay_bar_open';

  final SharedPreferences? _prefs;

  Future<void> setOpen(bool open) {
    if (state == open) return Future<void>.value();
    state = open;
    final prefs = _prefs;
    if (prefs == null) return Future<void>.value();
    return writeInTurn(() => prefs.setBool(storageKey, open));
  }
}

/// Has no storage behind it until `rootProviderOverrides` adds it, so a scene
/// in a container without preferences still draws.
final overlayBarOpenProvider =
    StateNotifierProvider<OverlayBarOpenNotifier, bool?>(
      (ref) => OverlayBarOpenNotifier.unstored(),
    );
