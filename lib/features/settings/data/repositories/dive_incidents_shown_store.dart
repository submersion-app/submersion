import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/services/database_service.dart';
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
  /// [readStored] stands in for the database read that a write builds on,
  /// so a test can make it fail.
  DiveIncidentsShownStore({
    @visibleForTesting Future<String?> Function()? readStored,
  }) : _readStored = readStored ?? _readStoredValue;

  static const String settingKey = 'dive_incidents_shown_divers';

  /// Not injectable: a write builds on [_readStoredValue], which reads the
  /// app's database, so reads and writes must go to that same table.
  final AppSettingsRepository _settings = AppSettingsRepository();
  final Future<String?> Function() _readStored;

  /// The divers with the section on. Empty for no key, one that does not
  /// parse, or a read that fails, which is logged.
  Future<Set<String>> read() async =>
      _decode(await _settings.getRawSetting(settingKey));

  /// [read] for a write that builds on what is stored. A read that fails
  /// throws here: taken for an empty key, it would have the write save over
  /// every other diver the key names.
  Future<Set<String>> _readForWrite() async => _decode(await _readStored());

  /// The stored value, read straight from the table: unlike
  /// [AppSettingsRepository.getRawSetting], a failed read throws.
  static Future<String?> _readStoredValue() async {
    final db = DatabaseService.instance.database;
    final row = await (db.select(
      db.settings,
    )..where((t) => t.key.equals(settingKey))).getSingleOrNull();
    return row?.value;
  }

  static Set<String> _decode(String? raw) {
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
  Future<void> record(String diverId, List<DiveDetailSectionConfig> sections) =>
      _set(
        diverId,
        shown: sections.shows(DiveDetailSectionId.incidents, gauge: false),
      );

  /// Takes [diverId] out of the key, for a diver who is deleted, or whose
  /// settings are.
  Future<void> forget(String diverId) => _set(diverId, shown: false);

  /// Brings the key in step with the divers' saved lists, which [lists]
  /// reads as diver id to saved JSON, one list per diver.
  ///
  /// A list with a Near-misses entry decides its diver. A list without one,
  /// an older build's save, leaves the key's answer for that diver alone:
  /// that is the case the key is for. Every diver shares the key, so two
  /// devices that change different divers before syncing each send a whole
  /// copy of it, and sync keeps one copy. The lists are a row per diver and
  /// keep both changes, so this puts back the diver the other copy had.
  ///
  /// [lists] runs inside the transaction, so a save landing between the
  /// list read and the key write cannot be undone here.
  Future<void> reconcile(Future<Map<String, String?>> Function() lists) =>
      DatabaseService.instance.database.transaction(() async {
        const incidents = DiveDetailSectionId.incidents;
        final divers = await _readForWrite();
        final decided = {
          for (final MapEntry(key: diverId, value: json)
              in (await lists()).entries)
            if (DiveDetailSectionConfig.savedListHas(json, incidents))
              diverId: DiveDetailSectionConfig.sectionsFromJson(
                json,
              ).shows(incidents, gauge: false),
        };
        final next = {
          ...divers.where((id) => decided[id] ?? true),
          for (final MapEntry(key: diverId, value: shown) in decided.entries)
            if (shown) diverId,
        };
        if (next.length == divers.length && next.containsAll(divers)) return;
        await _write(next);
      });

  /// Read and write in one transaction: every diver shares the key, so two
  /// divers' saves overlapping would otherwise each write back a set missing
  /// the other's change.
  Future<void> _set(String diverId, {required bool shown}) =>
      DatabaseService.instance.database.transaction(() async {
        final divers = await _readForWrite();
        if (divers.contains(diverId) == shown) return;
        final next = shown
            ? {...divers, diverId}
            : divers.where((id) => id != diverId).toSet();
        await _write(next);
      });

  Future<void> _write(Set<String> divers) =>
      _settings.setRawSetting(settingKey, jsonEncode(divers.toList()..sort()));
}
