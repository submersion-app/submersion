import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/insights/domain/dive_spending.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';

/// Reads what a diver spent on diving (issue #5286): their paid trip cost
/// lines, the fills with a cost on their trips, and their dives' own costs.
/// Money counts whatever the statistics exclusions say: a dive left out of
/// the averages still cost what it cost. Planned dives and open drafts
/// never count.
class DiveSpendingRepository {
  AppDatabase get _db => DatabaseService.instance.database;

  /// Emits when any of the money or dives read here changes.
  Stream<void> watchChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([
      _db.tripCosts,
      _db.tripCylinderEvents,
      _db.dives,
      _db.trips,
    ]),
  );

  static DateTime _utc(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  /// The sources of [diverId]'s spending and the logged dives of each trip
  /// (its side trips' included), for the per-dive figure.
  Future<
    ({
      List<SpendingSource> sources,
      Map<String, int> loggedDivesByTrip,
      Map<String, String> parentOfTrip,
    })
  >
  load(String diverId) async {
    final id = Variable<String>(diverId);
    final lines = await _db
        .customSelect(
          'SELECT quantity * unit_amount AS amount, currency, '
          'COALESCE(paid_on, created_at) AS day, dive_center_id, trip_id '
          "FROM trip_costs WHERE diver_id = ?1 AND status = 'paid'",
          variables: [id],
          readsFrom: {_db.tripCosts},
        )
        .get();
    final fills = await _db
        .customSelect(
          'SELECT e.cost AS amount, e.currency, e.occurred_at AS day, '
          'e.dive_center_id, c.trip_id FROM trip_cylinder_events e '
          'JOIN trip_cylinders c ON c.id = e.trip_cylinder_id '
          'JOIN trips t ON t.id = c.trip_id '
          "WHERE t.diver_id = ?1 AND e.kind = 'fill' AND e.cost IS NOT NULL "
          'AND e.is_package = 0',
          variables: [id],
          readsFrom: {_db.tripCylinderEvents, _db.tripCylinders, _db.trips},
        )
        .get();
    final dives = await _db
        .customSelect(
          'SELECT id, cost AS amount, cost_currency AS currency, '
          'dive_date_time AS day, dive_center_id, trip_id FROM dives '
          'WHERE diver_id = ?1 AND cost IS NOT NULL '
          'AND is_planned = 0 AND is_draft = 0',
          variables: [id],
          readsFrom: {_db.dives},
        )
        .get();
    final counts = await _db
        .customSelect(
          'SELECT t.id AS trip_id, COUNT(d.id) AS n FROM trips t '
          '${tripDivesJoinSql(tripAlias: 't', diveAlias: 'd', joinKind: '', extraOn: ' AND d.diver_id = ?1 AND d.is_planned = 0 AND d.is_draft = 0')} '
          'GROUP BY t.id',
          variables: [id],
          readsFrom: {_db.trips, _db.dives},
        )
        .get();

    final parents = await _db
        .customSelect(
          'SELECT c.id AS child, p.id AS parent FROM trips c '
          'JOIN trips p ON p.id = c.parent_trip_id '
          'WHERE p.parent_trip_id IS NULL AND c.id <> p.id',
          readsFrom: {_db.trips},
        )
        .get();

    SpendingSource source(QueryRow r, {String? diveId}) => SpendingSource(
      amount: (r.data['amount'] as num).toDouble(),
      currency: r.data['currency'] as String?,
      date: _utc(r.data['day'] as int),
      centerId: r.data['dive_center_id'] as String?,
      tripId: r.data['trip_id'] as String?,
      diveId: diveId,
    );
    return (
      sources: [
        for (final r in lines) source(r),
        for (final r in fills) source(r),
        for (final r in dives) source(r, diveId: r.data['id'] as String),
      ],
      loggedDivesByTrip: {
        for (final r in counts) r.data['trip_id'] as String: r.data['n'] as int,
      },
      parentOfTrip: {
        for (final r in parents)
          r.data['child'] as String: r.data['parent'] as String,
      },
    );
  }
}
