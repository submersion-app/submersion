part of 'diver_settings_repository.dart';

/// The diver settings' side of the key that keeps each diver's Near-misses
/// choice where an older build cannot drop it (see [DiveIncidentsShownStore]).
///
/// Every failure here is logged rather than thrown: the section list it
/// mirrors is already saved, and the key only matters once an older build
/// saves that list again.
extension DiverSettingsIncidentsShown on DiverSettingsRepository {
  /// Brings the Near-misses key in step with every diver's saved list (see
  /// [DiveIncidentsShownStore.reconcile]), which puts back a diver a synced
  /// copy of the key lost. Run after each sync apply, where that happens,
  /// and after a sync conflict over a diver's settings is resolved; never
  /// from a read, as a read-only window reads settings too.
  Future<void> reconcileIncidentsShown() async {
    try {
      await _incidentsShown.reconcile(_savedSectionLists);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to reconcile the Near-misses choices',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Takes [diverId] out of the key once the diver, or their settings, are
  /// deleted. The rows are gone already, so a name left behind on a failure
  /// only costs a few bytes.
  Future<void> forgetIncidentsShown(String diverId) async {
    try {
      await _incidentsShown.forget(diverId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to forget the Near-misses choice for diver: $diverId',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// [settings], read from [row], with the Near-misses section back on when
  /// the saved list has no entry for it (an older build's save) and the key
  /// names the diver.
  Future<AppSettings> _withIncidentsShown(
    String diverId,
    DiverSetting row,
    AppSettings settings,
  ) async {
    const incidents = DiveDetailSectionId.incidents;
    if (DiveDetailSectionConfig.savedListHas(
          row.diveDetailSections,
          incidents,
        ) ||
        !await _incidentsShown.shownFor(diverId)) {
      return settings;
    }
    return settings.copyWith(
      diveDetailSections: DiveDetailSectionConfig.sectionsFromJson(
        row.diveDetailSections,
        shownWhenMissing: const {incidents},
      ),
    );
  }

  /// Keeps [sections]' Near-misses choice in the key, after a save of
  /// [diverId]'s list.
  Future<void> _recordIncidentsShown(
    String diverId,
    List<DiveDetailSectionConfig> sections,
  ) async {
    try {
      await _incidentsShown.record(diverId, sections);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to record the Near-misses choice for diver: $diverId',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Every diver's saved section list, from the row [_rowFor] would read.
  /// Only the two columns it needs: a settings row is a wide one.
  Future<Map<String, String?>> _savedSectionLists() async {
    final table = _db.diverSettings;
    final rows =
        await (_db.selectOnly(table)
              ..addColumns([table.diverId, table.diveDetailSections])
              ..orderBy([
                for (final term in DiverSettingsRepository._newestFirst)
                  term(table),
              ]))
            .get();
    final lists = <String, String?>{};
    for (final row in rows) {
      lists.putIfAbsent(
        row.read(table.diverId)!,
        () => row.read(table.diveDetailSections),
      );
    }
    return lists;
  }
}
