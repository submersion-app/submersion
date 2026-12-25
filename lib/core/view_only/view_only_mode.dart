import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where this browser keeps the answer. Device-local, and cleared with
/// everything else by Forget this device.
const viewOnlyPrefsKey = 'sync_view_only';

/// Whether controls that change the logbook are offered: everywhere but in a
/// view-only browser. A control asks this where it is built, so the browser
/// shows none that could only be refused.
bool get offersLogbookChanges => !ViewOnlyMode.instance.isActive;

/// Whether this browser may only show the logbook (issue #4165).
///
/// Three locks read it, each on its own: the screens, the database
/// (`ViewOnlyWriteGuard`) and the diver's store. It is a plain synchronous
/// flag so that any of them can ask at any time, as `DemoModeGate` is. The
/// browser bootstrap loads it before the first frame, and connecting sets
/// it; nothing turns it on in an installed app.
class ViewOnlyMode extends ChangeNotifier {
  ViewOnlyMode._();

  static final ViewOnlyMode instance = ViewOnlyMode._();

  bool _active = false;

  bool get isActive => _active;

  void load(SharedPreferences prefs) =>
      _change(prefs.getBool(viewOnlyPrefsKey) ?? false);

  /// Stores [active] before it takes effect, so a reload in between never
  /// opens an editable browser that was asked to be view only.
  Future<void> set(SharedPreferences prefs, bool active) async {
    if (active) {
      await prefs.setBool(viewOnlyPrefsKey, true);
    } else {
      await prefs.remove(viewOnlyPrefsKey);
    }
    _change(active);
  }

  void _change(bool active) {
    if (active == _active) return;
    _active = active;
    notifyListeners();
  }

  /// Test hook. `applyGlobalTestDefaults()` sets it back to false.
  @visibleForTesting
  set debugActive(bool value) => _change(value);
}
