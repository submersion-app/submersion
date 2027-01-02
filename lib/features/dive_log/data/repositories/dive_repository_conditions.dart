part of 'dive_repository_impl.dart';

/// The coordinates a dive's weather is fetched for.
typedef ConditionsPlace = ({double latitude, double longitude});

/// A dive with fetched weather, and that weather as the dive holds it, for
/// [DiveRepository.replaceDiveConditions].
typedef FetchedConditions = ({
  ConditionsCandidate candidate,
  ReplacedWeather weather,
});

/// Every weather column a fetch writes, as a dive stores them, for putting back
/// what a refetch replaced.
typedef StoredConditions = ({
  double? windSpeed,
  String? windDirection,
  String? cloudCover,
  String? precipitation,
  double? humidity,
  int? weatherCode,
  String? weatherConditions,
  double? airTemp,
  double? surfacePressure,
  String? weatherSource,
  int? weatherFetchedAt,
});

/// The weather columns a conditions fetch is allowed to fill: a dive with
/// any of them empty is missing conditions. The one list both the queries
/// here and an agent's fetch (`hasConditionsGap`) test, so the app and an
/// agent agree on which dives a fill can still help.
///
/// `weatherDescription` is deliberately absent: the provider returns no
/// prose, and the column holds the diver's own words when it holds anything.
List<GeneratedColumn<Object>> conditionsGapColumns($DivesTable t) => [
  t.windSpeed,
  t.windDirection,
  t.cloudCover,
  t.precipitation,
  t.humidity,
  t.weatherCode,
  t.airTemp,
  t.surfacePressure,
];

/// A logged dive at a site, as a change of the site's coordinates needs it
/// (issue #6273).
typedef SiteWeatherDive = ({
  String id,

  /// It has a GPS fix of its own, so it had a place for its weather also
  /// while the site had no coordinates. Once the site has some, they win
  /// ([DiveConditionsQueries._conditionsLocation]).
  bool hasOwnFix,

  /// At least one of [conditionsGapColumns] is empty.
  bool hasGap,

  /// It holds weather of which at least a part was fetched. The source is
  /// kept for the dive as a whole, so values the diver changed or added
  /// beside fetched ones cannot be told apart. A description the diver typed
  /// turns the source to manual and leaves the fetched values and the time
  /// they were fetched, so that time counts as well.
  bool isFetched,

  /// Its weather now, for [DiveRepository.replaceDiveConditions].
  ReplacedWeather weather,
});

/// The shared pieces of the conditions-fetch queries (#4329): which dives
/// are missing weather, where each one is, and how a selection is bound.
/// The public queries built on them stay on [DiveRepository] itself, so
/// generated mocks still see them.
extension DiveConditionsQueries on DiveRepository {
  /// The logged dives at [siteId], of [diverId] when given, newest first
  /// (issue #6273).
  Future<List<SiteWeatherDive>> getSiteWeatherDives(
    String siteId, {
    String? diverId,
  }) async {
    final query = _db.select(_db.dives)
      ..where((t) {
        final here = t.siteId.equals(siteId) & t.isPlanned.equals(false);
        return diverId == null ? here : here & t.diverId.equals(diverId);
      })
      ..orderBy([(t) => OrderingTerm.desc(t.diveDateTime)]);
    return [
      for (final row in await query.get())
        (
          id: row.id,
          hasOwnFix:
              (row.entryLatitude != null && row.entryLongitude != null) ||
              (row.exitLatitude != null && row.exitLongitude != null),
          hasGap:
              row.windSpeed == null ||
              row.windDirection == null ||
              row.cloudCover == null ||
              row.precipitation == null ||
              row.humidity == null ||
              row.weatherCode == null ||
              row.airTemp == null ||
              row.surfacePressure == null,
          isFetched:
              (row.weatherSource == WeatherSource.openMeteo.name ||
                  row.weatherFetchedAt != null) &&
              (row.windSpeed != null ||
                  row.windDirection != null ||
                  row.cloudCover != null ||
                  row.precipitation != null ||
                  row.humidity != null ||
                  row.weatherCode != null),
          weather: _storedReplacedWeather(row),
        ),
    ];
  }

  /// Whether any of [conditionsGapColumns] is empty.
  static Expression<bool> _hasConditionsGap($DivesTable t) =>
      conditionsGapColumns(
        t,
      ).map((column) => column.isNull()).reduce((a, b) => a | b);

  /// Whether a dive has somewhere to fetch conditions for: its site's
  /// coordinates, or failing that its own entry or exit GPS fix (#4329). Each
  /// counts only as a complete pair, in the order [_conditionsLocation] reads
  /// them, so a dive this accepts always yields a location there.
  ///
  /// Needs the sites table LEFT JOINed: a dive straight off a computer often
  /// has no site at all, and an inner join would drop it before its GPS fix
  /// is looked at. `IS NOT NULL` is never NULL itself, so the negation in
  /// [countDivesMissingConditionsWithoutLocation] is a plain boolean too.
  Expression<bool> _hasConditionsLocation($DiveSitesTable sites) {
    final dives = _db.dives;
    return (sites.latitude.isNotNull() & sites.longitude.isNotNull()) |
        (dives.entryLatitude.isNotNull() & dives.entryLongitude.isNotNull()) |
        (dives.exitLatitude.isNotNull() & dives.exitLongitude.isNotNull());
  }

  /// The location a conditions fetch uses for [row]: the first complete pair
  /// of site, entry fix and exit fix, matching [_hasConditionsLocation].
  ConditionsPlace? _conditionsLocation(TypedResult row, $DiveSitesTable sites) {
    final dives = _db.dives;
    final pairs = [
      (row.read(sites.latitude), row.read(sites.longitude)),
      (row.read(dives.entryLatitude), row.read(dives.entryLongitude)),
      (row.read(dives.exitLatitude), row.read(dives.exitLongitude)),
    ];
    for (final (latitude, longitude) in pairs) {
      if (latitude != null && longitude != null) {
        return (latitude: latitude, longitude: longitude);
      }
    }
    return null;
  }

  /// The location a conditions fetch would use now for the dive [diveId].
  Future<ConditionsPlace?> _conditionsPlaceOf(String diveId) async {
    final dives = _db.dives;
    final sites = _db.diveSites;
    final query =
        _db.selectOnly(dives).join([
            leftOuterJoin(sites, sites.id.equalsExp(dives.siteId)),
          ])
          ..addColumns([
            sites.latitude,
            sites.longitude,
            dives.entryLatitude,
            dives.entryLongitude,
            dives.exitLatitude,
            dives.exitLongitude,
          ])
          ..where(dives.id.equals(diveId));
    final row = await query.getSingleOrNull();
    return row == null ? null : _conditionsLocation(row, sites);
  }

  /// The logged dives among [diveIds] that have a location and hold weather a
  /// fetch gave them, which went with the time they had then (issue #6272).
  /// Weather the diver entered is theirs, and is left out.
  Future<List<FetchedConditions>> getFetchedConditions(
    Set<String> diveIds,
  ) async {
    final candidates = await getConditionsCandidates(
      diveIds: diveIds,
      missingOnly: false,
    );
    final weatherOf = <String, ReplacedWeather>{
      for (final chunk in seriesIdChunks([for (final c in candidates) c.id]))
        for (final row
            in await (_db.select(_db.dives)..where(
                  (t) =>
                      t.id.isIn(chunk) &
                      t.weatherSource.equals(WeatherSource.openMeteo.name),
                ))
                .get())
          row.id: _storedReplacedWeather(row),
    };
    const nothing = (
      windSpeed: null,
      windDirection: null,
      cloudCover: null,
      precipitation: null,
      humidity: null,
      weatherCode: null,
      weatherConditions: null,
    );
    return [
      for (final candidate in candidates)
        if (weatherOf[candidate.id] case final weather? when weather != nothing)
          (candidate: candidate, weather: weather),
    ];
  }

  /// The weather columns of each of [diveIds] as stored now; feed two of these
  /// to [restoreConditions] to take a refetch back.
  Future<Map<String, StoredConditions>> getStoredConditions(
    Set<String> diveIds,
  ) async => {
    for (final chunk in seriesIdChunks(diveIds.toList()))
      for (final row in await (_db.select(
        _db.dives,
      )..where((t) => t.id.isIn(chunk))).get())
        row.id: _conditionsOf(row),
  };

  StoredConditions _conditionsOf(Dive row) => (
    windSpeed: row.windSpeed,
    windDirection: row.windDirection,
    cloudCover: row.cloudCover,
    precipitation: row.precipitation,
    humidity: row.humidity,
    weatherCode: row.weatherCode,
    weatherConditions: row.weatherConditions,
    airTemp: row.airTemp,
    surfacePressure: row.surfacePressure,
    weatherSource: row.weatherSource,
    weatherFetchedAt: row.weatherFetchedAt,
  );

  /// Puts the weather in [before] back on each dive that still holds what
  /// [after] says, both read by [getStoredConditions]. A dive whose weather
  /// was edited since, or did not change between the two, is left alone.
  Future<void> restoreConditions({
    required Map<String, StoredConditions> before,
    required Map<String, StoredConditions> after,
  }) async {
    var wrote = false;
    await _db.transaction(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final stored = await getStoredConditions(before.keys.toSet());
      for (final MapEntry(key: diveId, value: old) in before.entries) {
        final current = stored[diveId];
        if (current == null || current == old) continue;
        if (current != after[diveId]) continue;
        await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
          DivesCompanion(
            windSpeed: Value(old.windSpeed),
            windDirection: Value(old.windDirection),
            cloudCover: Value(old.cloudCover),
            precipitation: Value(old.precipitation),
            humidity: Value(old.humidity),
            weatherCode: Value(old.weatherCode),
            weatherConditions: Value(old.weatherConditions),
            airTemp: Value(old.airTemp),
            surfacePressure: Value(old.surfacePressure),
            weatherSource: Value(old.weatherSource),
            weatherFetchedAt: Value(old.weatherFetchedAt),
            updatedAt: Value(now),
          ),
        );
        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: diveId,
          localUpdatedAt: now,
        );
        wrote = true;
      }
    });
    if (wrote) SyncEventBus.notifyLocalChange();
  }

  /// Logged dives, narrowed to [diverId] and to [diveIds] when given, and
  /// with [missingOnly] (the default) to those with at least one empty
  /// weather column.
  ///
  /// Planned dives are left out: one in the future has no archive weather
  /// yet, so it could only ever come back as "no data available".
  ///
  /// Shared by the candidate list and both counts so they can never disagree
  /// about what "missing conditions" means. With [missingOnly] false, a dive
  /// whose weather is complete counts too: an agent's refetch replaces
  /// weather that is already there.
  Expression<bool> _conditionsScope({
    String? diverId,
    List<String>? diveIds,
    bool missingOnly = true,
  }) {
    var condition = _db.dives.isPlanned.equals(false);
    if (missingOnly) condition = condition & _hasConditionsGap(_db.dives);
    if (diverId != null) {
      condition = condition & _db.dives.diverId.equals(diverId);
    }
    if (diveIds != null) {
      condition = condition & _db.dives.id.isIn(diveIds);
    }
    return condition;
  }

  /// One pass per bound-variable chunk of [diveIds], or a single unrestricted
  /// pass (null) when there is no selection. A selection can be a whole
  /// "select all" logbook, past SQLite's variable limit in one statement. An
  /// empty selection yields no pass, so it matches nothing.
  Iterable<List<String>?> _conditionsIdChunks(Set<String>? diveIds) =>
      diveIds == null ? const [null] : seriesIdChunks(diveIds.toList());

  /// Counts dives missing conditions that have a location ([located]) or
  /// that do not.
  Future<int> _countConditionsGaps({
    required bool located,
    String? diverId,
    Set<String>? diveIds,
  }) async {
    final sites = _db.diveSites;
    final hasLocation = _hasConditionsLocation(sites);
    var total = 0;
    for (final chunk in _conditionsIdChunks(diveIds)) {
      final countExpr = _db.dives.id.count();
      final query = _db.selectOnly(_db.dives)
        ..addColumns([countExpr])
        ..where(
          _conditionsScope(diverId: diverId, diveIds: chunk) &
              (located ? hasLocation : hasLocation.not()),
        );
      query.join([leftOuterJoin(sites, sites.id.equalsExp(_db.dives.siteId))]);
      final row = await query.getSingle();
      total += row.read(countExpr) ?? 0;
    }
    return total;
  }
}
