import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/data/engines/onnx/device_memory.dart';
import 'package:submersion/features/species_id/data/engines/onnx/frame_reader.dart';
import 'package:submersion/features/species_id/data/engines/onnx/onnx_vision_engine.dart';
import 'package:submersion/features/species_id/data/engines/onnx/onnx_worker.dart';
import 'package:submersion/features/species_id/data/engines/onnx/pipeline/detector_reading.dart';
import 'package:submersion/features/species_id/data/engines/onnx/pipeline/onnx_pipeline.dart';
import 'package:submersion/features/species_id/data/engines/onnx/pipeline/pixels.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';
import 'package:submersion/features/species_id/domain/entities/vision_memory.dart';

/// A video of one second, a frame every 250 ms.
class _Frames implements FrameReader {
  @override
  Future<OpenedVideo> open(String path) async =>
      (handle: 1, width: 1080, height: 1920, durationMs: 1000);

  @override
  Future<VideoFrame?> next(
    int handle, {
    required int atOrAfterMs,
    required int maxSide,
  }) async {
    final ms = (atOrAfterMs / 250).ceil() * 250;
    return ms >= 1000 ? null : VideoFrame(ms, RgbaImage(2, 1, Uint8List(8)));
  }

  @override
  Future<RgbaImage?> frameAt(
    int handle,
    int ms, {
    required int maxSide,
  }) async => null;

  @override
  Future<void> close(int handle) async {}

  @override
  Future<DeviceState> deviceState() async =>
      (thermalSevere: false, lowMemory: false, availableBytes: 0);
}

const _fish = PipelineBox(0.1, 0.2, 0.3, 0.4, 0.9);
const _diver = PipelineBox(0.5, 0.1, 0.2, 0.6, 0.8);

/// A worker whose people detector fails from frame [failFrom] on (counted
/// from 0), and whose photos find one diver unless [photoFailure] is set.
class _Worker implements OnnxWorkerHandle {
  @override
  Future<PeopleAnalysis> detectPeople(RgbaImage image) =>
      throw UnimplementedError();

  int? failFrom;
  String? photoFailure;
  int _frames = 0;

  @override
  Future<String?> load(VisionModels models) async {
    _frames = 0;
    return 'cpu';
  }

  @override
  Future<PipelineResult> analyze(RgbaImage image) async => PipelineResult(
    analysis: VisionAnalysis(
      imageWidth: 2,
      imageHeight: 1,
      detections: const [],
      people: photoFailure == null
          ? const [
              DetectedBox(
                box: IdentificationBox(x: 0.5, y: 0.1, width: 0.2, height: 0.6),
                score: 0.8,
              ),
            ]
          : null,
      peopleFailure: photoFailure,
    ),
    detectorBoxes: const [[]],
    mergedBoxes: const [],
    detectMs: 0,
    embedMs: const [],
    peopleFailure: photoFailure,
  );

  @override
  Future<FrameBoxes> detect(
    RgbaImage frame, {
    bool animals = true,
    bool people = false,
  }) async {
    final failed = failFrom != null && _frames >= failFrom!;
    _frames++;
    return FrameBoxes(
      boxes: const [_fish],
      people: failed ? null : const [_diver],
      peopleFailure: failed ? 'the people model stopped' : null,
    );
  }

  @override
  Future<VisionMomentCrop?> cropAndEmbed(
    RgbaImage frame,
    IdentificationBox box,
  ) async => null;

  @override
  Future<void> unload() async {}

  @override
  Future<void> close() async {}
}

class _Memory implements DeviceMemory {
  @override
  Future<int?> totalBytes() async => 16 * 1024 * 1024 * 1024;

  @override
  Future<VisionMemory> reading() async => const VisionMemory(footprintBytes: 1);
}

const _models = VisionModels(
  detectors: [
    VisionDetector(
      path: 'detector/model.onnx',
      format: DetectorFormat.rfdetr,
      inputSize: 640,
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
  classifierInputSize: 224,
  classifierMean: [0.5, 0.5, 0.5],
  classifierStd: [0.25, 0.25, 0.25],
  embeddingSize: 768,
  cropThumbnailSize: 320,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Worker worker;
  late List<String> logged;

  Future<OnnxVisionEngine> engine() async {
    final e = OnnxVisionEngine(
      platform: TargetPlatform.android,
      worker: () async => worker,
      deviceMemory: _Memory(),
      frames: _Frames(),
      lifecycle: () => AppLifecycleState.resumed,
      decode: (bytes) async => RgbaImage(2, 1, Uint8List(8)),
    );
    addTearDown(() => WidgetsBinding.instance.removeObserver(e));
    await e.load(_models);
    return e;
  }

  setUp(() {
    worker = _Worker();
    logged = [];
    final sub = LoggerService.logStream.listen((LogEntry entry) {
      if (entry.message.contains('people')) logged.add(entry.message);
    });
    addTearDown(sub.cancel);
  });

  group('people from the ONNX engine (issue #5887)', () {
    test('a video\'s people reach each frame', () async {
      final result = await (await engine()).detectVideo(
        path: '/v.mp4',
        startMs: 0,
        endMs: 1000,
        sampleIntervalMs: 250,
      );

      expect(result.frames, hasLength(4));
      for (final frame in result.frames) {
        expect(frame.boxes.single.score, closeTo(0.9, 1e-9));
        expect(frame.people!.single.box.x, closeTo(0.5, 1e-9));
        expect(frame.people!.single.score, closeTo(0.8, 1e-9));
      }
      expect(result.peopleFailure, isNull);
    });

    test('a failure partway through a chunk', () async {
      worker.failFrom = 2;

      final result = await (await engine()).detectVideo(
        path: '/v.mp4',
        startMs: 0,
        endMs: 1000,
        sampleIntervalMs: 250,
      );

      expect(result.frames.map((f) => f.people?.length), [1, 1, null, null]);
      expect(result.frames.every((f) => f.boxes.length == 1), isTrue);
      expect(result.peopleFailure, 'the people model stopped');
    });

    test('the failure is logged once per load', () async {
      worker.failFrom = 0;
      final e = await engine();

      for (var i = 0; i < 2; i++) {
        await e.detectVideo(
          path: '/v.mp4',
          startMs: 0,
          endMs: 1000,
          sampleIntervalMs: 250,
        );
      }
      await pumpEventQueue();

      expect(logged, hasLength(1));
      expect(logged.single, contains('the people model stopped'));
    });

    test('a photo\'s failure is logged once per load', () async {
      worker.photoFailure = 'will not open';
      final e = await engine();

      final first = await e.analyze(bytes: Uint8List(1));
      await e.analyze(bytes: Uint8List(1));
      await pumpEventQueue();

      expect(first.people, isNull);
      expect(first.peopleFailure, 'will not open');
      expect(logged, hasLength(1));
    });
  });
}
