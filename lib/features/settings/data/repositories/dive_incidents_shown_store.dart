import 'dart:convert';

import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';

/// Which divers have the dive page's Near-misses section switched on, kept
/// apart from their saved section list.
///
/// The list lives in the synced `diver_settings` row. A device on a build
/// from before the section existed drops the `incidents` entry it does not
/// know whenever it saves that diver's settings, and the section starts off,
/// so the list it syncs back would switch the section off on every updated
/// device. This key, which no older build writes, keeps the choice: when a
/// saved list lacks the entry, a diver named here gets the section back on.
///
/// One key for every diver, so it joins the change log's skipped display
/// keys like any other setting that mirrors a logged one.
class DiveIncidentsShownStore {
  DiveIncidentsShownStore([AppSettingsRepository? settings])
    : _settings = settings ?? AppSettingsRepository();

  static const String settingKey = 'dive_incidents_shown_divers';

  final AppSettingsRepository _settings;

  /// The divers with the section on. Empty for no key, or one that does not
  /// parse.
  Future<Set<String>> read() async {
    final raw = await _settings.getRawSetting(settingKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      return (jsonDecode(raw) as List).whereType<String>().toSet();
    } catch (_) {
      return const {};
    }
  }

  /// Whether [diverId] has the section on.
  Future<bool> shownFor(String diverId) async =>
      (await read()).contains(diverId);

  /// Records [sections]' Near-misses visibility for [diverId]. Writes only
  /// when that changes what is stored, so a save that leaves the section
  /// alone syncs nothing here.
  Future<void> record(
    String diverId,
    List<DiveDetailSectionConfig> sections,
  ) async {
    final shown = sections.shows(DiveDetailSectionId.incidents, gauge: false);
    final divers = await read();
    if (divers.contains(diverId) == shown) return;
    final next = shown
        ? {...divers, diverId}
        : divers.where((id) => id != diverId).toSet();
    await _settings.setRawSetting(
      settingKey,
      jsonEncode(next.toList()..sort()),
    );
  }
}
