import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// How the Near-misses card on the dive page lays out its reports. Stored by
/// name; an unknown name falls back to [cards].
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

  bool _chosen = false;

  Future<void> _prime() async {
    final raw = await _settings.getRawSetting(settingKey);
    final stored = DiveIncidentsLayout.values.asNameMap()[raw];
    if (!mounted || _chosen || stored == null) return;
    state = stored;
  }

  Future<void> setLayout(DiveIncidentsLayout layout) async {
    _chosen = true;
    state = layout;
    await _settings.setRawSetting(settingKey, layout.name);
  }
}
