import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/box_limit.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';

import 'manifest_fixture.dart';

VisionModels _models() => VisionModels.fromManifest(
  SpeciesPackManifest.parse(manifestV2Json()),
  detectorPaths: const ['/d', '/m'],
  classifierPath: '/c',
);

void main() {
  group('withBoxLimit', () {
    test('no limit keeps the pack\'s own, for the merge and each detector', () {
      final models = _models();

      expect(models.withBoxLimit(null), same(models));
      expect(models.maxBoxes, 8);
      expect(models.detectors.map((d) => d.maxBoxes), [8, 8]);
    });

    test('a limit replaces the merge\'s and every detector\'s', () {
      final models = _models().withBoxLimit(24);

      expect(models.maxBoxes, 24);
      expect(models.detectors.map((d) => d.maxBoxes), [24, 24]);
      expect(models.toChannel()['maxBoxes'], 24);
      final detectors = models.toChannel()['detectors']! as List;
      expect([for (final d in detectors) (d as Map)['maxBoxes']], [24, 24]);
    });

    test('a lower limit than the pack\'s is kept too', () {
      final models = _models().withBoxLimit(4);

      expect(models.maxBoxes, 4);
      expect(models.detectors.map((d) => d.maxBoxes), [4, 4]);
    });

    test('everything else is the pack\'s', () {
      final before = _models();
      final after = before.withBoxLimit(16);

      expect(
        after.copyWith(maxBoxes: before.maxBoxes, detectors: before.detectors),
        before,
      );
      expect(after.detectors.map((d) => d.path), ['/d', '/m']);
    });
  });

  group('boxLimitFromStored', () {
    test('unset reads as the pack\'s own', () {
      expect(boxLimitFromStored(null), isNull);
    });

    test('a limit in range is kept, even one not offered now', () {
      expect(boxLimitFromStored(16), 16);
      expect(boxLimitFromStored(10), 10);
      expect(boxLimitFromStored(1), 1);
      expect(boxLimitFromStored(maxBoxLimit), maxBoxLimit);
    });

    test('a limit out of range reads as the pack\'s own', () {
      expect(boxLimitFromStored(0), isNull);
      expect(boxLimitFromStored(-3), isNull);
      expect(boxLimitFromStored(maxBoxLimit + 1), isNull);
    });
  });

  group('offeredBoxLimits', () {
    test('every choice but the pack\'s own, which is the default', () {
      expect(offeredBoxLimits(packLimit: 8, chosen: null), [4, 12, 16, 24, 32]);
    });

    test('a pack limit that is not a choice leaves every choice', () {
      expect(offeredBoxLimits(packLimit: 10, chosen: null), boxLimitChoices);
    });

    test('a stored limit that is no longer a choice is still offered, in '
        'order', () {
      expect(offeredBoxLimits(packLimit: 8, chosen: 10), [
        4,
        10,
        12,
        16,
        24,
        32,
      ]);
    });

    test('a stored limit equal to the pack\'s is still offered', () {
      expect(offeredBoxLimits(packLimit: 8, chosen: 8), [4, 8, 12, 16, 24, 32]);
    });
  });
}
