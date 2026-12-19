import 'package:drift/drift.dart';
import 'package:submersion/core/database/database.dart';

/// Rows for the Insights map repository tests. Ids come from a counter, not
/// the clock, so two inserts in one tick never collide (issue #2279).
class MapTestSeed {
  MapTestSeed(this.db);

  final AppDatabase db;
  var _next = 0;

  String _id(String prefix) => '$prefix-${_next++}';

  Future<String> diver({String name = 'Test Diver'}) async {
    final id = _id('diver');
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: Value(id),
            name: Value(name),
            medicalNotes: const Value(''),
            notes: const Value(''),
            isDefault: const Value(false),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  Future<String> site({
    String? name,
    double? lat = 12.0,
    double? lon = -68.0,
    String? entryMethod,
    String? waterType,
  }) async {
    final id = _id('site');
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion.insert(
            id: id,
            name: name ?? 'Site $id',
            latitude: Value(lat),
            longitude: Value(lon),
            entryMethod: Value(entryMethod),
            waterType: Value(waterType),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    return id;
  }

  /// A dive at [siteId] (none when null). [at] defaults to a fresh day so
  /// dives inserted in order are in date order.
  Future<String> dive({
    required String? siteId,
    String? diverId,
    DateTime? at,
    double? maxDepth,
    double? avgDepth,
    double? waterTemp,
    int? rating,
    int? runtime,
    String? diveMode,
    String? entryMethod,
    String? waterType,
    double? visibilityMeters,
    double? visibilityMin,
    double? visibilityMax,
    String? visibility,
    bool excluded = false,
    bool excludedFromGas = false,
    bool planned = false,
    bool draft = false,
    String? tripId,
    String? courseId,
  }) async {
    final id = _id('dive');
    final when = at ?? DateTime.utc(2025, 1, 1).add(Duration(days: _next));
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diverId: Value(diverId),
            siteId: Value(siteId),
            diveDateTime: Value(when.millisecondsSinceEpoch),
            maxDepth: Value(maxDepth),
            avgDepth: Value(avgDepth),
            waterTemp: Value(waterTemp),
            rating: Value(rating),
            runtime: Value(runtime),
            diveMode: diveMode == null ? const Value.absent() : Value(diveMode),
            entryMethod: Value(entryMethod),
            waterType: Value(waterType),
            visibilityMeters: Value(visibilityMeters),
            visibilityMinMeters: Value(visibilityMin),
            visibilityMaxMeters: Value(visibilityMax),
            visibility: Value(visibility),
            excludedFromStats: Value(excluded),
            excludedFromGasStats: Value(excludedFromGas),
            isPlanned: Value(planned),
            isDraft: Value(draft),
            tripId: Value(tripId),
            courseId: Value(courseId),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// A cylinder on [diveId] breathing [o2] percent oxygen and [he] helium.
  Future<void> tank(String diveId, {double o2 = 21, double he = 0}) async {
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion(
            id: Value(_id('tank')),
            diveId: Value(diveId),
            o2Percent: Value(o2),
            hePercent: Value(he),
          ),
        );
  }

  /// Tags [diveId] with the dive type [typeId].
  Future<void> diveType(String diveId, String typeId) async {
    await db
        .into(db.diveDiveTypes)
        .insert(
          DiveDiveTypesCompanion(
            id: Value(_id('ddt')),
            diveId: Value(diveId),
            diveTypeId: Value(typeId),
            createdAt: const Value(0),
          ),
        );
  }

  /// A species named [name].
  Future<String> species(String name) async {
    final id = _id('species');
    await db
        .into(db.species)
        .insert(
          SpeciesCompanion(
            id: Value(id),
            commonName: Value(name),
            category: const Value('fish'),
          ),
        );
    return id;
  }

  /// A sighting of [speciesId] on [diveId].
  Future<void> sighting(String diveId, String speciesId) async {
    await db
        .into(db.sightings)
        .insert(
          SightingsCompanion(
            id: Value(_id('sighting')),
            diveId: Value(diveId),
            speciesId: Value(speciesId),
          ),
        );
  }

  /// A trip named [name].
  Future<String> trip({String name = 'Trip'}) async {
    final id = _id('trip');
    await db
        .into(db.trips)
        .insert(
          TripsCompanion(
            id: Value(id),
            name: Value(name),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// A piece of gear named [name].
  Future<String> equipment(String name) async {
    final id = _id('gear');
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion(
            id: Value(id),
            name: Value(name),
            type: const Value('regulator'),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// Records [equipmentId] as used on [diveId].
  Future<void> gear(String diveId, String equipmentId) async {
    await db
        .into(db.diveEquipment)
        .insert(
          DiveEquipmentCompanion(
            diveId: Value(diveId),
            equipmentId: Value(equipmentId),
          ),
        );
  }

  /// Sets custom field [key] to [value] on [diveId].
  Future<void> customField(String diveId, String key, String value) async {
    await db
        .into(db.diveCustomFields)
        .insert(
          DiveCustomFieldsCompanion(
            id: Value(_id('field')),
            diveId: Value(diveId),
            fieldKey: Value(key),
            fieldValue: Value(value),
            createdAt: const Value(0),
          ),
        );
  }

  /// A tag named [name].
  Future<String> tag(String name) async {
    final id = _id('tag');
    await db
        .into(db.tags)
        .insert(
          TagsCompanion(
            id: Value(id),
            name: Value(name),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// Tags [diveId] with [tagId].
  Future<void> diveTag(String diveId, String tagId) async {
    await db
        .into(db.diveTags)
        .insert(
          DiveTagsCompanion(
            id: Value(_id('dtag')),
            diveId: Value(diveId),
            tagId: Value(tagId),
            createdAt: const Value(0),
          ),
        );
  }

  /// A tide record of [state] on [diveId].
  Future<void> tide(String diveId, String state) async {
    await db
        .into(db.tideRecords)
        .insert(
          TideRecordsCompanion(
            id: Value(_id('tide')),
            diveId: Value(diveId),
            heightMeters: const Value(1),
            tideState: Value(state),
            createdAt: const Value(0),
          ),
        );
  }

  /// A course named [name] for [diverId].
  Future<String> course(String diverId, String name) async {
    final id = _id('course');
    await db
        .into(db.courses)
        .insert(
          CoursesCompanion(
            id: Value(id),
            diverId: Value(diverId),
            name: Value(name),
            agency: const Value('padi'),
            startDate: const Value(0),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }
}
