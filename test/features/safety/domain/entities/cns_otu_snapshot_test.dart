import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/features/safety/domain/entities/cns_otu_snapshot.dart';

void main() {
  final snapshot = CnsOtuSnapshot(
    lastDiveId: 'dive-1',
    lastDiveEnd: DateTime.utc(2026, 3, 7, 20),
    exposure: const O2Exposure(otu: 25),
    otuRun: const OtuRun(otu: 1122, days: 7, dayOtu: 152),
    otuRunLastDay: DateTime.utc(2026, 3, 7),
    computedAt: DateTime.utc(2026, 3, 7, 21),
  );

  group('CnsOtuSnapshot.copyWith (#5215)', () {
    test('replaces the run and its last day', () {
      final copy = snapshot.copyWith(
        otuRun: const OtuRun.singleDay(40),
        otuRunLastDay: DateTime.utc(2026, 3, 9),
      );

      expect(copy.otuRun, const OtuRun.singleDay(40));
      expect(copy.otuRunLastDay, DateTime.utc(2026, 3, 9));
      expect(copy.lastDiveId, 'dive-1');
    });

    test('keeps the run when not given one', () {
      final copy = snapshot.copyWith(lastDiveId: 'dive-2');

      expect(copy.otuRun, snapshot.otuRun);
      expect(copy.otuRunLastDay, snapshot.otuRunLastDay);
    });

    test('clearOtuRun drops the run and its last day', () {
      final copy = snapshot.copyWith(clearOtuRun: true);

      expect(copy.otuRun, isNull);
      expect(copy.otuRunLastDay, isNull);
      expect(copy.exposure, snapshot.exposure);
    });
  });
}
