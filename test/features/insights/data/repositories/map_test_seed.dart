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
    double? altitude,
    String? diverId,
    String? country,
    String? region,
    String? sharedLibraryId,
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
            altitude: Value(altitude),
            diverId: Value(diverId),
            country: Value(country),
            region: Value(region),
            sharedLibraryId: Value(sharedLibraryId),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    return id;
  }

  /// [diverId] joins the shared site library [libraryId].
  Future<String> libraryMembership(String diverId, String libraryId) async {
    final id = _id('membership');
    await db
        .into(db.sharedLibraryMemberships)
        .insert(
          SharedLibraryMembershipsCompanion.insert(
            id: id,
            diverId: diverId,
            libraryId: libraryId,
            memberId: 'member-$id',
            displayName: 'Member',
            libraryName: 'Library',
            backendKind: 'webdav',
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
    int? diveNumber,
    (double, double)? entryFix,
    (double, double)? exitFix,
    String? outingId,
    double? altitude,
    DateTime? entryTime,
    String? diveCenterId,
    String? currentDirection,
    String? currentStrength,
    String? windDirection,
    double? windSpeed,
    String? buddyText,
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
            diveCenterId: Value(diveCenterId),
            courseId: Value(courseId),
            diveNumber: Value(diveNumber),
            entryLatitude: Value(entryFix?.$1),
            entryLongitude: Value(entryFix?.$2),
            exitLatitude: Value(exitFix?.$1),
            exitLongitude: Value(exitFix?.$2),
            outingId: Value(outingId),
            altitude: Value(altitude),
            entryTime: Value(entryTime?.millisecondsSinceEpoch),
            currentDirection: Value(currentDirection),
            currentStrength: Value(currentStrength),
            windDirection: Value(windDirection),
            windSpeed: Value(windSpeed),
            buddy: Value(buddyText),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  Future<String> buddy(
    String name, {
    String? suffix,
    bool excluded = false,
    String? diverId,
  }) async {
    final id = _id('buddy');
    await db
        .into(db.buddies)
        .insert(
          BuddiesCompanion.insert(
            id: id,
            name: name,
            nameSuffix: Value(suffix),
            excludedFromRankings: Value(excluded),
            diverId: Value(diverId),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    return id;
  }

  Future<void> diveBuddy(
    String diveId,
    String buddyId, {
    String role = 'buddy',
  }) => db
      .into(db.diveBuddies)
      .insert(
        DiveBuddiesCompanion.insert(
          id: _id('link'),
          diveId: diveId,
          buddyId: buddyId,
          role: Value(role),
          createdAt: 0,
        ),
      );

  /// A GPS track recorded from [start] to [end] (null while it is still
  /// recording), trimmed to [trimStart] and [trimEnd] when given.
  Future<String> gpsTrack({
    required DateTime start,
    required DateTime? end,
    DateTime? trimStart,
    DateTime? trimEnd,
    String? name,
  }) async {
    final id = _id('gps');
    await db
        .into(db.gpsTracks)
        .insert(
          GpsTracksCompanion(
            id: Value(id),
            startTime: Value(start.millisecondsSinceEpoch),
            endTime: Value(end?.millisecondsSinceEpoch),
            trimStartTime: Value(trimStart?.millisecondsSinceEpoch),
            trimEndTime: Value(trimEnd?.millisecondsSinceEpoch),
            name: Value(name),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// An underwater track, anchored at [anchor] when given, linked to
  /// [diveId] and owned by [diverId] when given.
  Future<String> navTrack({
    String? diveId,
    String? diverId,
    (double, double)? anchor,
    String? name,
    String? sourceRef,
    DateTime? start,
    double? distance,
    double? maxDepth,
  }) async {
    final id = _id('nav');
    final when = (start ?? DateTime.utc(2025, 1, 1).add(Duration(days: _next)))
        .millisecondsSinceEpoch;
    await db
        .into(db.navTracks)
        .insert(
          NavTracksCompanion(
            id: Value(id),
            diveId: Value(diveId),
            diverId: Value(diverId),
            source: const Value('seacraft_enc'),
            sourceRef: Value(sourceRef),
            name: Value(name),
            startTime: Value(when),
            endTime: Value(when + 3600000),
            pointCount: const Value(0),
            totalDistance: Value(distance),
            maxDepth: Value(maxDepth),
            anchorLatitude: Value(anchor?.$1),
            anchorLongitude: Value(anchor?.$2),
            points: Value(Uint8List(0)),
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
  Future<String> species(String name, {bool isGroup = false}) async {
    final id = _id('species');
    await db
        .into(db.species)
        .insert(
          SpeciesCompanion(
            id: Value(id),
            commonName: Value(name),
            category: const Value('fish'),
            isGroup: Value(isGroup),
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

  /// A trip named [name], owned by [diverId] when given, a side trip of
  /// [parentTripId] when given.
  Future<String> trip({
    String name = 'Trip',
    String? diverId,
    DateTime? start,
    DateTime? end,
    String? type,
    String? liveaboardName,
    String? parentTripId,
  }) async {
    final id = _id('trip');
    await db
        .into(db.trips)
        .insert(
          TripsCompanion(
            id: Value(id),
            diverId: Value(diverId),
            name: Value(name),
            startDate: Value(start?.millisecondsSinceEpoch),
            endDate: Value(end?.millisecondsSinceEpoch),
            tripType: type == null ? const Value.absent() : Value(type),
            liveaboardName: Value(liveaboardName),
            parentTripId: Value(parentTripId),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// Day [dayNumber] of [tripId]'s itinerary, at [at] when given.
  Future<void> itineraryDay(
    String tripId,
    int dayNumber, {
    required DateTime date,
    (double, double)? at,
  }) async {
    await db
        .into(db.tripItineraryDays)
        .insert(
          TripItineraryDaysCompanion(
            id: Value(_id('day')),
            tripId: Value(tripId),
            dayNumber: Value(dayNumber),
            date: Value(date.millisecondsSinceEpoch),
            latitude: Value(at?.$1),
            longitude: Value(at?.$2),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
  }

  /// The liveaboard details of [tripId].
  Future<void> liveaboard(
    String tripId, {
    String vessel = 'Vessel',
    (double, double)? embark,
    (double, double)? disembark,
  }) async {
    await db
        .into(db.liveaboardDetailRecords)
        .insert(
          LiveaboardDetailRecordsCompanion(
            id: Value(_id('boat')),
            tripId: Value(tripId),
            vesselName: Value(vessel),
            embarkLatitude: Value(embark?.$1),
            embarkLongitude: Value(embark?.$2),
            disembarkLatitude: Value(disembark?.$1),
            disembarkLongitude: Value(disembark?.$2),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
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

  /// A near-miss report of [diverId] (unowned when null), on [diveId] when
  /// given. The narrative is set so a test can tell it is never read.
  Future<String> incident({
    String? diverId,
    String? diveId,
    DateTime? at,
    String category = 'buoyancy',
    String severity = 'minor',
    String narrative = 'private narrative',
  }) async {
    final id = _id('incident');
    final when = at ?? DateTime.utc(2025, 1, 1).add(Duration(days: _next));
    await db
        .into(db.incidents)
        .insert(
          IncidentsCompanion(
            id: Value(id),
            diverId: Value(diverId),
            diveId: Value(diveId),
            occurredAt: Value(when.millisecondsSinceEpoch),
            category: Value(category),
            severity: Value(severity),
            narrative: Value(narrative),
            contributingFactors: const Value('private factors'),
            lessonsLearned: const Value('private lessons'),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// The marker that says the safety review looked at [diveId].
  Future<void> review(String diveId) async {
    await db
        .into(db.diveSafetyReviews)
        .insert(
          DiveSafetyReviewsCompanion(
            diveId: Value(diveId),
            engineVersion: const Value(1),
            reviewedAt: const Value(0),
          ),
        );
  }

  /// A safety finding on [diveId], dismissed when [dismissed].
  Future<String> finding(
    String diveId, {
    String rule = 'rapidAscent',
    String severity = 'caution',
    bool dismissed = false,
  }) async {
    final id = _id('finding');
    await db
        .into(db.diveSafetyFindings)
        .insert(
          DiveSafetyFindingsCompanion(
            id: Value(id),
            diveId: Value(diveId),
            ruleId: Value(rule),
            severity: Value(severity),
            engineVersion: const Value(1),
            dismissedAt: Value(dismissed ? 1 : null),
            createdAt: const Value(0),
          ),
        );
    return id;
  }

  /// A profile series of [samples] samples on [diveId], primary unless
  /// told otherwise: what makes a dive reviewable, when it has more than
  /// one sample.
  Future<void> profile(
    String diveId, {
    int samples = 2,
    bool primary = true,
    String? sourceId,
    String? computerId,
    int start = 0,
    int end = 60,
  }) async {
    await db
        .into(db.diveProfileSeries)
        .insert(
          DiveProfileSeriesCompanion(
            id: Value(_id('series')),
            diveId: Value(diveId),
            sourceId: Value(sourceId),
            computerId: Value(computerId),
            sampleCount: Value(samples),
            isPrimary: Value(primary),
            startTimestamp: Value(start),
            endTimestamp: Value(end),
            maxDepth: const Value(10),
            firstDepth: const Value(0),
            lastDepth: const Value(0),
            codecVersion: const Value(1),
            samples: Value(Uint8List(0)),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
  }

  /// A dive computer, for a data source to name.
  Future<String> computer() async {
    final id = _id('computer');
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: Value(id),
            name: Value(id),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// A data source of [diveId]: a computer's recording, or with no
  /// computer and no series of its own a source that is metadata only.
  Future<String> source(
    String diveId, {
    String? computerId,
    bool primary = false,
  }) async {
    final id = _id('source');
    final at = DateTime.utc(2026, 1, 1, 0, _next);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: Value(id),
            diveId: Value(diveId),
            computerId: Value(computerId),
            isPrimary: Value(primary),
            importedAt: Value(at),
            createdAt: Value(at),
          ),
        );
    return id;
  }

  /// A dive centre of [diverId], at [lat], [lon] when given.
  Future<String> diveCentre({
    String? name,
    String? diverId,
    double? lat = 12.15,
    double? lon = -68.27,
  }) async {
    final id = _id('centre');
    await db
        .into(db.diveCenters)
        .insert(
          DiveCentersCompanion(
            id: Value(id),
            diverId: Value(diverId),
            name: Value(name ?? 'Centre $id'),
            latitude: Value(lat),
            longitude: Value(lon),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// A cylinder slot on [tripId]'s gas ledger.
  Future<String> tripCylinder(String tripId) async {
    final id = _id('slot');
    await db
        .into(db.tripCylinders)
        .insert(
          TripCylindersCompanion(
            id: Value(id),
            tripId: Value(tripId),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// A ledger event on [slotId]: a fill at [centreId] unless [kind] says
  /// otherwise, of the mix ordered ([o2], [he]) or analysed.
  Future<String> fill(
    String slotId, {
    String? centreId,
    double? o2,
    double? he,
    double? analyzedO2,
    double? analyzedHe,
    String kind = 'fill',
  }) async {
    final id = _id('fill');
    await db
        .into(db.tripCylinderEvents)
        .insert(
          TripCylinderEventsCompanion(
            id: Value(id),
            tripCylinderId: Value(slotId),
            kind: Value(kind),
            occurredAt: Value(_next),
            o2Percent: Value(o2),
            hePercent: Value(he),
            analyzedO2: Value(analyzedO2),
            analyzedHe: Value(analyzedHe),
            diveCenterId: Value(centreId),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// A fill in a cylinder's own history: a station name and no place.
  Future<void> passportFill({String? diverId}) async {
    await db
        .into(db.cylinderFills)
        .insert(
          CylinderFillsCompanion(
            id: Value(_id('pfill')),
            diverId: Value(diverId),
            passportId: const Value('passport'),
            filledAt: const Value(0),
            o2Percent: const Value(32),
            stationName: const Value('Some compressor'),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
  }

  /// [diverId] hides [siteId] from their own profile.
  Future<void> siteHide(String siteId, String diverId) async {
    await db
        .into(db.siteHides)
        .insert(
          SiteHidesCompanion(
            id: Value(_id('hide')),
            siteId: Value(siteId),
            diverId: Value(diverId),
            createdAt: const Value(0),
          ),
        );
  }

  /// A wish for [siteId] on [tripId], ticked off by hand when [checkedOff].
  Future<String> wish(
    String tripId,
    String siteId, {
    bool checkedOff = false,
  }) async {
    final id = _id('wish');
    await db
        .into(db.tripSiteWishes)
        .insert(
          TripSiteWishesCompanion(
            id: Value(id),
            tripId: Value(tripId),
            siteId: Value(siteId),
            checkedOffAt: Value(checkedOff ? 1 : null),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }

  /// A feature the diver marked on [siteId].
  Future<String> feature(
    String siteId, {
    String type = 'wreck',
    String name = '',
    double lat = 12.0005,
    double lon = -68.0005,
    double? bearing,
    double? depth,
    String notes = '',
  }) async {
    final id = _id('feature');
    await db
        .into(db.siteFeatures)
        .insert(
          SiteFeaturesCompanion(
            id: Value(id),
            siteId: Value(siteId),
            type: Value(type),
            name: Value(name),
            latitude: Value(lat),
            longitude: Value(lon),
            bearingDeg: Value(bearing),
            depthMeters: Value(depth),
            notes: Value(notes),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    return id;
  }
}
