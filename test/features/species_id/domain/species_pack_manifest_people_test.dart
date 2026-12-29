import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';

import 'manifest_fixture.dart';

void main() {
  SpeciesPackManifest withBlock(
    Object? block, {
    List<String> engines = const ['coreml'],
  }) => SpeciesPackManifest.parse(
    manifestV2Json((m) => addPeopleDetector(m, block: block, engines: engines)),
  );

  Map<String, Object?> blockWith(Map<String, Object?> changes) => {
    ...peopleDetectorBlock(),
    ...changes,
  };

  Map<String, Object?> blockWithout(String key) =>
      peopleDetectorBlock()..remove(key);

  group('the people detector block (issue #5887)', () {
    test('reads a people detector block', () {
      final m = withBlock(peopleDetectorBlock());

      final people = m.peopleDetector!;
      expect(people.id, 'rfdetr-nano-coco-person-384');
      expect(people.detector.format, DetectorFormat.rfdetr);
      expect(people.detector.file, 'detector-people');
      expect(people.detector.inputSize, 384);
      expect(people.detector.mean, [0.485, 0.456, 0.406]);
      expect(people.detector.scoreThreshold, 0.5);
      expect(people.detector.maxBoxes, 12);
      expect(people.classIndex, 1);
      expect(people.suppressIoU, 0.7);
      expect(m.peopleDetectorProblem, isNull);
    });

    test('a pack without the block has none', () {
      final m = SpeciesPackManifest.parse(manifestV2Json());

      expect(m.peopleDetector, isNull);
      expect(m.peopleDetectorProblem, isNull);
    });

    test('the block never changes detectorSetId', () {
      final without = SpeciesPackManifest.parse(manifestV2Json());
      final withIt = withBlock(peopleDetectorBlock());

      expect(withIt.detectorSetId, without.detectorSetId);
    });

    test('a format 1 pack reads the block too', () {
      final m = SpeciesPackManifest.parse(
        manifestJson((m) => addPeopleDetector(m)),
      );

      expect(m.peopleDetector?.classIndex, 1);
      expect(m.detectorSetId, 'cfd-rfdetr-nano-640-20260706');
    });

    group('a block this build cannot read leaves the pack usable', () {
      final without = SpeciesPackManifest.parse(manifestV2Json());
      final cases = <String, Object?>{
        'null': null,
        'text': 'person',
        'a list': [peopleDetectorBlock()],
        'the yolo format': blockWith({'format': 'yolo'}),
        'an unknown format': blockWith({'format': 'detr-2030'}),
        'no class index': blockWithout('classIndex'),
        'a negative class index': blockWith({'classIndex': -1}),
        'a fractional class index': blockWith({'classIndex': 1.5}),
        'a suppressIoU of 0': blockWith({'suppressIoU': 0}),
        'a suppressIoU over 1': blockWith({'suppressIoU': 1.2}),
        'no suppressIoU': blockWithout('suppressIoU'),
        'no input size': blockWithout('inputSize'),
        'an input size over 2048': blockWith({'inputSize': 2049}),
        'an input size that overflows a buffer': blockWith({
          'inputSize': 1 << 40,
        }),
        'a file colliding with a detector': blockWith({'file': 'Detector'}),
        'a file colliding with the classifier': blockWith({
          'file': 'CLASSIFIER',
        }),
        'an unsafe file': blockWith({'file': '../x'}),
        'an id with a plus sign': blockWith({'id': 'a+b'}),
      };
      for (final MapEntry(key: name, value: block) in cases.entries) {
        test(name, () {
          // A null block is present but empty, which the pack must survive
          // as it survives any other unreadable block.
          final m = SpeciesPackManifest.parse(
            manifestV2Json((m) {
              addPeopleDetector(m, block: block);
              if (block == null) m['peopleDetector'] = null;
            }),
          );

          expect(m.peopleDetector, isNull);
          expect(m.peopleDetectorProblem, isNotEmpty);
          expect(m.detectors, without.detectors);
          expect(m.classifier, without.classifier);
          expect(m.naming, without.naming);
          expect(m.files, hasLength(without.files.length + 1));
        });
      }
    });

    test('an input size of 2048 reads', () {
      final m = withBlock(blockWith({'inputSize': 2048}));

      expect(m.peopleDetector!.detector.inputSize, 2048);
      expect(m.peopleDetectorProblem, isNull);
    });

    test(
      'peopleDetectorFor gives the block only where its model is listed',
      () {
        final m = withBlock(peopleDetectorBlock());

        expect(m.peopleDetectorFor('coreml'), m.peopleDetector);
        expect(m.peopleDetectorFor('onnx'), isNull);
        expect(
          SpeciesPackManifest.parse(
            manifestV2Json(),
          ).peopleDetectorFor('coreml'),
          isNull,
        );
      },
    );

    test('supportsEngine does not need the people model', () {
      final m = withBlock(peopleDetectorBlock(), engines: const []);

      expect(m.supportsEngine('coreml'), isTrue);
      expect(m.peopleDetectorFor('coreml'), isNull);
    });

    test('copyWith keeps the people detector', () {
      final m = withBlock(peopleDetectorBlock());

      expect(
        m.copyWith(packVersion: '2027.1.1').peopleDetector,
        m.peopleDetector,
      );
      expect(m.copyWith(), m);
    });

    test('PeopleDetectorConfig.copyWith changes only what it is given', () {
      final people = withBlock(peopleDetectorBlock()).peopleDetector!;

      final changed = people.copyWith(classIndex: 3, suppressIoU: 0.5);
      expect(changed.classIndex, 3);
      expect(changed.suppressIoU, 0.5);
      expect(changed.detector, people.detector);
      expect(people.copyWith(), people);
      expect(changed, isNot(people));
    });

    test('a manifest with the block differs from one without', () {
      expect(
        withBlock(peopleDetectorBlock()),
        isNot(SpeciesPackManifest.parse(manifestV2Json())),
      );
    });
  });
}
