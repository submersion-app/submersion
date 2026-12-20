import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';

import 'manifest_fixture.dart';

final _withBlock = SpeciesPackManifest.parse(
  manifestV2Json((m) => addPeopleDetector(m)),
);

VisionModels _models({String? people = '/people'}) => VisionModels.fromManifest(
  _withBlock,
  detectorPaths: const ['/d', '/m'],
  classifierPath: '/c',
  peopleDetectorPath: people,
);

const _box = DetectedBox(
  box: IdentificationBox(x: 0.1, y: 0.2, width: 0.3, height: 0.4),
  score: 0.9,
);

void main() {
  group('the people detector in the models (issue #5887)', () {
    test('fromManifest sets it from the block and the path', () {
      final people = _models().peopleDetector!;

      expect(people.detector.path, '/people');
      expect(people.detector.inputSize, 384);
      expect(people.detector.maxBoxes, 12);
      expect(people.classIndex, 1);
      expect(people.suppressIoU, 0.7);
    });

    test('fromManifest without a path has none', () {
      expect(_models(people: null).peopleDetector, isNull);
    });

    test('a path without a block has none', () {
      final models = VisionModels.fromManifest(
        SpeciesPackManifest.parse(manifestV2Json()),
        detectorPaths: const ['/d', '/m'],
        classifierPath: '/c',
        peopleDetectorPath: '/people',
      );

      expect(models.peopleDetector, isNull);
    });

    test('toChannel sends it with its class and suppression', () {
      final sent = _models().toChannel()['peopleDetector']! as Map;

      expect(sent['path'], '/people');
      expect(sent['format'], 'rfdetr');
      expect(sent['inputSize'], 384);
      expect(sent['maxBoxes'], 12);
      expect(sent['classIndex'], 1);
      expect(sent['suppressIoU'], 0.7);
    });

    test('toChannel without one sends no peopleDetector key', () {
      expect(
        _models(people: null).toChannel().containsKey('peopleDetector'),
        isFalse,
      );
    });

    test('the box limit leaves the people detector alone', () {
      final limited = _models().withBoxLimit(1);

      expect(limited.detectors.every((d) => d.maxBoxes == 1), isTrue);
      expect(limited.peopleDetector!.detector.maxBoxes, 12);
    });

    test('models differing only in the people detector are not equal', () {
      final models = _models();
      final changed = models.withPeopleDetector(
        models.peopleDetector!.copyWith(suppressIoU: 0.5),
      );

      expect(changed, isNot(models));
      expect(changed.peopleDetector!.suppressIoU, 0.5);
      expect(models.withPeopleDetector(null), _models(people: null));
    });

    test('copyWith keeps the people detector', () {
      final models = _models();

      expect(
        models.copyWith(maxBoxes: 3).peopleDetector,
        models.peopleDetector,
      );
    });
  });

  group('people in the results (issue #5887)', () {
    test('a photo did not look for people unless told', () {
      const analysis = VisionAnalysis(
        imageWidth: 10,
        imageHeight: 10,
        detections: [],
      );

      expect(analysis.people, isNull);
      expect(analysis.peopleFailure, isNull);
      expect(analysis.withPeople(const []), isNot(analysis));
      expect(analysis.withPeople(const [_box]).people, [_box]);
      expect(analysis.withPeople(const [_box]).withPeople(null).people, isNull);
    });

    test('a photo keeps its people through copyWith', () {
      const analysis = VisionAnalysis(
        imageWidth: 10,
        imageHeight: 10,
        detections: [],
        people: [_box],
        peopleFailure: null,
      );

      expect(analysis.copyWith(imageWidth: 20).people, [_box]);
    });

    test('a failure is part of a photo result', () {
      const failed = VisionAnalysis(
        imageWidth: 10,
        imageHeight: 10,
        detections: [],
        peopleFailure: 'will not open',
      );

      expect(failed.peopleFailure, 'will not open');
      expect(
        failed,
        isNot(
          const VisionAnalysis(imageWidth: 10, imageHeight: 10, detections: []),
        ),
      );
    });

    test('a frame did not look for people unless told', () {
      const frame = FrameDetections(ms: 250, boxes: []);

      expect(frame.people, isNull);
      expect(frame.withPeople(const []), isNot(frame));
      expect(frame.withPeople(const [_box]).copyWith(ms: 500).people, [_box]);
      expect(frame.withPeople(const [_box]).withPeople(null), frame);
    });

    test('a video pass carries why people were not looked for', () {
      const pass = VideoDetections(
        width: 10,
        height: 10,
        durationMs: 1000,
        frames: [],
      );

      expect(pass.peopleFailure, isNull);
      final failed = pass.copyWith(peopleFailure: 'failed');
      expect(failed.peopleFailure, 'failed');
      expect(failed, isNot(pass));
    });
  });
}
