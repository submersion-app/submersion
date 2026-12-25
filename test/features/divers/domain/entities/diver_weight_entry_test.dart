import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';

void main() {
  final at = DateTime(2026, 6, 1);
  final entry = DiverWeightEntry(
    id: 'w1',
    diverId: 'd1',
    measuredAt: at,
    weightKg: 80,
    heightCm: 180,
    bodyFatPercent: 22,
    createdAt: at,
    updatedAt: at,
  );

  // Body fat is optional and a diver can take it back off an entry
  // (issue #4525), so copyWith tells "leave it" from "clear it".
  test('copyWith keeps the body fat when it is not named', () {
    expect(entry.copyWith(weightKg: 81).bodyFatPercent, 22);
  });

  test('copyWith clears the body fat when given null', () {
    expect(entry.copyWith(bodyFatPercent: null).bodyFatPercent, isNull);
  });

  test('copyWith sets a new body fat, whole numbers included', () {
    expect(entry.copyWith(bodyFatPercent: 18.5).bodyFatPercent, 18.5);
    expect(entry.copyWith(bodyFatPercent: 21).bodyFatPercent, 21.0);
  });

  test('copyWith preserves and clears imported provenance', () {
    final imported = DiverWeightEntry(
      id: 'w2',
      diverId: 'd1',
      measuredAt: at,
      weightKg: 80,
      leanBodyMassKg: 62,
      sourceKind: 'appleHealth',
      sourceId: 'sample-1',
      sourceName: 'Scale',
      sourceDeviceId: 'watch-1',
      sourceUnit: 'kg',
      sourceMeasuredAt: at,
      createdAt: at,
      updatedAt: at,
    );

    expect(imported.copyWith(), imported);
    expect(imported.copyWith(leanBodyMassKg: 61.5).leanBodyMassKg, 61.5);
    final cleared = imported.copyWith(
      leanBodyMassKg: null,
      sourceKind: null,
      sourceId: null,
      sourceName: null,
      sourceDeviceId: null,
      sourceUnit: null,
      sourceMeasuredAt: null,
    );
    expect(cleared.leanBodyMassKg, isNull);
    expect(cleared.sourceKind, isNull);
    expect(cleared.sourceId, isNull);
    expect(cleared.sourceName, isNull);
    expect(cleared.sourceDeviceId, isNull);
    expect(cleared.sourceUnit, isNull);
    expect(cleared.sourceMeasuredAt, isNull);
  });
}
