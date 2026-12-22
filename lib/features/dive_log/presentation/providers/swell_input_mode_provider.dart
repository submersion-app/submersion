import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_entry.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

const _kSwellInputModeKey = 'dive_edit_swell_input_mode';

/// The swell input a dive with no swell opens with: the mode of the last
/// save that carried a new swell (issue #5197). A per-device convenience,
/// not diver data, so it lives in SharedPreferences and does not sync.
/// Starts at Range: a word is what most divers can give.
class SwellInputModeNotifier extends StateNotifier<SwellInputMode> {
  SwellInputModeNotifier(this._prefs) : super(_read(_prefs));

  final SharedPreferences _prefs;

  static SwellInputMode _read(SharedPreferences prefs) =>
      SwellInputMode.values.asNameMap()[prefs.getString(_kSwellInputModeKey)] ??
      SwellInputMode.range;

  Future<void> remember(SwellInputMode mode) async {
    state = mode;
    await _prefs.setString(_kSwellInputModeKey, mode.name);
  }
}

final swellInputModeProvider =
    StateNotifierProvider<SwellInputModeNotifier, SwellInputMode>(
      (ref) => SwellInputModeNotifier(ref.watch(sharedPreferencesProvider)),
    );
