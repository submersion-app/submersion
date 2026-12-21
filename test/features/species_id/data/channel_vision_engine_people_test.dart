import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/data/engines/channel_vision_engine.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';

const _people = VisionPeopleDetector(
  detector: VisionDetector(
    path: '/packs/1/detector-people.mlmodelc',
    format: DetectorFormat.rfdetr,
    inputSize: 384,
    mean: [0.485, 0.456, 0.406],
    std: [0.229, 0.224, 0.225],
    scoreThreshold: 0.5,
    maxBoxes: 12,
  ),
  classIndex: 1,
  suppressIoU: 0.7,
);

const _models = VisionModels(
  detectors: [
    VisionDetector(
      path: '/packs/1/detector.mlpackage',
      format: DetectorFormat.rfdetr,
      inputSize: 640,
      mean: [0.485, 0.456, 0.406],
      std: [0.229, 0.224, 0.225],
      scoreThreshold: 0.3,
      maxBoxes: 8,
    ),
  ],
  classifierPath: '/packs/1/classifier.mlpackage',
  mergeIoU: 0.5,
  maxBoxes: 8,
  cropPadding: 0.1,
  classifierInputSize: 224,
  classifierMean: [0.48, 0.45, 0.4],
  classifierStd: [0.26, 0.26, 0.27],
  embeddingSize: 3,
  cropThumbnailSize: 320,
  peopleDetector: _people,
);

const _diver = {'x': 0.5, 'y': 0.1, 'width': 0.2, 'height': 0.6, 'score': 0.8};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('submersion_vision');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<String> logged;

  setUp(() {
    logged = [];
    final sub = LoggerService.logStream.listen((LogEntry entry) {
      if (entry.message.contains('people')) logged.add(entry.message);
    });
    addTearDown(sub.cancel);
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// Answers `analyze` with [photo] and `detectVideo` with [video].
  void answer({
    Map<String, Object?> photo = const {},
    Map<String, Object?> video = const {},
  }) => messenger.setMockMethodCallHandler(
    channel,
    (call) async => switch (call.method) {
      'analyze' => {
        'imageWidth': 4000,
        'imageHeight': 3000,
        'detections': const [],
        ...photo,
      },
      'detectVideo' => {
        'width': 1080,
        'height': 1920,
        'durationMs': 1000,
        'frames': const [],
        ...video,
      },
      _ => null,
    },
  );

  group('people over the channel (issue #5887)', () {
    test('load sends the people detector', () async {
      Map<Object?, Object?>? sent;
      messenger.setMockMethodCallHandler(channel, (call) async {
        sent = call.arguments as Map<Object?, Object?>;
        return null;
      });

      await ChannelVisionEngine(platform: TargetPlatform.macOS).load(_models);

      expect(sent!['peopleDetector'], {
        'path': '/packs/1/detector-people.mlmodelc',
        'format': 'rfdetr',
        'inputSize': 384,
        'mean': [0.485, 0.456, 0.406],
        'std': [0.229, 0.224, 0.225],
        'scoreThreshold': 0.5,
        'maxBoxes': 12,
        'classIndex': 1,
        'suppressIoU': 0.7,
      });
    });

    test('load without one sends no peopleDetector key', () async {
      Map<Object?, Object?>? sent;
      messenger.setMockMethodCallHandler(channel, (call) async {
        sent = call.arguments as Map<Object?, Object?>;
        return null;
      });

      await ChannelVisionEngine(
        platform: TargetPlatform.macOS,
      ).load(_models.withPeopleDetector(null));

      expect(sent!.containsKey('peopleDetector'), isFalse);
    });

    test('a photo\'s people are decoded', () async {
      answer(
        photo: {
          'people': [_diver],
        },
      );

      final result = await ChannelVisionEngine(
        platform: TargetPlatform.macOS,
      ).analyze(path: '/p.jpg');

      expect(
        result.people!.single.box,
        const IdentificationBox(x: 0.5, y: 0.1, width: 0.2, height: 0.6),
      );
      expect(result.people!.single.score, 0.8);
      expect(result.peopleFailure, isNull);
    });

    test(
      'an absent people key reads as null, an empty list as empty',
      () async {
        final engine = ChannelVisionEngine(platform: TargetPlatform.macOS);

        answer();
        expect((await engine.analyze(path: '/p.jpg')).people, isNull);
        answer(photo: {'people': const []});
        expect((await engine.analyze(path: '/p.jpg')).people, isEmpty);
      },
    );

    test('detectPeople decodes the people and the photo size', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'detectPeople');
        expect((call.arguments as Map)['path'], '/p.jpg');
        return {
          'imageWidth': 4000,
          'imageHeight': 3000,
          'people': [_diver],
        };
      });

      final result = await ChannelVisionEngine(
        platform: TargetPlatform.macOS,
      ).detectPeople(path: '/p.jpg');

      expect(result.imageWidth, 4000);
      expect(result.imageHeight, 3000);
      expect(
        result.people!.single.box,
        const IdentificationBox(x: 0.5, y: 0.1, width: 0.2, height: 0.6),
      );
      expect(result.peopleFailure, isNull);
    });

    test('detectPeople reads a failure as null people', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {
          'imageWidth': 10,
          'imageHeight': 10,
          'peopleFailure': 'the model broke',
        },
      );

      final result = await ChannelVisionEngine(
        platform: TargetPlatform.macOS,
      ).detectPeople(path: '/p.jpg');

      expect(result.people, isNull);
      expect(result.peopleFailure, 'the model broke');
    });

    test('a video frame\'s people are decoded', () async {
      answer(
        video: {
          'frames': [
            {
              'ms': 0,
              'boxes': const [],
              'people': [_diver],
            },
            {'ms': 250, 'boxes': const []},
          ],
        },
      );

      final result = await ChannelVisionEngine(platform: TargetPlatform.macOS)
          .detectVideo(
            path: '/v.mov',
            startMs: 0,
            endMs: 1000,
            sampleIntervalMs: 250,
          );

      expect(result.frames[0].people!.single.score, 0.8);
      expect(result.frames[1].people, isNull);
    });

    test('peopleFailure is decoded and logged once per load', () async {
      final engine = ChannelVisionEngine(platform: TargetPlatform.macOS);
      answer(
        photo: {'peopleFailure': 'the model will not load'},
        video: {'peopleFailure': 'the model will not load'},
      );
      await engine.load(_models);

      final photo = await engine.analyze(path: '/p.jpg');
      final video = await engine.detectVideo(
        path: '/v.mov',
        startMs: 0,
        endMs: 1000,
        sampleIntervalMs: 250,
      );
      await pumpEventQueue();

      expect(photo.peopleFailure, 'the model will not load');
      expect(photo.people, isNull);
      expect(video.peopleFailure, 'the model will not load');
      expect(logged, hasLength(1));

      await engine.load(_models.withPeopleDetector(null));
      await engine.analyze(path: '/p.jpg');
      await pumpEventQueue();
      expect(logged, hasLength(2));
    });
  });
}
