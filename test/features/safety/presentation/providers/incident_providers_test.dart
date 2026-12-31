import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/safety/data/repositories/incident_repository.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/presentation/providers/incident_providers.dart';

import '../../../../helpers/mock_providers.dart';

/// Serves canned incident lists without a database and records the scoping
/// diver id the provider passes through.
class _FakeIncidentRepository extends IncidentRepository {
  _FakeIncidentRepository(this.incidents);

  final List<Incident> incidents;
  String? queriedDiverId;

  @override
  Stream<void> watchChanges() => const Stream.empty();

  @override
  Future<List<Incident>> getIncidents({String? diverId}) async {
    queriedDiverId = diverId;
    return incidents;
  }

  @override
  Future<List<Incident>> getIncidentsForDive(
    String diveId, {
    String? diverId,
  }) async {
    queriedDiverId = diverId;
    return incidents.where((i) => i.diveId == diveId).toList();
  }
}

void main() {
  Incident incident({String? diveId}) => Incident(
    id: 'i1',
    occurredAt: DateTime.utc(2026, 7, 10),
    category: IncidentCategory.gasSupply,
    severity: IncidentSeverity.moderate,
    narrative: 'Free-flow at 18 m.',
    createdAt: DateTime.utc(2026, 7, 10),
    updatedAt: DateTime.utc(2026, 7, 10),
    diveId: diveId,
  );

  test('incidentsProvider scopes to the active diver', () async {
    final repo = _FakeIncidentRepository([incident()]);
    final diver = MockCurrentDiverIdNotifier();
    await diver.setCurrentDiver('diver-1');

    final container = ProviderContainer(
      overrides: [
        incidentRepositoryProvider.overrideWithValue(repo),
        currentDiverIdProvider.overrideWith((ref) => diver),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver-1'),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(incidentsProvider.future);
    expect(result, hasLength(1));
    expect(repo.queriedDiverId, 'diver-1');
  });

  test('incidentsProvider scopes to the validated diver', () async {
    // A new incident is saved under the validated diver id. With a stale
    // raw id (a restore, or a sync that removed the diver) a list scoped to
    // the raw id would not show the incident just saved.
    final repo = _FakeIncidentRepository([incident()]);
    final diver = MockCurrentDiverIdNotifier();
    await diver.setCurrentDiver('gone');

    final container = ProviderContainer(
      overrides: [
        incidentRepositoryProvider.overrideWithValue(repo),
        currentDiverIdProvider.overrideWith((ref) => diver),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'kept'),
      ],
    );
    addTearDown(container.dispose);

    await container.read(incidentsProvider.future);
    expect(repo.queriedDiverId, 'kept');
  });

  test('incidentsForDiveProvider filters by dive', () async {
    final repo = _FakeIncidentRepository([
      incident(diveId: 'dive-9'),
      incident(diveId: 'other'),
    ]);

    final container = ProviderContainer(
      overrides: [
        incidentRepositoryProvider.overrideWithValue(repo),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'kept'),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      incidentsForDiveProvider('dive-9').future,
    );
    expect(result, hasLength(1));
    expect(result.single.diveId, 'dive-9');
    // Reports are private: another profile's report on a shared dive stays
    // out, so the query is scoped to the validated diver.
    expect(repo.queriedDiverId, 'kept');
  });
}
