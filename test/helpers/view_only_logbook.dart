import 'dart:async';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_observation_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_observation.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/gps_log/data/repositories/gps_track_repository.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/safety/data/repositories/incident_repository.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

/// The diver [seedViewOnlyLogbook] writes.
const viewOnlyDiverId = 'me';

/// Writes one of everything a logbook holds, joined up, and returns the ids
/// that fill the parameters of the app's routes, by parameter name.
Future<Map<String, String>> seedViewOnlyLogbook() async {
  final now = DateTime(2026, 6, 1);
  await DiverRepository().createDiver(
    Diver(
      id: viewOnlyDiverId,
      name: 'Alex',
      isDefault: true,
      createdAt: now,
      updatedAt: now,
    ),
  );
  const site = DiveSite(
    id: 'site',
    diverId: viewOnlyDiverId,
    name: 'Blue Corner',
    country: 'Palau',
    location: GeoPoint(7.13, 134.22),
  );
  await SiteRepository().createSite(site);
  await TripRepository().createTrip(
    Trip(
      id: 'trip',
      diverId: viewOnlyDiverId,
      name: 'Palau',
      startDate: DateTime(2026, 4, 1),
      endDate: DateTime(2026, 4, 10),
      createdAt: now,
      updatedAt: now,
    ),
  );
  await TripRepository().createTrip(
    Trip(
      id: 'next-trip',
      diverId: viewOnlyDiverId,
      name: 'Red Sea',
      startDate: DateTime(2099, 3, 1),
      endDate: DateTime(2099, 3, 8),
      createdAt: now,
      updatedAt: now,
    ),
  );
  await DiveCenterRepository().createDiveCenter(
    DiveCenter(
      id: 'center',
      diverId: viewOnlyDiverId,
      name: 'Reef Divers',
      createdAt: now,
      updatedAt: now,
    ),
  );
  await BuddyRepository().createBuddy(
    Buddy(
      id: 'buddy',
      diverId: viewOnlyDiverId,
      name: 'Ana Reyes',
      isFavorite: true,
      createdAt: now,
      updatedAt: now,
    ),
  );
  await EquipmentRepository().createEquipment(
    const EquipmentItem(
      id: 'gear',
      diverId: viewOnlyDiverId,
      name: 'Regulator',
      type: EquipmentType.regulator,
    ),
  );
  for (final (id, type, parent) in [
    ('tank', EquipmentType.tank, null),
    ('rebreather', EquipmentType.rebreather, null),
    ('cell', EquipmentType.o2Cell, 'rebreather'),
  ]) {
    await EquipmentRepository().createEquipment(
      EquipmentItem(
        id: id,
        diverId: viewOnlyDiverId,
        name: 'My $id',
        type: type,
        parentEquipmentId: parent,
      ),
    );
  }
  await EquipmentObservationRepository().create(
    equipmentId: 'gear',
    diverId: viewOnlyDiverId,
    observedAt: now,
    status: ObservationStatus.issue,
    issueTags: const [ObservationTag.leak],
  );
  await EquipmentSetRepository().createSet(
    EquipmentSet(
      id: 'set',
      diverId: viewOnlyDiverId,
      name: 'Warm water',
      equipmentIds: const ['gear'],
      createdAt: now,
      updatedAt: now,
    ),
  );
  await CourseRepository().createCourse(
    Course(
      id: 'course',
      diverId: viewOnlyDiverId,
      name: 'Rescue Diver',
      agency: CertificationAgency.padi.name,
      startDate: DateTime(2026, 2, 1),
      createdAt: now,
      updatedAt: now,
    ),
  );
  await CertificationRepository().createCertification(
    Certification(
      id: 'certification',
      diverId: viewOnlyDiverId,
      name: 'Advanced Open Water',
      agency: CertificationAgency.padi.name,
      createdAt: now,
      updatedAt: now,
    ),
  );
  await DocumentRepository().save(
    Document(
      id: 'document',
      diverId: viewOnlyDiverId,
      type: DocumentType.other,
      title: 'Boat waiver',
      createdAt: now,
      updatedAt: now,
    ),
    const [],
  );
  for (var i = 1; i <= 6; i++) {
    final at = DateTime.utc(2026, 4, 1 + i, 10);
    await DiveRepository().createDive(
      Dive(
        id: 'dive-$i',
        diverId: viewOnlyDiverId,
        diveNumber: i,
        dateTime: at,
        entryTime: at,
        exitTime: at.add(const Duration(minutes: 50)),
        bottomTime: const Duration(minutes: 45),
        runtime: const Duration(minutes: 50),
        maxDepth: 14.0 + i * 2,
        avgDepth: 12,
        waterTemp: 28,
        isFavorite: i == 1,
        site: site,
        tripId: 'trip',
        notes: 'Grey reef sharks in the current.',
        tanks: [
          DiveTank(
            id: 'tank-$i',
            volume: 11.1,
            startPressure: 200,
            endPressure: 50,
          ),
        ],
        profile: [
          for (var s = 0; s <= 50; s++)
            DiveProfilePoint(
              timestamp: s * 60,
              depth: s < 5 || s > 45 ? 5 : 14.0 + i * 2,
            ),
        ],
      ),
    );
  }
  await BuddyRepository().addBuddyToDive('dive-1', 'buddy', 'buddy');
  final species = SpeciesRepository();
  await species.createSpecies(
    id: 'species',
    commonName: 'Grey reef shark',
    category: SpeciesCategory.shark,
  );
  await species.addSighting(diveId: 'dive-1', speciesId: 'species', count: 3);
  await IncidentRepository().createIncident(
    id: 'incident',
    occurredAt: DateTime(2026, 4, 2),
    category: IncidentCategory.buoyancy,
    severity: IncidentSeverity.minor,
    narrative: 'Fast ascent from 5 m.',
    diveId: 'dive-1',
    diverId: viewOnlyDiverId,
  );
  final start = DateTime.utc(2026, 4, 2, 9).millisecondsSinceEpoch;
  final track = await GpsTrackRepository().insertImportedTrack(
    points: [
      for (var i = 0; i < 10; i++)
        GpsTrackPoint(
          timestamp: start ~/ 1000 + i * 60,
          latitude: 7.13 + i * 0.001,
          longitude: 134.22,
        ),
    ],
    startTimeMs: start,
    endTimeMs: start + 600000,
    tzOffsetMinutes: 0,
    source: 'phone',
  );
  return {
    'diveId': 'dive-1',
    'siteId': 'site',
    'equipmentId': 'gear',
    'setId': 'set',
    'buddyId': 'buddy',
    'certificationId': 'certification',
    'documentId': 'document',
    'courseId': 'course',
    'centerId': 'center',
    'tripId': 'trip',
    'speciesId': 'species',
    'id': track,
  };
}
