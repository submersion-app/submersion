import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion_vision/onnx_runtime.dart';

import 'package:submersion/features/species_id/data/engines/onnx/onnx_worker_core.dart';
import 'package:submersion/features/species_id/data/engines/onnx/pipeline/onnx_pipeline.dart';
import 'package:submersion/features/species_id/data/engines/onnx/pipeline/pixels.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';

/// A fish detector, the classifier or a people model by its [path].
class _Model implements LoadedModel {
  _Model(this.path, this._device, {this.failRun = false});

  final String path;
  final OrtDevice _device;
  final bool failRun;
  bool closed = false;
  int runs = 0;

  @override
  String get device => '${_device.name}:$path';

  @override
  List<ModelOutput> run(Float32List input, List<int> shape) {
    runs++;
    if (failRun) throw const OrtException('the people model stopped');
    if (path.contains('classifier')) {
      return [
        ModelOutput([1, 3], Float32List.fromList([1, 2, 3])),
      ];
    }
    final likely = math.log(0.9 / 0.1);
    final unlikely = math.log(0.01 / 0.99);
    final people = path.contains('people');
    return [
      ModelOutput([1, 1, 4], Float32List.fromList([0.5, 0.5, 0.5, 0.5])),
      people
          ? ModelOutput([1, 1, 2], Float32List.fromList([unlikely, likely]))
          : ModelOutput([1, 1, 1], Float32List.fromList([likely])),
    ];
  }

  @override
  void close() => closed = true;
}

const _people = VisionPeopleDetector(
  detector: VisionDetector(
    path: 'people/model.onnx',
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

const _models = VisionModels(
  detectors: [
    VisionDetector(
      path: 'detector/model.onnx',
      format: DetectorFormat.rfdetr,
      inputSize: 8,
      mean: [0, 0, 0],
      std: [1, 1, 1],
      scoreThreshold: 0.3,
      maxBoxes: 8,
    ),
  ],
  classifierPath: 'classifier/model.onnx',
  mergeIoU: 0.5,
  maxBoxes: 8,
  cropPadding: 0.1,
  classifierInputSize: 4,
  classifierMean: [0.5, 0.5, 0.5],
  classifierStd: [0.25, 0.25, 0.25],
  embeddingSize: 3,
  cropThumbnailSize: 16,
  peopleDetector: _people,
);

void main() {
  final image = RgbaImage(40, 20, Uint8List(40 * 20 * 4));

  late List<_Model> opened;
  late bool refusePeople;
  late bool failPeopleRuns;

  OnnxWorkerCore core() => OnnxWorkerCore(
    devices: const [OrtDevice.directMl, OrtDevice.cpu],
    open: (path, device) {
      final people = path.contains('people');
      if (people && refusePeople) {
        throw OrtException('$device cannot open $path');
      }
      final model = _Model(path, device, failRun: people && failPeopleRuns);
      opened.add(model);
      return model;
    },
  );

  setUp(() {
    opened = [];
    refusePeople = false;
    failPeopleRuns = false;
  });

  group('the people model in the worker (issue #5887)', () {
    test('opens the people model after the detectors and the classifier', () {
      core().load(_models);

      expect(opened.map((m) => m.path), [
        'detector/model.onnx',
        'classifier/model.onnx',
        'people/model.onnx',
      ]);
    });

    test('the classifier is the classifier when a people model is open', () {
      final worker = core()..load(_models);

      expect(worker.deviceDescription, 'directMl:classifier/model.onnx');
      worker.cropAndEmbed(
        image,
        const IdentificationBox(x: 0.1, y: 0.1, width: 0.5, height: 0.5),
      );
      expect(opened[1].runs, 1);
      expect(opened[2].runs, 0);
    });

    test('a photo carries the people found; a video frame runs no people '
        'model', () {
      final worker = core()..load(_models);

      final result = worker.analyze(image);
      final frame = worker.detect(image);

      expect(result.analysis.people, hasLength(1));
      expect(result.analysis.detections, hasLength(1));
      expect(frame.boxes, hasLength(1));
      // No video tracker reads a frame's people yet (issue #5887).
      expect(frame.people, isNull);
      expect(opened.last.runs, 1);
    });

    test('detectPeople runs only the people model', () {
      final worker = core()..load(_models);

      final found = worker.detectPeople(image);

      expect(found.people, hasLength(1));
      expect(found.imageWidth, 40);
      expect([for (final m in opened) m.runs], [0, 0, 1]);
    });

    test('a people model that will not open leaves the animals running', () {
      refusePeople = true;
      final worker = core()..load(_models);

      final result = worker.analyze(image);

      expect(worker.device, OrtDevice.directMl);
      expect(result.analysis.detections, hasLength(1));
      expect(result.analysis.people, isNull);
      expect(result.analysis.peopleFailure, contains('cannot open'));
      expect(worker.peopleFailure, contains('cannot open'));
    });

    test('a people run that fails keeps the animals on their device', () {
      failPeopleRuns = true;
      final worker = core()..load(_models);

      final result = worker.analyze(image);

      expect(worker.device, OrtDevice.directMl);
      expect(result.analysis.detections, hasLength(1));
      expect(result.analysis.people, isNull);
      expect(opened, hasLength(3));
    });

    test('unload closes the people model', () {
      final worker = core()..load(_models);

      worker.unload();

      expect(opened.every((m) => m.closed), isTrue);
    });

    test('the same models after a people failure stay off', () {
      failPeopleRuns = true;
      final worker = core()..load(_models);
      worker.analyze(image);

      worker.load(_models);
      final again = worker.analyze(image);

      expect(again.analysis.people, isNull);
      expect(opened.where((m) => m.path.contains('people')), hasLength(1));
      expect(opened[2].runs, 1);
    });

    test('different models try again', () {
      failPeopleRuns = true;
      final worker = core()..load(_models);
      worker.analyze(image);
      failPeopleRuns = false;

      worker.load(_models.copyWith(maxBoxes: 4));
      final again = worker.analyze(image);

      expect(again.analysis.people, hasLength(1));
    });

    test('models without a people detector open none', () {
      final worker = core()..load(_models.withPeopleDetector(null));

      expect(opened, hasLength(2));
      expect(worker.detect(image).people, isNull);
    });
  });
}
