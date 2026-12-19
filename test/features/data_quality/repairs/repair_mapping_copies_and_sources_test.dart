import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/domain/repairs/quality_repair_action.dart';

QualityFinding f({
  required String detectorId,
  Map<String, Object?> params = const {},
  String? relatedDiveId,
  int detectorVersion = 1,
}) => QualityFinding(
  id: 'f1',
  diveId: 'd1',
  relatedDiveId: relatedDiveId,
  detectorId: detectorId,
  detectorVersion: detectorVersion,
  category: QualityCategory.profile,
  severity: QualitySeverity.warning,
  status: QualityStatus.open,
  params: params,
  createdAt: DateTime.utc(2026, 7, 17),
  updatedAt: DateTime.utc(2026, 7, 17),
);

/// Issues #5608 and #4574: the repairs a copied series and a far shorter
/// conflicting source offer.
void main() {
  // Issue #5608: a series copied onto two cylinders on different gases.
  group('copied series', () {
    Map<String, Object?> params({String? keep}) => {
      'tankIdA': 'a',
      'tankIdB': 'b',
      'sameTransmitter': false,
      'copiedSeries': true,
      'o2PercentA': 21.0,
      'hePercentA': 0.0,
      'o2PercentB': 100.0,
      'hePercentB': 0.0,
      'keepTankId': ?keep,
    };

    test('never offers to remove a cylinder or to exchange series', () {
      final actions = repairOptionsFor(
        f(detectorId: 'tank_assignment', params: params()),
      );
      expect(actions.whereType<RemoveDuplicateCylinderRepair>(), isEmpty);
      expect(actions.whereType<SwapPressureSeriesRepair>(), isEmpty);
      expect(actions.whereType<ReassignPressureSeriesRepair>(), isEmpty);
      expect(actions.last, isA<GoToDiveRepair>());
    });

    test('offers removing the copy from either cylinder when unknown', () {
      final removes = repairOptionsFor(
        f(detectorId: 'tank_assignment', params: params()),
      ).whereType<RemoveCopiedPressureSeriesRepair>().toList();
      expect(removes.map((r) => r.tankId), ['b', 'a']);
      expect(removes.map((r) => r.copyOfTankId), ['a', 'b']);
      expect(removes.first.o2Percent, 100.0);
      expect(removes.last.o2Percent, 21.0);
    });

    test('offers only the cylinder the series does not belong to', () {
      final removes = repairOptionsFor(
        f(
          detectorId: 'tank_assignment',
          params: params(keep: 'b'),
        ),
      ).whereType<RemoveCopiedPressureSeriesRepair>();
      expect(removes.single.tankId, 'a');
      expect(removes.single.diveId, 'd1');
    });
  });

  group('an implausibly short source', () {
    // Issue #4574: a source far shorter than the primary is the implausible
    // one, so making it primary must not be the card's main button.
    test('an implausibly short source leads with Remove, not Set primary', () {
      final actions = repairOptionsFor(
        f(
          detectorId: 'source_conflict',
          params: {
            'sourceId': 's1',
            'primarySeconds': 2880,
            'sourceSeconds': 480,
          },
        ),
      );
      expect(actions.first, isA<RemoveSourceRepair>());
      expect(actions.last, isA<SetPrimarySourceRepair>());
    });

    test('a source within half the primary duration keeps Set primary '
        'first', () {
      final actions = repairOptionsFor(
        f(
          detectorId: 'source_conflict',
          params: {
            'sourceId': 's1',
            'primarySeconds': 2880,
            'sourceSeconds': 1800,
          },
        ),
      );
      expect(actions.first, isA<SetPrimarySourceRepair>());
    });
  });
}
