import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/core/data/visibility/shared_item_policy.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/agent_access/data/documents/document_dates.dart';
import 'package:submersion/features/agent_access/data/documents/trip_documents.dart';
import 'package:submersion/features/agent_access/data/records/families/trip_bag_contents.dart';
import 'package:submersion/features/agent_access/data/records/record_entity.dart';
import 'package:submersion/features/agent_access/data/records/record_reader.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/records/record_scope.dart';
import 'package:submersion/features/checklists/domain/entities/trip_checklist.dart';
import 'package:submersion/features/checklists/domain/entities/trip_checklist_item.dart';
import 'package:submersion/features/checklists/domain/entities/trip_checklist_section.dart';
import 'package:submersion/features/trips/domain/entities/itinerary_day.dart';
import 'package:submersion/features/trips/domain/entities/liveaboard_details.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder_event.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';

final _tripScope = rootScope(QuerySubject.trips);
final _viaTrip = viaParent('trips', 'trip_id', _tripScope);
final _viaChecklist = viaParent('trip_checklists', 'checklist_id', _viaTrip);

/// Trips and everything planned or recorded against them.
List<RecordEntry> tripEntries(RecordRepositories r) => [
  RecordEntity<Trip>(
    name: 'trips',
    table: 'trips',
    scope: _tripScope,
    orderBy: 'r0.start_date IS NULL, r0.start_date DESC',
    load: (ids, load) => loadEachOrAll(
      ids,
      r.trips.getTripById,
      () => r.trips.getAllTrips(diverId: load.diverId),
      (t) => t.id,
    ),
    document: tripDocument,
    summaryKeys: const ['name', 'start_date', 'end_date', 'location'],
    blocks: {
      'itinerary': (trip, _) async => [
        for (final d in await r.itineraryDays.getByTripId(trip.id))
          itineraryDayDocument(d),
      ],
      'liveaboard': (trip, _) async {
        final details = await r.liveaboard.getByTripId(trip.id);
        return details == null ? null : liveaboardDetailsDocument(details);
      },
      'cylinders': (trip, _) async => [
        for (final c in await r.tripCylinders.getCylindersForTrip(trip.id))
          tripCylinderDocument(c),
      ],
      'checklists': (trip, load) async => [
        for (final list in await r.tripChecklistLists.getChecklistsForTrip(
          trip.id,
        ))
          {
            ...tripChecklistDocument(list),
            'sections': [
              for (final s in await r.tripChecklists.getSectionsForChecklist(
                list.id,
              ))
                tripChecklistSectionDocument(s),
            ],
            'items': [
              for (final i in await r.tripChecklists.getByChecklistId(
                list.id,
                viewerId: load.diverId,
              ))
                tripChecklistItemDocument(i),
            ],
          },
      ],
      'dive_ids': (trip, load) =>
          r.trips.getDiveIdsForTrip(trip.id, diverId: load.diverId),
      'equipment_ids': (trip, load) async => RecordReader(r.db).visibleRows(
        'equipment',
        rootScope(QuerySubject.equipment),
        await r.tripEquipment.equipmentIdsForTrip(trip.id),
        load.diverId,
      ),
      // Each packed bag to the packed gear riding in it (issue #4945).
      'bag_contents': (trip, load) => bagContentsOf(r, trip.id, load.diverId),
      'side_trips': (trip, load) async => [
        for (final side in await r.sideTrips.getSideTrips(
          trip.id,
          diverId: load.diverId,
        ))
          {
            'id': side.id,
            'name': side.name,
            'start_date': calendarDate(side.startDate),
            'end_date': calendarDate(side.endDate),
          },
      ],
      'shares': (trip, _) async => (await r.itemShares.storedProfileIds(
        SharedItemKind.trip,
        trip.id,
      )).toList(),
    },
  ),
  childEntity<ItineraryDay>(
    r,
    name: 'itinerary_days',
    table: 'trip_itinerary_days',
    scope: _viaTrip,
    parentColumn: 'trip_id',
    orderBy: 'r0.trip_id, r0.day_number',
    idOf: (d) => d.id,
    byParents: (trips) => eachParent(trips, r.itineraryDays.getByTripId),
    document: itineraryDayDocument,
    summaryKeys: const ['trip_id', 'day_number', 'day_date', 'day_type'],
  ),
  childEntity<TripSiteWish>(
    r,
    name: 'trip_site_wishes',
    table: 'trip_site_wishes',
    scope: _viaTrip,
    parentColumn: 'trip_id',
    orderBy: 'r0.trip_id, r0.created_at',
    idOf: (w) => w.id,
    byParents: (trips) => eachParent(trips, r.siteWishes.getByTripId),
    document: tripSiteWishDocument,
    summaryKeys: const ['trip_id', 'site_id', 'checked_off'],
  ),
  // A diver's own courses on trips (issue #5913): a course is one profile's,
  // so another profile's on a shared trip is never read.
  RecordEntity<TripCourseLink>(
    name: 'trip_courses',
    table: 'trip_courses',
    scope: viaParent('courses', 'course_id', rootScope(QuerySubject.courses)),
    parentColumn: 'trip_id',
    orderBy: 'r0.trip_id, r0.created_at',
    load: (ids, _) => loadEach(ids, r.tripCourses.getById),
    document: tripCourseDocument,
    summaryKeys: const ['trip_id', 'course_id', 'days'],
  ),
  // A diver's own cost lines on trips (issue #5286): another profile's
  // money on a shared trip is never read.
  RecordEntity<TripCost>(
    name: 'trip_costs',
    table: 'trip_costs',
    scope: owned(),
    parentColumn: 'trip_id',
    orderBy: 'r0.trip_id, r0.sort_order',
    load: (ids, _) => loadEach(ids, r.tripCosts.getById),
    document: tripCostDocument,
    summaryKeys: const [
      'trip_id',
      'description',
      'total',
      'currency',
      'status',
    ],
  ),
  childEntity<LiveaboardDetails>(
    r,
    name: 'liveaboard_details',
    table: 'liveaboard_detail_records',
    scope: _viaTrip,
    parentColumn: 'trip_id',
    idOf: (l) => l.id,
    byParents: (trips) async => {
      for (final id in trips)
        if (await r.liveaboard.getByTripId(id) case final details?)
          id: [details],
    },
    document: liveaboardDetailsDocument,
    summaryKeys: const ['trip_id', 'vessel_name', 'embark_port'],
  ),
  RecordEntity<TripCylinder>(
    name: 'trip_cylinders',
    table: 'trip_cylinders',
    scope: _viaTrip,
    parentColumn: 'trip_id',
    orderBy: 'r0.trip_id, r0.sort_order',
    load: (ids, _) => loadEach(ids, r.tripCylinders.getCylinderById),
    document: tripCylinderDocument,
    summaryKeys: const ['trip_id', 'label', 'volume_l'],
  ),
  childEntity<TripCylinderEvent>(
    r,
    name: 'trip_cylinder_events',
    table: 'trip_cylinder_events',
    scope: viaParent('trip_cylinders', 'trip_cylinder_id', _viaTrip),
    parentColumn: 'trip_cylinder_id',
    orderBy: 'r0.trip_cylinder_id, r0.occurred_at',
    idOf: (e) => e.id,
    byParents: (cylinders) =>
        eachParent(cylinders, r.tripCylinders.getEventsForCylinder),
    document: tripCylinderEventDocument,
    summaryKeys: const ['trip_cylinder_id', 'kind', 'occurred_time'],
  ),
  childEntity<TripChecklist>(
    r,
    name: 'trip_checklists',
    table: 'trip_checklists',
    scope: _viaTrip,
    parentColumn: 'trip_id',
    orderBy: 'r0.trip_id, r0.sort_order',
    idOf: (l) => l.id,
    byParents: (trips) =>
        eachParent(trips, r.tripChecklistLists.getChecklistsForTrip),
    document: tripChecklistDocument,
    summaryKeys: const ['trip_id', 'name'],
  ),
  childEntity<TripChecklistSection>(
    r,
    name: 'trip_checklist_sections',
    table: 'trip_checklist_sections',
    scope: _viaChecklist,
    parentColumn: 'checklist_id',
    orderBy: 'r0.checklist_id, r0.sort_order',
    idOf: (s) => s.id,
    byParents: (lists) =>
        eachParent(lists, r.tripChecklists.getSectionsForChecklist),
    document: tripChecklistSectionDocument,
    summaryKeys: const ['checklist_id', 'title'],
  ),
  childEntity<TripChecklistItem>(
    r,
    name: 'trip_checklist_items',
    table: 'trip_checklist_items',
    scope: _viaChecklist,
    parentColumn: 'checklist_id',
    orderBy: 'r0.checklist_id, r0.sort_order',
    idOf: (i) => i.id,
    // As the asking diver reads them: on a shared trip, a gear item for the
    // owner's gear hidden from that diver is a plain item, as in the app.
    byParentsAs: (lists, load) => eachParent(
      lists,
      (id) => r.tripChecklists.getByChecklistId(id, viewerId: load.diverId),
    ),
    document: tripChecklistItemDocument,
    summaryKeys: const ['checklist_id', 'title', 'is_done', 'due_date'],
  ),
];
