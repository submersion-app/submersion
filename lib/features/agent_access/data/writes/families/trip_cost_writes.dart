import 'package:drift/drift.dart' show Variable;

import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/service_ledger_rules.dart';
import 'package:submersion/features/agent_access/data/writes/families/write_reach.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_package_optimizer.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/trips/data/trip_cost_dive_sql.dart';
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
      'given). currency null is the diver default. A divePackage covers '
      'quantity times dives_each dives and a singleDive line quantity. An '
      'update sets which with the relation dive_ids: logged dives of the '
      'trip, each on one line at most, never more than covered. While paid, '
      'the line sets the cost of its dives. course_id names the course a '
      'course line pays for.';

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
    'dives_each': const FieldCodec.integer(
      min: 1,
      max: maxPackageDives,
      nullable: true,
    ),
    'course_id': const FieldCodec.reference('courses', nullable: true),
  };

  @override
  final Map<String, RelationSpec> relations = const {
    'dive_ids': RelationSpec(refEntity: 'dives'),
  };

  @override
  Future<Set<String>> currentRelation(String id, String relation) async => {
    ...?(await _r.tripCosts.getById(id))?.diveIds,
  };

  @override
  Set<String> get requiredOnCreate => const {'unit_amount'};

  @override
  String? titleOf(Map<String, Object?> document) =>
      document['description'] as String? ?? document['kind'] as String?;

  @override
  Future<PlanBlock?> refuse(WriteCheck check) async {
    if (check.kind == ChangeKind.delete) return null;
    return _kindProblem(check) ??
        await _divesProblem(check) ??
        currencyProblem(check, 'currency');
  }

  /// A dive count is a package's and a course a course line's, on the line as
  /// this change leaves it.
  PlanBlock? _kindProblem(WriteCheck check) {
    final v = check.values;
    if (!v.keys.any(const {'kind', 'dives_each', 'course_id'}.contains)) {
      return null;
    }
    final line = {...?check.document, ...v};
    final kind = line['kind'] ?? PriceKind.custom.name;
    if (line['dives_each'] != null && kind != PriceKind.divePackage.name) {
      return const PlanBlock(
        BlockReason.invalidValue,
        'dives_each: only a divePackage line has one. Send null to clear it.',
      );
    }
    if (line['course_id'] != null && kind != PriceKind.course.name) {
      return const PlanBlock(
        BlockReason.invalidValue,
        'course_id: only a course line pays for a course. Send null to clear '
        'it.',
      );
    }
    return null;
  }

  /// Whether the line covers the dives this change leaves on it, and whether
  /// each one added may be there. A line that holds too many already, as a
  /// sync can leave it, still takes a change to anything else.
  Future<PlanBlock?> _divesProblem(WriteCheck check) async {
    final links = check.relations['dive_ids'] ?? const RelationDelta();
    final v = check.values;
    final counts = v.keys.any(
      const {'kind', 'quantity', 'dives_each'}.contains,
    );
    if (!counts && links.add.isEmpty) return null;
    final line = {...?check.document, ...v};
    final after = TripCost(
      id: '',
      tripId: '',
      diverId: '',
      kind: PriceKind.values.byName(
        line['kind'] as String? ?? PriceKind.custom.name,
      ),
      quantity: (line['quantity'] as num? ?? 1).toDouble(),
      unitAmount: 0,
      status: TripCostStatus.planned,
      divesEach: line['dives_each'] as int?,
      createdAt: DateTime.utc(0),
      updatedAt: DateTime.utc(0),
    );
    if (after.divesCovered > maxPackageDives) {
      return const PlanBlock(
        BlockReason.invalidValue,
        'quantity: a line covers at most $maxPackageDives dives.',
      );
    }
    final held = {
      ...?(check.document?['dive_ids'] as List?)?.cast<String>(),
      ...links.add,
    }.difference(links.remove);
    if (held.length > after.divesCovered) {
      return PlanBlock(
        BlockReason.invalidValue,
        'dive_ids: the line covers ${after.divesCovered} dives and would '
        'hold ${held.length}. Take dives off it, or raise quantity or '
        'dives_each.',
      );
    }
    final off = links.add.difference(
      await _logged(
        links.add,
        diverId: check.ownerId ?? '',
        tripId: line['trip_id']! as String,
      ),
    );
    if (off.isEmpty) return null;
    return PlanBlock(
      BlockReason.invalidValue,
      'dive_ids: ${off.join(', ')} is not a logged dive of this profile on '
      'the trip.',
    );
  }

  /// Those of [diveIds] that may go on a line of [diverId] on [tripId].
  Future<Set<String>> _logged(
    Set<String> diveIds, {
    required String diverId,
    required String tripId,
  }) async {
    final found = <String>{};
    for (final chunk in seriesIdChunks(diveIds.toList())) {
      final marks = [for (var i = 0; i < chunk.length; i++) '?${i + 3}'];
      final rows = await _r.db
          .customSelect(
            'SELECT d.id FROM dives d WHERE d.id IN (${marks.join(', ')}) '
            "AND ${loggedTripDiveSql(dive: 'd', diver: '?1', trip: '?2')}",
            variables: [
              Variable.withString(diverId),
              Variable.withString(tripId),
              for (final id in chunk) Variable.withString(id),
            ],
          )
          .get();
      found.addAll([for (final row in rows) row.read<String>('id')]);
    }
    return found;
  }

  /// The lines that lose a dive this one takes.
  @override
  Future<SideEffects> sideEffects(
    String id,
    String? ownerId,
    RecordUpdate update,
    Map<String, Object?> document,
  ) async {
    final added = update.relations['dive_ids']?.add ?? const {};
    if (added.isEmpty) return const SideEffects();
    final lines = await _r.tripCosts.getForDives(added.toList());
    final others = {for (final line in lines.values) line.id}..remove(id);
    return SideEffects(
      touched: {if (others.isNotEmpty) 'trip_costs': others.length},
    );
  }

  @override
  Future<DeleteReach> deleteReach(
    String id, {
    Map<String, Set<String>> alongside = const {},
  }) async => DeleteReach(parts: await countCascaded('trip_costs', id));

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
    final links = update.relations['dive_ids'] ?? const RelationDelta();
    await _r.tripCosts.update(
      _applied(current, update.values).copyWith(
        diveIds: [
          ...{...current.diveIds, ...links.add}.difference(links.remove),
        ],
      ),
    );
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
      divesEach: kept('dives_each', cost.divesEach),
      courseId: kept('course_id', cost.courseId),
    );
  }
}
