import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

const _kHideDoneKey = 'pre_dive_hide_done';

/// Whether a checklist run hides its resolved steps, remembered on this
/// device (issue #6075). Starts off, so a short list looks as it always did.
class PreDiveHideDoneNotifier extends StateNotifier<bool> {
  PreDiveHideDoneNotifier(this._prefs)
    : super(_prefs.getBool(_kHideDoneKey) ?? false);

  final SharedPreferences _prefs;

  Future<void> set(bool hide) async {
    state = hide;
    await _prefs.setBool(_kHideDoneKey, hide);
  }
}

final preDiveHideDoneProvider =
    StateNotifierProvider<PreDiveHideDoneNotifier, bool>(
      (ref) => PreDiveHideDoneNotifier(ref.watch(sharedPreferencesProvider)),
    );
