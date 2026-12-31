import 'package:collection/collection.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/safety/data/repositories/incident_repository.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';

final incidentRepositoryProvider = Provider<IncidentRepository>((ref) {
  return IncidentRepository();
});

final incidentsProvider = FutureProvider<List<Incident>>((ref) async {
  final repo = ref.watch(incidentRepositoryProvider);
  ref.invalidateSelfWhen(repo.watchChanges());
  // The validated id, which new incidents are saved under: a stale raw id
  // would hide the incident just saved.
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  return repo.getIncidents(diverId: diverId);
});

final incidentsForDiveProvider = FutureProvider.family<List<Incident>, String>((
  ref,
  diveId,
) async {
  final repo = ref.watch(incidentRepositoryProvider);
  ref.invalidateSelfWhen(repo.watchChanges());
  // Reports are private: scoped as [incidentsProvider] is, so another
  // profile's report on a shared dive stays off this diver's dive page.
  // Re-read only when the diver changes: the id re-resolves on every write
  // to the divers table, and each re-read hides the reports meanwhile (see
  // [incidentsForDiveShown]).
  final diverId = await ref.watch(
    validatedCurrentDiverIdProvider.selectAsync((id) => id),
  );
  return repo.getIncidentsForDive(diveId, diverId: diverId);
});

/// [incidents] as a dive page may show them: none while a diver switch
/// re-reads them, since what is still held is the previous diver's, and a
/// report is private to its diver. None after a failed read either: an
/// error keeps the value it replaces, which after a switch is also the
/// previous diver's.
List<Incident>? incidentsForDiveShown(AsyncValue<List<Incident>> incidents) =>
    incidents.isReloading || incidents.hasError ? null : incidents.value;

/// The active diver's near-misses on [equipmentId] that name a check-in, keyed
/// by check-in id, in one read for an item's whole list of check-in rows. A
/// report without a diver reads as the active diver's and no active diver
/// reads every report, as [incidentsProvider] has it; another profile's report
/// on shared gear is left out.
final nearMissesByCheckInProvider =
    FutureProvider.family<Map<String, List<Incident>>, String>((
      ref,
      equipmentId,
    ) async {
      final repo = ref.watch(incidentRepositoryProvider);
      ref.invalidateSelfWhen(repo.watchChanges());
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      final reports = await repo.getIncidentsForEquipment(equipmentId);
      return groupBy(
        reports.where(
          (r) =>
              r.observationId != null &&
              (diverId == null || r.diverId == null || r.diverId == diverId),
        ),
        (r) => r.observationId!,
      );
    });
