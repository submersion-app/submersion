import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/data/engines/onnx/pipeline/onnx_pipeline.dart';
import 'package:submersion/features/species_id/data/engines/onnx/pipeline/pixels.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';

/// A model that counts its runs and answers with [answer].
class _Runner implements ModelRunner {
  _Runner(this.answer);

  final List<ModelOutput> Function() answer;
  final shapes = <List<int>>[];

  @override
  List<ModelOutput> run(Float32List input, List<int> shape) {
    shapes.add(shape);
    return answer();
  }
}

double _logit(double p) => math.log(p / (1 - p));

/// An RF-DETR model of [classes] classes that finds [boxes] (centre x,
/// centre y, width, height, probability), each scored at class [at] and
/// unlikely at every other.
_Runner _rfdetr(List<List<double>> boxes, {int classes = 1, int at = 0}) =>
    _Runner(
      () => [
        ModelOutput(
          [1, boxes.length, classes],
          Float32List.fromList([
            for (final b in boxes)
              for (var c = 0; c < classes; c++)
                c == at ? _logit(b[4]) : _logit(0.01),
          ]),
        ),
        ModelOutput([
          1,
          boxes.length,
          4,
        ], Float32List.fromList([for (final b in boxes) ...b.take(4)])),
      ],
    );

/// A people model of three classes, finding [boxes] as "person" (class 1).
_Runner _people(List<List<double>> boxes) => _rfdetr(boxes, classes: 3, at: 1);

_Runner _classifier() => _Runner(
  () => [
    ModelOutput([1, 3], Float32List.fromList([1, 2, 3])),
  ],
);

const _fish = VisionDetector(
  path: 'detector',
  format: DetectorFormat.rfdetr,
  inputSize: 8,
  mean: [0, 0, 0],
  std: [1, 1, 1],
  scoreThreshold: 0.3,
  maxBoxes: 8,
);

const _peopleDetector = VisionPeopleDetector(
  detector: VisionDetector(
    path: 'people',
    format: DetectorFormat.rfdetr,
    inputSize: 6,
    mean: [0, 0, 0],
    std: [1, 1, 1],
    scoreThreshold: 0.5,
    maxBoxes: 12,
  ),
  classIndex: 1,
  suppressIoU: 0.7,
);

VisionModels _models({VisionPeopleDetector? people = _peopleDetector}) =>
    VisionModels(
      detectors: const [_fish],
      classifierPath: 'classifier',
      mergeIoU: 0.5,
      maxBoxes: 8,
      cropPadding: 0.1,
      classifierInputSize: 4,
      classifierMean: const [0.5, 0.5, 0.5],
      classifierStd: const [0.25, 0.25, 0.25],
      embeddingSize: 3,
      cropThumbnailSize: 16,
      peopleDetector: people,
    );

final _image = RgbaImage(
  40,
  20,
  Uint8List.fromList([
    for (var i = 0; i < 40 * 20; i++) ...[10, 20, 30, 255],
  ]),
);

const _fishBoxes = [
  [0.5, 0.5, 0.5, 0.5, 0.9],
];
const _diverBoxes = [
  [0.3, 0.4, 0.2, 0.4, 0.8],
  [0.7, 0.5, 0.2, 0.4, 0.2],
];

OnnxPipeline _pipeline({ModelRunner? people, String? peopleFailure}) =>
    OnnxPipeline(
      models: _models(),
      detectors: [_rfdetr(_fishBoxes)],
      classifier: _classifier(),
      people: people,
      peopleFailure: peopleFailure,
    );

void main() {
  group('people in the ONNX pipeline (issue #5887)', () {
    test('people are returned beside the animals for a photo', () {
      final people = _people(_diverBoxes);
      final result = _pipeline(people: people).analyze(_image);

      expect(people.shapes.single, [1, 3, 6, 6]);
      final found = result.analysis.people!.single;
      expect(found.box.x, closeTo(0.2, 1e-6));
      expect(found.box.y, closeTo(0.2, 1e-6));
      expect(found.box.width, closeTo(0.2, 1e-6));
      expect(found.box.height, closeTo(0.4, 1e-6));
      expect(found.score, closeTo(0.8, 1e-6));
      expect(result.people!.single.score, closeTo(0.8, 1e-6));
      expect(result.analysis.detections, hasLength(1));
      expect(result.peopleFailure, isNull);
    });

    test('a video frame runs no people detector unless asked', () {
      final people = _people(_diverBoxes);
      final frame = _pipeline(people: people).detectFrame(_image);

      expect(frame.boxes, hasLength(1));
      expect(frame.people, isNull);
      expect(people.shapes, isEmpty);
      expect(frame.peopleFailure, isNull);
    });

    test('detectFrame with people returns the people detector\'s boxes', () {
      final frame = _pipeline(
        people: _people(_diverBoxes),
      ).detectFrame(_image, people: true);
      final photo = _pipeline(
        people: _people(_diverBoxes),
      ).detectPeopleOnly(_image);

      expect(frame.boxes, hasLength(1));
      expect(frame.people, hasLength(1));
      final found = frame.people!.single;
      final same = photo.people!.single;
      expect(found.x, closeTo(same.box.x, 1e-6));
      expect(found.y, closeTo(same.box.y, 1e-6));
      expect(found.w, closeTo(same.box.width, 1e-6));
      expect(found.h, closeTo(same.box.height, 1e-6));
      expect(found.score, closeTo(same.score, 1e-6));
    });

    test('detectFrame without animals runs no animal detector', () {
      final people = _people(_diverBoxes);
      final pipeline = _pipeline(people: people);

      final frame = pipeline.detectFrame(_image, animals: false, people: true);

      expect(frame.boxes, isEmpty);
      expect(frame.people, hasLength(1));
    });

    test('the animal result is identical with and without a people runner', () {
      final withPeople = _pipeline(
        people: _people(_diverBoxes),
      ).analyze(_image);
      final without = OnnxPipeline(
        models: _models(people: null),
        detectors: [_rfdetr(_fishBoxes)],
        classifier: _classifier(),
      ).analyze(_image);

      expect(withPeople.analysis.detections, without.analysis.detections);
      expect(withPeople.detectorBoxes, without.detectorBoxes);
      expect(withPeople.mergedBoxes, without.mergedBoxes);
    });

    test('no people detector gives null, not empty', () {
      final pipeline = OnnxPipeline(
        models: _models(people: null),
        detectors: [_rfdetr(_fishBoxes)],
        classifier: _classifier(),
      );

      expect(pipeline.analyze(_image).analysis.people, isNull);
      expect(pipeline.detectFrame(_image).people, isNull);
    });

    test('a people runner that finds nobody gives an empty list', () {
      final result = _pipeline(people: _people(const [])).analyze(_image);

      expect(result.analysis.people, isEmpty);
    });

    test('a people runner that throws leaves the animals intact', () {
      final broken = _Runner(() => throw StateError('the model broke'));
      final result = _pipeline(people: broken).analyze(_image);

      expect(result.analysis.people, isNull);
      expect(result.analysis.peopleFailure, contains('the model broke'));
      expect(result.analysis.detections, hasLength(1));
    });

    test('a people input that cannot be drawn leaves the animals intact', () {
      // A side whose RGBA buffer size wraps to a negative 64-bit length.
      final huge = _peopleDetector.copyWith(
        detector: _peopleDetector.detector.copyWith(inputSize: 2630119585),
      );
      final people = _people(_diverBoxes);
      final pipeline = OnnxPipeline(
        models: _models(people: huge),
        detectors: [_rfdetr(_fishBoxes)],
        classifier: _classifier(),
        people: people,
      );

      final result = pipeline.analyze(_image);
      final frame = pipeline.detectFrame(_image);

      expect(result.analysis.detections, hasLength(1));
      expect(result.analysis.people, isNull);
      expect(result.analysis.peopleFailure, isNotEmpty);
      expect(frame.boxes, hasLength(1));
      expect(frame.people, isNull);
      expect(people.shapes, isEmpty);
    });

    test('a failed people runner is not run again', () {
      final broken = _Runner(() => throw StateError('the model broke'));
      final pipeline = _pipeline(people: broken);

      pipeline.analyze(_image);
      final second = pipeline.analyze(_image);
      final frame = pipeline.detectFrame(_image);

      expect(broken.shapes, hasLength(1));
      expect(second.analysis.people, isNull);
      expect(second.analysis.peopleFailure, contains('the model broke'));
      expect(frame.people, isNull);
      expect(pipeline.peopleFailure, contains('the model broke'));
    });

    test('a people runner that could not be opened is never run', () {
      final result = _pipeline(peopleFailure: 'will not open').analyze(_image);

      expect(result.analysis.people, isNull);
      expect(result.analysis.peopleFailure, 'will not open');
    });

    test('a classIndex outside the model\'s classes is a failure', () {
      final twoClassesShort = _rfdetr(_diverBoxes);
      final result = _pipeline(people: twoClassesShort).analyze(_image);

      expect(result.analysis.people, isNull);
      expect(result.analysis.peopleFailure, isNotEmpty);
      expect(result.analysis.detections, hasLength(1));
    });

    test('detectPeopleOnly gives the people analyze gives', () {
      final people = _pipeline(
        people: _people(_diverBoxes),
      ).detectPeopleOnly(_image);
      final analysed = _pipeline(people: _people(_diverBoxes)).analyze(_image);

      expect(people.people, analysed.analysis.people);
      expect(people.imageWidth, 40);
      expect(people.imageHeight, 20);
      expect(people.peopleFailure, isNull);
    });

    test('detectPeopleOnly runs no animal model', () {
      final fish = _rfdetr(_fishBoxes);
      final classifier = _classifier();
      OnnxPipeline(
        models: _models(),
        detectors: [fish],
        classifier: classifier,
        people: _people(_diverBoxes),
      ).detectPeopleOnly(_image);

      expect(fish.shapes, isEmpty);
      expect(classifier.shapes, isEmpty);
    });

    test('detectPeopleOnly with no people detector gives null people', () {
      final result = OnnxPipeline(
        models: _models(people: null),
        detectors: [_rfdetr(_fishBoxes)],
        classifier: _classifier(),
      ).detectPeopleOnly(_image);

      expect(result.people, isNull);
    });

    test('detectPeopleOnly reports a failed people runner', () {
      final broken = _Runner(() => throw StateError('the model broke'));
      final result = _pipeline(people: broken).detectPeopleOnly(_image);

      expect(result.people, isNull);
      expect(result.peopleFailure, contains('the model broke'));
    });

    test('a model whose outputs are missing is a failure', () {
      final empty = _Runner(() => const []);
      final result = _pipeline(people: empty).analyze(_image);

      expect(result.analysis.people, isNull);
      expect(result.analysis.peopleFailure, isNotEmpty);
    });
  });
}
