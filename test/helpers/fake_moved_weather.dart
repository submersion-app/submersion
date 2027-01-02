import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';

/// A conditions service over [diveIds], dives that hold fetched weather and
/// all entered at [entry]. A test moves them by setting [entry] where the code
/// under test would, and reads from [refetched] what was fetched again, from
/// [filedUnder] the change log operation each of those was made part of, and
/// from [restored] what was put back. Every fetch leaves another wind.
class FakeMovedWeather extends Fake implements BulkConditionsService {
  FakeMovedWeather(this.diveIds, {required this.entry});

  final Set<String> diveIds;
  DateTime entry;

  final refetched = <Set<String>>[];
  final filedUnder = <String?>[];
  final restored = <Set<String>>[];

  @override
  Future<Map<String, DateTime>> fetchedTimes(Set<String> ids) async => {
    for (final id in ids.intersection(diveIds)) id: entry,
  };

  @override
  Future<int> countFetched(Set<String> ids) async =>
      ids.intersection(diveIds).length;

  @override
  Future<Map<String, StoredConditions>> storedConditions(
    Set<String> ids,
  ) async => {
    for (final id in ids.intersection(diveIds))
      id: (
        windSpeed: refetched.length.toDouble(),
        windDirection: null,
        cloudCover: null,
        precipitation: null,
        humidity: null,
        weatherCode: null,
        weatherConditions: null,
        airTemp: null,
        surfacePressure: null,
        weatherSource: null,
        weatherFetchedAt: null,
      ),
  };

  @override
  Future<void> restoreConditions({
    required Map<String, StoredConditions> before,
    required Map<String, StoredConditions> after,
  }) async => restored.add(before.keys.toSet());

  @override
  Future<BulkConditionsResult> refetch({
    required Set<String> diveIds,
    void Function(BulkConditionsProgress)? onProgress,
    bool Function()? isCancelled,
    String? operationId,
  }) async {
    refetched.add(diveIds);
    filedUnder.add(operationId);
    return BulkConditionsResult(
      filled: diveIds.length,
      unavailable: 0,
      unchanged: 0,
      total: diveIds.length,
      cancelled: false,
    );
  }
}
