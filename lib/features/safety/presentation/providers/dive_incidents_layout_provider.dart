import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// How the Near-misses card on the dive page lays out its reports. Persisted
/// by name in the app settings key-value store; an unknown stored name falls
/// back to [cards], so adding a value here needs no migration.
enum DiveIncidentsLayout {
  /// One card per report: category, severity, what happened, and what
  /// contributed and would help next time.
  cards,

  /// One line per report: what happened, its category and its severity.
  compact,

  /// The compact lines under a heading per severity, most serious first.
  bySeverity,
}

/// The diver's chosen [DiveIncidentsLayout], the same on every dive.
final diveIncidentsLayoutProvider =
    StateNotifierProvider<DiveIncidentsLayoutNotifier, DiveIncidentsLayout>((
      ref,
    ) {
      return DiveIncidentsLayoutNotifier(
        ref.watch(appSettingsRepositoryProvider),
      );
    });

class DiveIncidentsLayoutNotifier extends StateNotifier<DiveIncidentsLayout> {
  DiveIncidentsLayoutNotifier(this._settings)
    : super(DiveIncidentsLayout.cards) {
    logFailure(_prime(), DiveIncidentsLayoutNotifier, 'prime');
  }

  static const String settingKey = 'dive_incidents_layout';
  final AppSettingsRepository _settings;

  Future<void> _prime() async {
    final raw = await _settings.getRawSetting(settingKey);
    if (!mounted || raw == null) return;
    for (final layout in DiveIncidentsLayout.values) {
      if (layout.name == raw) {
        state = layout;
        return;
      }
    }
  }

  Future<void> setLayout(DiveIncidentsLayout layout) async {
    state = layout;
    await _settings.setRawSetting(settingKey, layout.name);
  }
}
