import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Width of the master (list) pane in a split view.
///
/// Exposed because it is the app's list-card width: anything rendering the
/// same list rows outside a split view (the dashboard's recent dives, for
/// one) has to match it or the same card appears at two different widths.
const double kMasterPaneWidth = 440;

/// Minimum width the master pane can be resized to.
const double kMasterPaneMinWidth = 280;

/// Maximum width the master pane can be resized to.
const double kMasterPaneMaxWidth = 700;

/// SharedPreferences key of the list width the diver dragged to.
const String kMasterPaneWidthKey = 'master_pane_width';

/// The width the diver wants for the master pane, shared by every split view
/// in the app (issue #6241).
///
/// Device-local, so it stays out of sync: a laptop and a large monitor need
/// different widths. The window may be too small for it; the split view then
/// shows the list narrower and leaves this value alone.
class MasterPaneWidthNotifier extends StateNotifier<double> {
  MasterPaneWidthNotifier(SharedPreferences prefs)
    : _prefs = prefs,
      super(_decode(prefs.get(kMasterPaneWidthKey)));

  /// Starts at [width] with no storage behind it, for a container without
  /// SharedPreferences; changes then last as long as the container.
  MasterPaneWidthNotifier.unstored([super.width = kMasterPaneWidth])
    : _prefs = null;

  final SharedPreferences? _prefs;

  /// The default for anything that is not a width the divider can reach.
  static double _decode(Object? stored) {
    if (stored is! num) return kMasterPaneWidth;
    final width = stored.toDouble();
    // NaN fails both comparisons.
    return width >= kMasterPaneMinWidth && width <= kMasterPaneMaxWidth
        ? width
        : kMasterPaneWidth;
  }

  /// Follows a drag. Kept in memory until [save].
  void resize(double width) =>
      state = width.clamp(kMasterPaneMinWidth, kMasterPaneMaxWidth);

  /// Stores the width a finished drag left.
  Future<void> save() async {
    await _prefs?.setDouble(kMasterPaneWidthKey, state);
  }

  /// Back to the default. Forgets the stored width rather than storing the
  /// default, as if the divider had never been moved.
  Future<void> reset() async {
    state = kMasterPaneWidth;
    await _prefs?.remove(kMasterPaneWidthKey);
  }
}

/// Unstored by default, so a split view in a container without
/// SharedPreferences (most widget tests) still builds; `rootProviderOverrides`
/// swaps in the stored notifier for the app.
final masterPaneWidthProvider =
    StateNotifierProvider<MasterPaneWidthNotifier, double>(
      (ref) => MasterPaneWidthNotifier.unstored(),
    );
