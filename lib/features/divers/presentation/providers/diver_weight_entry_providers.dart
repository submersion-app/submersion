import 'package:submersion/core/buoyancy/body_composition.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/divers/data/repositories/diver_health_measurement_repository.dart';
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver_health_measurement.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

final diverWeightEntryRepositoryProvider = Provider<DiverWeightEntryRepository>(
  (ref) => DiverWeightEntryRepository(),
);

final diverHealthMeasurementRepositoryProvider =
    Provider<DiverHealthMeasurementRepository>(
      (ref) => DiverHealthMeasurementRepository(),
    );

/// Raw imported measurements for the active diver, kept separate from manual
/// weight rows so partial samples cannot erase optional values.
final diverHealthMeasurementsProvider =
    FutureProvider<List<DiverHealthMeasurement>>((ref) async {
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      if (diverId == null) return const [];
      final repository = ref.watch(diverHealthMeasurementRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchChanges());
      return repository.getForDiver(diverId);
    });

/// Dated manual body-mass entries for the active diver, newest first.
final diverWeightEntriesProvider = FutureProvider<List<DiverWeightEntry>>((
  ref,
) async {
  final repository = ref.watch(diverWeightEntryRepositoryProvider);
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  if (diverId == null) return const [];
  ref.invalidateSelfWhen(repository.watchChanges());
  return repository.getEntriesForDiver(diverId);
});

/// The newest effective body mass. A manual entry wins when it is newer or
/// tied; HealthKit never updates or deletes manual rows.
final latestDiverWeightProvider = FutureProvider<DiverWeightEntry?>((
  ref,
) async {
  final entries = await ref.watch(diverWeightEntriesProvider.future);
  final manual = entries.isEmpty ? null : entries.first;
  final healthRepository = ref.watch(diverHealthMeasurementRepositoryProvider);
  try {
    ref.invalidateSelfWhen(healthRepository.watchChanges());
  } catch (_) {
    // Provider tests can exercise the manual path before the app database is
    // initialized; the manual value remains fully usable in that case.
  }
  String? diverId;
  try {
    diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  } catch (_) {
    return manual;
  }
  if (diverId == null) return manual;
  final imported = await healthRepository.latest(
    diverId,
    HealthBodyMeasurementType.bodyMass,
  );
  if (imported == null ||
      (manual != null &&
          (_sameLocalDay(imported.measuredAt, manual.measuredAt) ||
              !imported.measuredAt.isAfter(manual.measuredAt)))) {
    return manual;
  }
  return DiverWeightEntry(
    id: 'health:${imported.id}',
    diverId: imported.diverId,
    measuredAt: imported.measuredAt,
    weightKg: imported.value,
    createdAt: imported.createdAt,
    updatedAt: imported.updatedAt,
    sourceKind: imported.sourceKind,
    sourceId: imported.sourceId,
    sourceName: imported.sourceName,
    sourceDeviceId: imported.sourceDeviceId,
    sourceUnit: imported.sourceUnit,
    sourceMeasuredAt: imported.measuredAt,
  );
});

/// The newest plausible height, selected independently from body mass.
final latestDiverHeightProvider = FutureProvider<double?>((ref) async {
  final entries = await ref.watch(diverWeightEntriesProvider.future);
  final manual = _latestManualMeasurement(
    entries,
    (entry) => entry.heightCm,
    BodyComposition.isPlausibleHeight,
  );
  final healthRepository = ref.watch(diverHealthMeasurementRepositoryProvider);
  try {
    ref.invalidateSelfWhen(healthRepository.watchChanges());
  } catch (_) {
    // See [latestDiverWeightProvider].
  }
  String? diverId;
  try {
    diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  } catch (_) {
    return manual?.value;
  }
  final imported = diverId == null
      ? null
      : await healthRepository.latest(
          diverId,
          HealthBodyMeasurementType.height,
          isPlausible: BodyComposition.isPlausibleHeight,
        );
  return _preferManualOrImported(
    manual,
    imported,
    BodyComposition.isPlausibleHeight,
  );
});

/// The newest plausible body-fat percentage, selected independently from
/// weight and height.
final latestDiverBodyFatProvider = FutureProvider<double?>((ref) async {
  final entries = await ref.watch(diverWeightEntriesProvider.future);
  final manual = _latestManualMeasurement(
    entries,
    (entry) => entry.bodyFatPercent,
    BodyComposition.isPlausibleBodyFat,
  );
  final healthRepository = ref.watch(diverHealthMeasurementRepositoryProvider);
  try {
    ref.invalidateSelfWhen(healthRepository.watchChanges());
  } catch (_) {
    // See [latestDiverWeightProvider].
  }
  String? diverId;
  try {
    diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  } catch (_) {
    return manual?.value;
  }
  final imported = diverId == null
      ? null
      : await healthRepository.latest(
          diverId,
          HealthBodyMeasurementType.bodyFatPercentage,
          isPlausible: BodyComposition.isPlausibleBodyFat,
        );
  return _preferManualOrImported(
    manual,
    imported,
    BodyComposition.isPlausibleBodyFat,
  );
});

/// Retained for future validated uses; it is intentionally not used by the
/// buoyancy engine yet.
final latestDiverLeanBodyMassProvider = FutureProvider<double?>((ref) async {
  String? diverId;
  try {
    diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  } catch (_) {
    return null;
  }
  if (diverId == null) return null;
  final healthRepository = ref.watch(diverHealthMeasurementRepositoryProvider);
  try {
    ref.invalidateSelfWhen(healthRepository.watchChanges());
  } catch (_) {
    return null;
  }
  return (await healthRepository.latest(
    diverId,
    HealthBodyMeasurementType.leanBodyMass,
  ))?.value;
});

({double value, DateTime measuredAt})? _latestManualMeasurement(
  List<DiverWeightEntry> entries,
  double? Function(DiverWeightEntry entry) valueOf,
  bool Function(double value) valid,
) {
  for (final entry in entries) {
    final value = valueOf(entry);
    if (value != null && valid(value)) {
      return (value: value, measuredAt: entry.measuredAt);
    }
  }
  return null;
}

double? _preferManualOrImported(
  ({double value, DateTime measuredAt})? manual,
  DiverHealthMeasurement? imported,
  bool Function(double value) valid,
) {
  if (imported == null || !valid(imported.value)) return manual?.value;
  if (manual != null &&
      (_sameLocalDay(imported.measuredAt, manual.measuredAt) ||
          !imported.measuredAt.isAfter(manual.measuredAt))) {
    return manual.value;
  }
  return imported.value;
}

bool _sameLocalDay(DateTime first, DateTime second) {
  final a = first.toLocal();
  final b = second.toLocal();
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

/// What the active diver's profile says about their build beyond weight and
/// height: sex, and age today from the birth year.
typedef DiverBodyProfile = ({DiverSex? sex, int? ageYears});

final diverBodyProfileProvider = FutureProvider<DiverBodyProfile>((ref) async {
  final diver = await ref.watch(currentDiverProvider.future);
  return (
    sex: diver?.sex,
    ageYears: BodyComposition.ageYears(
      birthYear: diver?.birthYear,
      at: DateTime.now(),
    ),
  );
});
