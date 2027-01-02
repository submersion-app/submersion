import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Which diver each Apple Health switch belongs to (issues #637, #2931), on
/// this device. Null means off. A switch is bound to the diver who turned it
/// on, so nothing from Health is written to another diver's dives, and no
/// other diver's dives are saved to Health, when the app switches divers.
class HealthSettings {
  const HealthSettings({
    this.autoImportDiverId,
    this.metricsDiverId,
    this.exportDiverId,
    this.exportSince,
    this.bodyCompositionDiverId,
  });

  /// "Import Apple Watch dives automatically".
  final String? autoImportDiverId;

  /// "Heart rate, recovery and sleep" from Apple Health on dives.
  final String? metricsDiverId;

  /// "Save dives to Apple Health".
  final String? exportDiverId;

  /// The first day saved to Apple Health, as a wall-clock-UTC midnight: the
  /// day the switch was turned on, or earlier after a backfill. Set exactly
  /// when [exportDiverId] is.
  final DateTime? exportSince;

  /// Body mass, body fat, height and lean body mass from Apple Health.
  final String? bodyCompositionDiverId;

  HealthSettings copyWith({
    String? Function()? autoImportDiverId,
    String? Function()? metricsDiverId,
    String? Function()? exportDiverId,
    DateTime? Function()? exportSince,
    String? Function()? bodyCompositionDiverId,
  }) => HealthSettings(
    autoImportDiverId: autoImportDiverId == null
        ? this.autoImportDiverId
        : autoImportDiverId(),
    metricsDiverId: metricsDiverId == null
        ? this.metricsDiverId
        : metricsDiverId(),
    exportDiverId: exportDiverId == null ? this.exportDiverId : exportDiverId(),
    exportSince: exportSince == null ? this.exportSince : exportSince(),
    bodyCompositionDiverId: bodyCompositionDiverId == null
        ? this.bodyCompositionDiverId
        : bodyCompositionDiverId(),
  );
}

/// The Apple Health switches, kept in SharedPreferences: they describe this
/// device's Health store, which another device's diver may not share.
class HealthSettingsNotifier extends StateNotifier<HealthSettings> {
  HealthSettingsNotifier(
    this._prefs, {
    required Future<bool> Function(String diverId) diverExists,
  }) : _diverExists = diverExists,
       super(_read(_prefs));

  final SharedPreferences _prefs;
  final Future<bool> Function(String diverId) _diverExists;

  /// The last write queued: each waits for the one before, so what is
  /// saved always follows the order the changes were made in.
  Future<void> _writes = Future<void>.value();

  static HealthSettings _read(SharedPreferences prefs) {
    final exportDiver = prefs.getString(SettingsKeys.healthExportDiver);
    final sinceMillis = prefs.getInt(SettingsKeys.healthExportSince);
    final bound = exportDiver != null && sinceMillis != null;
    return HealthSettings(
      autoImportDiverId: prefs.getString(SettingsKeys.healthAutoImportDiver),
      metricsDiverId: prefs.getString(SettingsKeys.healthMetricsDiver),
      exportDiverId: bound ? exportDiver : null,
      exportSince: bound
          ? DateTime.fromMillisecondsSinceEpoch(sinceMillis, isUtc: true)
          : null,
      bodyCompositionDiverId: prefs.getString(
        SettingsKeys.healthBodyCompositionDiver,
      ),
    );
  }

  Future<void> enableAutoImport(String diverId) =>
      _set(state.copyWith(autoImportDiverId: () => diverId));

  Future<void> disableAutoImport() =>
      _set(state.copyWith(autoImportDiverId: () => null));

  Future<void> enableMetrics(String diverId) =>
      _set(state.copyWith(metricsDiverId: () => diverId));

  Future<void> disableMetrics() =>
      _set(state.copyWith(metricsDiverId: () => null));

  /// Saves [diverId]'s dives from [since], a wall-clock-UTC midnight.
  Future<void> enableExport(String diverId, {required DateTime since}) => _set(
    state.copyWith(exportDiverId: () => diverId, exportSince: () => since),
  );

  Future<void> disableExport() =>
      _set(state.copyWith(exportDiverId: () => null, exportSince: () => null));

  /// Moves the first saved day, for a backfill. Ignored while off.
  Future<void> setExportSince(DateTime since) async {
    if (state.exportDiverId == null) return;
    await _set(state.copyWith(exportSince: () => since));
  }

  Future<void> enableBodyComposition(String diverId) =>
      _set(state.copyWith(bodyCompositionDiverId: () => diverId));

  Future<void> disableBodyComposition() =>
      _set(state.copyWith(bodyCompositionDiverId: () => null));

  /// Turns off a switch whose diver no longer exists (deleted, or merged
  /// into another profile), so nothing is written for them. The lookups
  /// await the database, so the switches are read again after them: one
  /// turned on or off meanwhile keeps that change, and only a switch still
  /// bound to the missing diver is cleared.
  Future<void> verifyBoundDivers() async {
    final before = state;
    Future<bool> gone(String? id) async =>
        id != null && !await _diverExists(id);
    final autoImportGone = await gone(before.autoImportDiverId);
    final metricsGone = await gone(before.metricsDiverId);
    final exportGone = await gone(before.exportDiverId);
    final bodyCompositionGone = await gone(before.bodyCompositionDiverId);
    if (!autoImportGone &&
        !metricsGone &&
        !exportGone &&
        !bodyCompositionGone) {
      return;
    }
    final now = state;
    bool still(bool isGone, String? was, String? current) =>
        isGone && current == was;
    final clearExport = still(
      exportGone,
      before.exportDiverId,
      now.exportDiverId,
    );
    await _set(
      now.copyWith(
        autoImportDiverId:
            still(
              autoImportGone,
              before.autoImportDiverId,
              now.autoImportDiverId,
            )
            ? () => null
            : null,
        metricsDiverId:
            still(metricsGone, before.metricsDiverId, now.metricsDiverId)
            ? () => null
            : null,
        exportDiverId: clearExport ? () => null : null,
        exportSince: clearExport ? () => null : null,
        bodyCompositionDiverId:
            still(
              bodyCompositionGone,
              before.bodyCompositionDiverId,
              now.bodyCompositionDiverId,
            )
            ? () => null
            : null,
      ),
    );
  }

  Future<void> _set(HealthSettings next) {
    state = next;
    final write = _writes.then((_) => _persist(next));
    _writes = write.catchError((Object _) {});
    return write;
  }

  Future<void> _persist(HealthSettings next) async {
    await _write(SettingsKeys.healthAutoImportDiver, next.autoImportDiverId);
    await _write(SettingsKeys.healthMetricsDiver, next.metricsDiverId);
    await _write(SettingsKeys.healthExportDiver, next.exportDiverId);
    await _write(
      SettingsKeys.healthBodyCompositionDiver,
      next.bodyCompositionDiverId,
    );
    final since = next.exportSince;
    if (since == null) {
      await _prefs.remove(SettingsKeys.healthExportSince);
    } else {
      await _prefs.setInt(
        SettingsKeys.healthExportSince,
        since.millisecondsSinceEpoch,
      );
    }
  }

  Future<void> _write(String key, String? value) async {
    if (value == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, value);
    }
  }
}

// no-tick: the value is device preferences, not a query result. The diver
// lookup only checks that a bound diver still exists, on demand.
final healthSettingsProvider =
    StateNotifierProvider<HealthSettingsNotifier, HealthSettings>((ref) {
      final notifier = HealthSettingsNotifier(
        ref.watch(sharedPreferencesProvider),
        diverExists: (id) async =>
            await ref.read(diverRepositoryProvider).getDiverById(id) != null,
      );
      notifier.verifyBoundDivers();
      return notifier;
    });
