import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/insights/domain/dive_spending.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';
import 'package:submersion/features/trips/data/trip_cost_dive_sql.dart';

/// Reads what a diver spent on diving (issue #5286): their paid trip cost
/// lines, the fills with a cost on their trips, the fill cards they bought
/// (issue #6093), and their dives' own costs.
/// Money counts whatever the statistics exclusions say: a dive left out of
/// the averages still cost what it cost. Planned dives and open drafts
/// never count, and neither does the own cost of a dive on a paid line: the
/// line's price already holds it (issue #5959).
class DiveSpendingRepository {
  AppDatabase get _db => DatabaseService.instance.database;

  /// Emits when any of the money or dives read here changes.
  Stream<void> watchChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([
      _db.tripCosts,
      _db.tripCostDives,
      _db.tripCylinderEvents,
      _db.dives,
      _db.trips,
      _db.equipment,
    ]),
  );

  static DateTime _utc(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  /// The calendar day of a gear date, which is stored as local midnight,
  /// held as UTC like the other sources' days: read as UTC, a card bought on
  /// New Year's Day east of Greenwich would fall in the year before.
  static DateTime _localDay(int ms) {
    final local = DateTime.fromMillisecondsSinceEpoch(ms);
    return DateTime.utc(local.year, local.month, local.day);
  }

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
          'SELECT tc.id, tc.quantity * tc.unit_amount AS amount, tc.currency, '
          'COALESCE(tc.paid_on, tc.created_at) AS day, tc.dive_center_id, '
          'tc.trip_id, ${tripCostDivesCoveredSql('tc')} AS covered '
          "FROM trip_costs tc WHERE tc.diver_id = ?1 AND tc.status = 'paid'",
          variables: [id],
          readsFrom: {_db.tripCosts},
        )
        .get();
    final lineDives = await _db
        .customSelect(
          'SELECT tc.id AS cost_id, d.id AS dive_id FROM trip_cost_dives tcd '
          'JOIN trip_costs tc ON tc.id = tcd.trip_cost_id '
          'JOIN dives d ON d.id = tcd.dive_id '
          "WHERE tc.diver_id = ?1 AND tc.status = 'paid' "
          "AND ${countedTripCostDiveSql(cost: 'tc', dive: 'd')}",
          variables: [id],
          readsFrom: {_db.tripCostDives, _db.tripCosts, _db.dives, _db.trips},
        )
        .get();
    final divesOfLine = <String, List<String>>{};
    for (final r in lineDives) {
      divesOfLine
          .putIfAbsent(r.data['cost_id'] as String, () => [])
          .add(r.data['dive_id'] as String);
    }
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
          'SELECT d.id, d.cost AS amount, d.cost_currency AS currency, '
          'd.dive_date_time AS day, d.dive_center_id, d.trip_id FROM dives d '
          'WHERE d.diver_id = ?1 AND d.cost IS NOT NULL '
          'AND d.is_planned = 0 AND d.is_draft = 0 '
          "AND NOT ${paidLineCoversDiveSql('d')}",
          variables: [id],
          readsFrom: {_db.dives, _db.tripCostDives, _db.tripCosts, _db.trips},
        )
        .get();
    // A card is spent when it is bought, not fill by fill. A shared one is
    // its owner's money.
    final cards = await _db
        .customSelect(
          'SELECT e.purchase_price AS amount, e.purchase_currency AS currency, '
          'COALESCE(e.purchase_date, e.created_at) AS day, '
          'e.seller_dive_center_id AS dive_center_id, NULL AS trip_id '
          'FROM equipment e WHERE e.diver_id = ?1 AND e.type = ?2 '
          "AND e.status <> 'wanted' AND e.purchase_price > 0",
          variables: [id, Variable.withString(EquipmentType.fillCard.name)],
          readsFrom: {_db.equipment},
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

    SpendingSource source(
      QueryRow r, {
      String? diveId,
      int covered = 0,
      List<String> lineDiveIds = const [],
      DateTime? date,
      bool isFillCard = false,
    }) => SpendingSource(
      amount: (r.data['amount'] as num).toDouble(),
      currency: r.data['currency'] as String?,
      date: date ?? _utc(r.data['day'] as int),
      centerId: r.data['dive_center_id'] as String?,
      tripId: r.data['trip_id'] as String?,
      diveId: diveId,
      divesCovered: covered,
      lineDiveIds: lineDiveIds,
      isFillCard: isFillCard,
    );
    return (
      sources: [
        for (final r in lines)
          source(
            r,
            covered: r.data['covered'] as int,
            lineDiveIds: divesOfLine[r.data['id']] ?? const [],
          ),
        for (final r in fills) source(r),
        for (final r in cards)
          source(r, date: _localDay(r.data['day'] as int), isFillCard: true),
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
