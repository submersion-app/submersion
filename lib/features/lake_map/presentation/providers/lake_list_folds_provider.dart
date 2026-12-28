import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The countries open in the lake list (issue #6007), by ISO code.
///
/// Every country starts folded, so the open ones are what is stored: a
/// country new in a later pack release starts folded with nothing to write,
/// and a code keeps its state whatever language names it. Stored per
/// device, like the lake map's other preferences.
class LakeListOpenCountriesNotifier extends Notifier<Set<String>> {
  LakeListOpenCountriesNotifier([this._key = storageKey]);

  static const storageKey = 'lake_list_open_countries';

  /// The Offline Maps page keeps its own open countries: a country opened
  /// there to download a lake says nothing about the 3D list.
  static const offlineStorageKey = 'lake_offline_open_countries';

  final String _key;

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  Set<String> build() =>
      Set.unmodifiable(_prefs.getStringList(_key) ?? const <String>[]);

  /// The writes of earlier toggles: each writes once they are done, so a
  /// quick second tap is never overtaken by the first landing late.
  Future<void> _writes = Future<void>.value();

  /// Opens [code] if it is folded, folds it if it is open.
  Future<void> toggle(String code) {
    final next = Set<String>.unmodifiable(
      state.contains(code) ? state.difference({code}) : {...state, code},
    );
    state = next;
    final prefs = _prefs;
    final stored = [...next]..sort();
    final done = _writes.then((_) => prefs.setStringList(_key, stored));
    // A failed write must not stop the later ones.
    _writes = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }
}

final lakeListOpenCountriesProvider =
    NotifierProvider<LakeListOpenCountriesNotifier, Set<String>>(
      LakeListOpenCountriesNotifier.new,
    );

/// The countries open in the Offline Maps page's lake list.
final lakeOfflineOpenCountriesProvider =
    NotifierProvider<LakeListOpenCountriesNotifier, Set<String>>(
      () => LakeListOpenCountriesNotifier(
        LakeListOpenCountriesNotifier.offlineStorageKey,
      ),
    );
