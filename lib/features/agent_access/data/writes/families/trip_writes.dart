import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import 'package:submersion/core/constants/enums.dart' show TripType;
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/data/visibility/shared_item_policy.dart'
    show SharedItemKind;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/trips/data/repositories/trip_row_mapper.dart';
import 'package:submersion/features/agent_access/data/records/families/trip_bag_contents.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/cover_writes.dart';
import 'package:submersion/features/agent_access/data/writes/families/item_share_rules.dart';
import 'package:submersion/features/agent_access/data/writes/families/service_ledger_rules.dart';
import 'package:submersion/features/agent_access/data/writes/families/trip_bag_rules.dart';
import 'package:submersion/features/agent_access/data/writes/families/trip_rules.dart';
import 'package:submersion/features/agent_access/data/writes/families/write_reach.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/documents/domain/entities/document.dart'
    show DocumentOwner, DocumentOwnerKind;
import 'package:submersion/features/trips/data/repositories/liveaboard_details_repository.dart';
import 'package:submersion/features/trips/domain/entities/itinerary_day.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

/// Trips, through the repository the trip edit page saves through. A trip is
/// a range of days; a side trip hangs off one trip, one level deep; the
/// dives the diver assigns stretch it to cover them; packed gear is a list,
/// and the packed bags hold some of it.
/// A new liveaboard trip gets its itinerary days, and a trip that stops
/// being a liveaboard loses its vessel details, as the page's save does.
class TripWrites extends WritableEntry {
  TripWrites(this._r);

  final RecordRepositories _r;

  @override
  String get name => 'trips';

  @override
  String get table => 'trips';

  @override
  late final Map<String, FieldCodec> fields = {
    'name': const FieldCodec.text(maxLength: 200, trim: true),
    'trip_type': FieldCodec.enumName(TripType.values),
    // Both or neither: a trip not booked yet has no dates (issue #5287).
    'start_date': const FieldCodec.calendarDate(nullable: true),
    'end_date': const FieldCodec.calendarDate(nullable: true),
    for (final key in const ['location', 'resort_name', 'liveaboard_name'])
      key: const FieldCodec.text(maxLength: 200, nullable: true, trim: true),
    'notes': const FieldCodec.text(allowBlank: true, trim: true),
    'is_shared': const FieldCodec.flag(),
    // A wall clock, as the page stores the flight's local time.
    'return_flight_time': const FieldCodec.wallClock(nullable: true),
    for (final key in const [
      'expected_dives',
      'expected_runtime_minutes',
      'dives_per_day_target',
    ])
      key: const FieldCodec.integer(min: 1, max: 100000, nullable: true),
    'divers_sharing_cylinders': const FieldCodec.integer(min: 1, max: 100),
    'parent_trip_id': const FieldCodec.reference('trips', nullable: true),
    // The trip's own visibility scale (issue #5543), and its Custom
    // thresholds in metres.
    'visibility_scale': FieldCodec.enumName(
      VisibilityScalePreset.values,
      nullable: true,
    ),
    for (final key in const [
      'visibility_excellent_m',
      'visibility_good_m',
      'visibility_moderate_m',
    ])
      key: const FieldCodec.number(min: 0, max: 200, nullable: true),
    'bag_contents': const FieldCodec.idLists(maxItems: 500, dropEmpty: true),
    coverKey: coverCodec,
  };

  @override
  Set<String> get requiredOnCreate => const {'name'};

  @override
  final Map<String, RelationSpec> relations = const {
    'dive_ids': RelationSpec(refEntity: 'dives'),
    'equipment_ids': RelationSpec(refEntity: 'equipment'),
    ...shareRelations,
  };

  @override
  String get note =>
      '$shareNote bag_contents names each packed bag with the packed gear '
      'riding in it and replaces the list: packed gear it leaves out is '
      'loose. A bag does not go in another bag. Set it in an update; '
      'equipment_ids in the same change counts. $coverKey takes '
      '${AgentCover.trip.rule}, in an update';

  @override
  Set<String> get viewerReferences => const {coverKey};

  @override
  Future<Set<String>> currentRelation(String id, String relation) async {
    if (shareRelations.containsKey(relation)) {
      return shareRelation(_r, SharedItemKind.trip, id, relation);
    }
    final (table, column, key) = relation == 'dive_ids'
        ? ('dives', 'id', 'trip_id')
        : ('trip_equipment', 'equipment_id', 'trip_id');
    final rows = await DatabaseService.instance.database
        .customSelect(
          'SELECT "$column" AS linked FROM "$table" WHERE "$key" = ?',
          variables: [Variable.withString(id)],
        )
        .get();
    return {for (final row in rows) row.read<String>('linked')};
  }

  /// A read lists the trip's bags, so a plan compares against them.
  @override
  Future<Map<String, Object?>> stored(
    String id,
    Map<String, Object?> document,
  ) async => {
    ...document,
    'bag_contents': await bagContentsOf(_r, id, await _ownerOf(id)),
  };

  Future<String?> _ownerOf(String id) async =>
      (await DatabaseService.instance.database
              .customSelect(
                'SELECT diver_id FROM trips WHERE id = ?',
                variables: [Variable.withString(id)],
              )
              .getSingleOrNull())
          ?.readNullable<String>('diver_id');

  @override
  String? titleOf(Map<String, Object?> document) => document['name'] as String?;

  @override
  Future<PlanBlock?> refuse(WriteCheck check) async {
    if (check.kind == ChangeKind.delete) return null;
    final problem =
        await tripProblem(check) ??
        await bagContentsProblem(_r, check) ??
        await coverProblem(_r, AgentCover.trip, check);
    if (problem != null || check.kind != ChangeKind.update) return problem;
    return shareProblem(
      _r,
      SharedItemKind.trip,
      check,
      everyone:
          (check.values['is_shared'] ?? check.document?['is_shared']) == true,
    );
  }

  /// What the page starts a new trip with: one diver to a cylinder, a shore
  /// trip.
  @override
  Future<Map<String, Object?>> createDefaults(
    String diverId,
    Map<String, Object?> values,
  ) async => const {'divers_sharing_cylinders': 1, 'trip_type': 'shore'};

  /// A new liveaboard trip gets a day for every day of the trip; one with
  /// no dates gets none until it has them (issue #5287).
  @override
  Future<Map<String, int>> alsoCreates(
    String diverId,
    Map<String, Object?> values,
  ) async {
    if (values['trip_type'] != TripType.liveaboard.name) return const {};
    return {'trip_itinerary_days': _generated('', values).length};
  }

  static List<ItineraryDay> _generated(
    String tripId,
    Map<String, Object?> values,
  ) => switch ((
    calendarDay(values['start_date']),
    calendarDay(values['end_date']),
  )) {
    (final startDate?, final endDate?) => ItineraryDay.generateForTrip(
      tripId: tripId,
      startDate: startDate,
      endDate: endDate,
    ),
    _ => const [],
  };

  @override
  Future<SideEffects> sideEffects(
    String id,
    String? ownerId,
    RecordUpdate update,
    Map<String, Object?> document,
  ) async {
    final current = await _r.trips.getTripById(id);
    if (current == null) return const SideEffects();
    final next = _applied(current, update.values);
    final saves = _savesTrip(update.values);
    final details =
        saves &&
            current.tripType == TripType.liveaboard &&
            next.tripType != TripType.liveaboard &&
            await LiveaboardDetailsRepository().getByTripId(id) != null
        ? 1
        : 0;
    final bare = saves ? await bareDaysOutside(_r, id, next) : 0;
    final assigned = await assignTouched(
      _r,
      next,
      update.relations['dive_ids']?.add ?? const <String>{},
    );
    final bags = await _bagsAfterUnpacking(
      id,
      ownerId,
      update.relations['equipment_ids']?.remove ?? const <String>{},
    );
    final days = saves ? (await _daysOnceDated(current, next)).length : 0;
    // updateTrip deletes both: the vessel of a trip no longer a liveaboard,
    // and the days with nothing planned outside the new range.
    return SideEffects(
      fields: {'bag_contents': ?bags},
      touched: assigned,
      created: {if (days > 0) 'trip_itinerary_days': days},
      parts: {
        if (details > 0) 'liveaboard_detail_records': details,
        if (bare > 0) 'trip_itinerary_days': bare,
      },
    );
  }

  /// Whether [values] change the trip's own row. The bags and the cover are
  /// written apart from it, so they alone never run its save.
  static bool _savesTrip(Map<String, Object?> values) =>
      values.keys.any((key) => key != 'bag_contents' && key != coverKey);

  /// The days a liveaboard made with no dates gets when [next] dates it
  /// (issue #5287), as a liveaboard made with dates gets them at create and
  /// the trip editor's save gives them. None once it has days of its own.
  Future<List<ItineraryDay>> _daysOnceDated(Trip current, Trip next) async {
    final start = next.startDate, end = next.endDate;
    if (current.hasDates ||
        start == null ||
        end == null ||
        next.tripType != TripType.liveaboard ||
        (await _r.itineraryDays.getByTripId(current.id)).isNotEmpty) {
      return const [];
    }
    return ItineraryDay.generateForTrip(
      tripId: current.id,
      startDate: start,
      endDate: end,
    );
  }

  /// The bags once [removed] leave the trip, when that changes them: an
  /// unpacked bag's contents ride loose, and unpacked gear leaves its bag.
  /// Null when the bags stay as they are.
  Future<Map<String, List<String>>?> _bagsAfterUnpacking(
    String id,
    String? ownerId,
    Set<String> removed,
  ) async {
    if (removed.isEmpty) return null;
    final bags = await bagContentsOf(_r, id, ownerId);
    final next = {
      for (final MapEntry(key: bag, value: items) in bags.entries)
        if (!removed.contains(bag))
          bag: [
            for (final item in items)
              if (!removed.contains(item)) item,
          ],
    }..removeWhere((_, items) => items.isEmpty);
    return jsonEncode(next) == jsonEncode(bags) ? null : next;
  }

  @override
  Future<List<DocumentOwner>> deletedDocumentOwners(String id) async => [
    DocumentOwner(DocumentOwnerKind.trip, id),
  ];

  /// The trip's children cascade or are deleted with it, its dives and side
  /// trips stay and lose the link, as `deleteTrip` runs.
  @override
  Future<DeleteReach> deleteReach(
    String id, {
    Map<String, Set<String>> alongside = const {},
  }) async {
    final documents = await countDocuments(await deletedDocumentOwners(id));
    final reach = await countDeleted(
      'trips',
      id,
      byHand: _deletedByHand,
      except: const {'documents'},
    );
    return DeleteReach(
      records: {if (documents > 0) 'documents': documents},
      parts: reach.parts,
      unlinked: reach.unlinked,
    );
  }

  /// The trip's children whose keys have no action, which `deleteTrip`
  /// deletes before the trip, with the rows they hold.
  static const _deletedByHand = {
    'liveaboard_detail_records',
    'trip_itinerary_days',
    'trip_day_weather',
    'trip_cylinders',
    'trip_checklists',
    'trip_checklist_sections',
    'trip_checklist_items',
  };

  @override
  Future<String> create(String diverId, Map<String, Object?> values) async {
    final now = DateTime.now();
    final blank = Trip(
      id: '',
      diverId: diverId,
      name: values['name']! as String,
      startDate: calendarDay(values['start_date']),
      endDate: calendarDay(values['end_date']),
      createdAt: now,
      updatedAt: now,
    );
    final saved = await _r.trips.createTrip(_applied(blank, values));
    if (saved.tripType == TripType.liveaboard) {
      await _r.itineraryDays.saveAll(_generated(saved.id, values));
    }
    return saved.id;
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    final current =
        await _r.trips.getTripById(id) ??
        (throw AgentToolException(
          AgentToolErrorCode.writeRefused,
          'Trip $id no longer exists.',
          details: {'id': id},
        ));
    if (_savesTrip(update.values)) {
      final next = _applied(current, update.values);
      final days = await _daysOnceDated(current, next);
      await _r.trips.updateTrip(next, actingDiverId: ownerId);
      if (days.isNotEmpty) await _r.itineraryDays.saveAll(days);
      if (current.tripType == TripType.liveaboard &&
          next.tripType != TripType.liveaboard) {
        await LiveaboardDetailsRepository().deleteByTripId(id);
      }
    }
    await applyShares(
      _r,
      SharedItemKind.trip,
      id,
      ownerId,
      update,
      everyone: update.values['is_shared'] as bool? ?? current.isShared,
    );
    if (update.relations['dive_ids']?.add case final add? when add.isNotEmpty) {
      await _r.trips.assignDivesToTrip(add.toList(), id);
    }
    if (update.relations['equipment_ids'] case final gear?) {
      if (gear.add.isNotEmpty) await _r.tripEquipment.pack(id, gear.add);
      for (final itemId in gear.remove) {
        await _r.tripEquipment.unpack(id, itemId);
      }
    }
    if (update.values.containsKey('bag_contents')) {
      await setBagContents(_r, id, ownerId, update.values['bag_contents']);
    }
    await writeCover(_r, AgentCover.trip, id, update.values);
  }

  @override
  Future<void> delete(String id, String? ownerId) async {
    final deleted = await _r.trips.deleteTrip(id, actingDiverId: ownerId);
    if (!deleted) {
      throw AgentToolException(
        AgentToolErrorCode.writeRefused,
        'Trip $id belongs to another profile.',
        details: {'id': id},
      );
    }
  }

  /// [trip] with [values] applied, a named null clearing its field.
  static Trip _applied(Trip trip, Map<String, Object?> values) {
    T? kept<T>(String key, T? held) =>
        values.containsKey(key) ? values[key] as T? : held;
    final type = values['trip_type'] as String?;
    return trip.copyWith(
      name: values['name'] as String?,
      tripType: type == null ? null : TripType.values.byName(type),
      // A named null clears the dates (both, as tripProblem requires).
      startDate: values.containsKey('start_date')
          ? calendarDay(values['start_date'])
          : trip.startDate,
      endDate: values.containsKey('end_date')
          ? calendarDay(values['end_date'])
          : trip.endDate,
      location: kept('location', trip.location),
      resortName: kept('resort_name', trip.resortName),
      liveaboardName: kept('liveaboard_name', trip.liveaboardName),
      notes: values['notes'] as String?,
      isShared: values['is_shared'] as bool?,
      returnFlightAt: kept('return_flight_time', trip.returnFlightAt),
      expectedDives: kept('expected_dives', trip.expectedDives),
      expectedRuntimeMinutes: kept(
        'expected_runtime_minutes',
        trip.expectedRuntimeMinutes,
      ),
      diversSharingCylinders: values['divers_sharing_cylinders'] as int?,
      divesPerDayTarget: kept('dives_per_day_target', trip.divesPerDayTarget),
      parentTripId: kept('parent_trip_id', trip.parentTripId),
      visibilityScalePreset: values.containsKey('visibility_scale')
          ? tripVisibilityPresetFrom(values['visibility_scale'] as String?)
          : trip.visibilityScalePreset,
      visibilityExcellentM: kept(
        'visibility_excellent_m',
        trip.visibilityExcellentM,
      ),
      visibilityGoodM: kept('visibility_good_m', trip.visibilityGoodM),
      visibilityModerateM: kept(
        'visibility_moderate_m',
        trip.visibilityModerateM,
      ),
    );
  }
}
