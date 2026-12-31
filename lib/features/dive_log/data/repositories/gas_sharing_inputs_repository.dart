import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_source_stamp.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/domain/services/gas_sharing_detector.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    show GeoPoint;

/// Another diver profile's copy of a dive: the dive a buddy logged at the
/// same time.
class GasSharingCompanion {
  const GasSharingCompanion({
    required this.diveId,
    required this.startOffsetSeconds,
  });

  final String diveId;

  /// How long after the diver's own dive the companion started, by the two
  /// computers' clocks. Negative when it started first.
  final int startOffsetSeconds;
}

/// The buddies' copies of one dive, nearest start first, and a version token
/// of everything the gas sharing rule reads of them and of the dive itself.
class GasSharingCompanions {
  const GasSharingCompanions({
    required this.companions,
    required this.revision,
  });

  static const none = GasSharingCompanions(companions: [], revision: null);

  final List<GasSharingCompanion> companions;

  /// Null when there is no companion, so a dive without one keeps the
  /// inputs it recorded before the rule existed. Otherwise it changes on any
  /// write to the profile, pressure series, tanks or gas switches of the
  /// dive or a companion, and when a companion comes or goes. Compare it
  /// only for equality.
  final String? revision;
}

/// A dive the gas sharing rule has to read could not be read. The review
/// keeps what it stored rather than saving one without the rule's findings.
class GasSharingInputsUnreadable implements Exception {
  const GasSharingInputsUnreadable(this.diveId);

  final String diveId;

  @override
  String toString() => 'GasSharingInputsUnreadable: $diveId';
}

/// Reads what the gas sharing rule of the safety review needs of two dives
/// (issue #5709).
class GasSharingInputsRepository {
  GasSharingInputsRepository({
    AppDatabase? db,
    DiveRepository? diveRepository,
    TankPressureRepository? tankPressureRepository,
  }) : _dbOverride = db,
       _dives = diveRepository ?? DiveRepository(),
       _tankPressures = tankPressureRepository ?? TankPressureRepository();

  final AppDatabase? _dbOverride;
  final DiveRepository _dives;
  final TankPressureRepository _tankPressures;

  // Lazy, so a restore that swaps the database is picked up.
  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  /// Two computers on one dive start within moments of each other; a buddy
  /// who entered ten minutes later was on another dive.
  static const int maxStartDifferenceMs = 10 * 60 * 1000;

  /// The most companions read for one dive. A team is two to four divers; a
  /// club that logs a whole boat on one device still reads its nearest
  /// starts, which are the diver's own team.
  static const int maxCompanions = 8;

  /// Two dives whose recorded positions lie further apart than this were
  /// not one dive, however close their starts. Generous, because a site
  /// entered by hand can sit a few hundred metres off, and two buddies may
  /// each have their own record of one reef.
  static const double maxLocationDistanceMeters = 2000;

  /// The most candidates read before the location test, so a boat logged
  /// on one device still yields [maxCompanions] after it.
  static const int _maxCandidates = 64;

  /// What the rule reads of the dive at [alias], as one version token: the
  /// profile and pressure series and the tanks ([diveSourceStampSql]), and
  /// the gas switches, by their count, times and clocks. Those child rows
  /// never re-stamp their dive (#1769), so `updated_at` alone would miss a
  /// replaced recording. Only synced values: the token is stored in the
  /// review, which syncs, so a device-local term such as a rowid would make
  /// every peer read every other's review as stale.
  ///
  /// A switch's clock counts by its physical time and its counter, summed
  /// apart as [diveSourceStampSql] does for tanks: after a peer's clock ran
  /// ahead, a new stamp keeps that physical time and moves only the counter.
  static String _stampSql(String alias) =>
      '(${diveSourceStampSql(alias)} + '
      'COALESCE((SELECT COUNT(*) + SUM(stamp_gs.timestamp) + '
      'SUM(COALESCE(CAST(substr(stamp_gs.hlc, 1, 15) AS INTEGER), 0)) + '
      'SUM(COALESCE(CAST(substr(stamp_gs.hlc, 17, 6) AS INTEGER), 0)) '
      'FROM gas_switches stamp_gs WHERE stamp_gs.dive_id = $alias.id), 0))';

  /// The open-circuit dives other profiles logged at the time of [diveId],
  /// and not at a place too far from it ([maxLocationDistanceMeters]),
  /// nearest start first; the id breaks a tie so two devices read them in
  /// the same order. Every one is returned, not only the nearest: in a team
  /// of three the nearest may have no pressure data, or not be the buddy
  /// the diver shared with.
  Future<GasSharingCompanions> findCompanions(String diveId) async {
    final rows = await _db
        .customSelect(
          'SELECT o.id AS id, '
          'COALESCE(o.entry_time, o.dive_date_time) '
          '- COALESCE(d.entry_time, d.dive_date_time) AS offset_ms, '
          '${_stampSql('o')} AS stamp, ${_stampSql('d')} AS own_stamp, '
          'o.entry_latitude AS o_lat, o.entry_longitude AS o_lon, '
          'os.latitude AS os_lat, os.longitude AS os_lon, '
          'd.entry_latitude AS d_lat, d.entry_longitude AS d_lon, '
          'ds.latitude AS ds_lat, ds.longitude AS ds_lon '
          'FROM dives d JOIN dives o ON o.id != d.id '
          'AND o.diver_id IS NOT NULL AND o.diver_id != d.diver_id '
          "AND o.dive_mode = 'oc' AND o.is_planned = 0 AND o.is_draft = 0 "
          'AND COALESCE(o.entry_time, o.dive_date_time) BETWEEN '
          'COALESCE(d.entry_time, d.dive_date_time) - ?2 AND '
          'COALESCE(d.entry_time, d.dive_date_time) + ?2 '
          'LEFT JOIN dive_sites os ON os.id = o.site_id '
          'LEFT JOIN dive_sites ds ON ds.id = d.site_id '
          "WHERE d.id = ?1 AND d.diver_id IS NOT NULL AND d.dive_mode = 'oc' "
          'ORDER BY ABS(offset_ms), o.id LIMIT ?3',
          variables: [
            Variable.withString(diveId),
            Variable.withInt(maxStartDifferenceMs),
            Variable.withInt(_maxCandidates),
          ],
          readsFrom: {
            ...diveSourceStampTables(_db),
            _db.gasSwitches,
            _db.diveSites,
          },
        )
        .get();
    // A candidate whose recorded position rules out a shared dive is left
    // out: two unrelated dives at one depth can still show matching
    // pressure patterns. A dive with no position rules nothing out. The
    // revision lists the companions kept, so a moved site that changes
    // which ones are kept also changes it.
    final kept = [
      for (final row in rows)
        if (!_apart(
          _position(row, 'd_lat', 'd_lon', 'ds_lat', 'ds_lon'),
          _position(row, 'o_lat', 'o_lon', 'os_lat', 'os_lon'),
        ))
          row,
    ].take(maxCompanions).toList();
    if (kept.isEmpty) return GasSharingCompanions.none;
    final companions = [
      for (final row in kept)
        GasSharingCompanion(
          diveId: row.read<String>('id'),
          startOffsetSeconds: (row.read<int>('offset_ms') / 1000).round(),
        ),
    ];
    final buddies = [
      for (final row in kept)
        '${row.read<String>('id')}@${row.read<int>('stamp')}',
    ].join(',');
    return GasSharingCompanions(
      companions: companions,
      revision: '$buddies/${kept.first.read<int>('own_stamp')}',
    );
  }

  /// Where a dive was: the entry fix its computer logged, else its site's
  /// position, else unknown.
  static GeoPoint? _position(
    QueryRow row,
    String lat,
    String lon,
    String siteLat,
    String siteLon,
  ) =>
      _plausible(row.read<double?>(lat), row.read<double?>(lon)) ??
      _plausible(row.read<double?>(siteLat), row.read<double?>(siteLon));

  /// [latitude] and [longitude] as a point, or null when they are not a
  /// usable position: missing, out of range, or the (0, 0) that stands in
  /// for an unknown one. Such a pair rules nothing out.
  static GeoPoint? _plausible(double? latitude, double? longitude) {
    if (latitude == null || longitude == null) return null;
    if (!latitude.isFinite || !longitude.isFinite) return null;
    if (latitude < -90 || latitude > 90) return null;
    if (longitude < -180 || longitude > 180) return null;
    if (latitude == 0 && longitude == 0) return null;
    return GeoPoint(latitude, longitude);
  }

  static bool _apart(GeoPoint? a, GeoPoint? b) =>
      a != null &&
      b != null &&
      distanceMeters(a, b) > maxLocationDistanceMeters;

  /// The depth profile and the pressure series of [diveId], or null when the
  /// dive cannot be judged: no profile, no pressure series, more than one
  /// cylinder with a series, or a recorded switch to another cylinder. A
  /// flat cylinder is then a gas switch and not a share, whether or not the
  /// cylinder switched to has a transmitter.
  ///
  /// Throws [GasSharingInputsUnreadable] when the dive has a profile, or a
  /// cylinder has a pressure series, that could not be read, which is not
  /// the same as having none.
  Future<GasSharingSeries?> loadSeries(String diveId) async {
    // Cylinders count by their series rows, not by the series decoded: the
    // pressure repository drops a row it cannot decode, so a cylinder whose
    // only series is broken would read as one with no transmitter.
    final recorded = await _tanksWithSeries(diveId);
    if (recorded.length != 1) return null;
    final tankId = recorded.single;
    final byTank = await _tankPressures.getTankPressuresForDive(diveId);
    final pressures = byTank[tankId];
    if (pressures == null) throw GasSharingInputsUnreadable(diveId);
    if (await _switchesAwayFrom(diveId, tankId)) return null;
    final profile = await _dives.getDiveProfile(diveId);
    if (profile.isEmpty) {
      // getDiveProfile reads a failure as an empty profile.
      if (await _hasPrimaryProfile(diveId)) {
        throw GasSharingInputsUnreadable(diveId);
      }
      return null;
    }
    return GasSharingSeries(
      depths: [for (final p in profile) (t: p.timestamp, value: p.depth)],
      pressures: [
        for (final p in pressures) (t: p.timestamp, value: p.pressure),
      ],
    );
  }

  /// The cylinders of [diveId] with a pressure series row, readable or not.
  Future<List<String>> _tanksWithSeries(String diveId) async {
    final tankId = _db.tankPressureSeries.tankId;
    final rows =
        await (_db.selectOnly(_db.tankPressureSeries, distinct: true)
              ..addColumns([tankId])
              ..where(_db.tankPressureSeries.diveId.equals(diveId)))
            .get();
    return [for (final row in rows) row.read(tankId)!];
  }

  /// Whether [diveId] has a gas switch to a cylinder other than [tankId].
  Future<bool> _switchesAwayFrom(String diveId, String tankId) async {
    final row =
        await (_db.selectOnly(_db.gasSwitches)
              ..addColumns([_db.gasSwitches.id])
              ..where(
                _db.gasSwitches.diveId.equals(diveId) &
                    _db.gasSwitches.tankId.equals(tankId).not(),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Future<bool> _hasPrimaryProfile(String diveId) async {
    final row =
        await (_db.selectOnly(_db.diveProfileSeries)
              ..addColumns([_db.diveProfileSeries.id])
              ..where(
                _db.diveProfileSeries.diveId.equals(diveId) &
                    _db.diveProfileSeries.isPrimary.equals(true),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }
}
