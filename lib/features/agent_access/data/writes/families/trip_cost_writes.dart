import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/service_ledger_rules.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

/// A trip's cost lines (issue #5286), through the repository the trip page
/// saves them with. Each line is the money of the profile that made it. A
/// paid line has the day it was paid; planned lines are an estimate and
/// never count as spent.
class TripCostWrites extends WritableEntry {
  TripCostWrites(this._r);

  final RecordRepositories _r;

  @override
  String get name => 'trip_costs';

  @override
  String get table => 'trip_costs';

  @override
  ChildOf get parent => const ChildOf(entity: 'trips', field: 'trip_id');

  @override
  String get note =>
      'A cost line on a trip: quantity times unit_amount, planned or paid. '
      'paid_on is the day a paid line was paid (the trip start when not '
      'given). currency null is the diver default.';

  @override
  late final Map<String, FieldCodec> fields = {
    'trip_id': const FieldCodec.reference('trips'),
    'center_id': const FieldCodec.reference('centers', nullable: true),
    'kind': FieldCodec.enumName(PriceKind.values),
    'description': const FieldCodec.text(allowBlank: true, trim: true),
    'quantity': const FieldCodec.number(min: 0.01, max: 100000),
    'unit_amount': const FieldCodec.number(min: 0, max: 1000000),
    'currency': currencyCodec,
    'status': FieldCodec.enumName(TripCostStatus.values),
    'paid_on': const FieldCodec.calendarDate(nullable: true),
    'notes': const FieldCodec.text(allowBlank: true, trim: true),
  };

  @override
  Set<String> get requiredOnCreate => const {'unit_amount'};

  @override
  String? titleOf(Map<String, Object?> document) =>
      document['description'] as String? ?? document['kind'] as String?;

  @override
  Future<PlanBlock?> refuse(WriteCheck check) async {
    if (check.kind == ChangeKind.delete) return null;
    return currencyProblem(check, 'currency');
  }

  @override
  Future<String> create(String diverId, Map<String, Object?> values) async {
    final now = DateTime.now().toUtc();
    final tripId = values['trip_id']! as String;
    final trip = await _r.trips.getTripById(tripId);
    final start = trip?.startDate ?? now;
    // A new line joins the end of the diver's list on the trip.
    final listed = await _r.tripCosts.getForTrip(
      tripId,
      diverId: diverId,
      includeSideTrips: false,
    );
    final last = listed.fold(-1, (n, c) => c.sortOrder > n ? c.sortOrder : n);
    final line = _applied(
      TripCost(
        id: '',
        tripId: tripId,
        diverId: diverId,
        kind: PriceKind.custom,
        unitAmount: (values['unit_amount']! as num).toDouble(),
        status: TripCostStatus.paid,
        paidOn: DateTime.utc(start.year, start.month, start.day),
        sortOrder: last + 1,
        createdAt: now,
        updatedAt: now,
      ),
      values,
    );
    return (await _r.tripCosts.create(line)).id;
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    final current = await _r.tripCosts.getById(id);
    if (current == null) {
      throw AgentToolException(
        AgentToolErrorCode.writeRefused,
        'Cost line $id no longer exists.',
        details: {'id': id},
      );
    }
    await _r.tripCosts.update(_applied(current, update.values));
  }

  @override
  Future<void> delete(String id, String? ownerId) => _r.tripCosts.delete(id);

  /// [cost] with the named values, a key sent as null cleared. A line made
  /// paid with no day is paid today.
  TripCost _applied(TripCost cost, Map<String, Object?> v) {
    T? kept<T>(String key, T? now) => v.containsKey(key) ? v[key] as T? : now;
    final status = v['status'] == null
        ? cost.status
        : TripCostStatus.values.byName(v['status']! as String);
    final now = DateTime.now().toUtc();
    // The codec hands the day over as YYYY-MM-DD, not as a DateTime.
    final named = v.containsKey('paid_on')
        ? utcCalendarDay(v['paid_on'])
        : cost.paidOn;
    final paidOn = status == TripCostStatus.paid
        ? named ?? DateTime.utc(now.year, now.month, now.day)
        : null;
    return cost.copyWith(
      diveCenterId: kept('center_id', cost.diveCenterId),
      kind: v['kind'] == null
          ? null
          : PriceKind.values.byName(v['kind']! as String),
      description: v['description'] as String?,
      quantity: (v['quantity'] as num?)?.toDouble(),
      unitAmount: (v['unit_amount'] as num?)?.toDouble(),
      currency: kept('currency', cost.currency),
      status: status,
      paidOn: paidOn,
      notes: v['notes'] as String?,
    );
  }
}
