import 'dart:typed_data';

import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';
import 'package:submersion/features/species_id/domain/entities/vision_memory.dart';

/// Runs a detector and an embedding model over an image, on the device.
/// It knows nothing about species: naming is done in Dart, the same on
/// every engine.
abstract class VisionEngine {
  /// The engine name a model pack's files are labelled with.
  static const String coreMlEngine = 'coreml';

  /// ONNX Runtime's, on Android, Windows and Linux.
  static const String onnxEngine = 'onnx';

  /// [coreMlEngine] on iPhone, iPad and Mac, [onnxEngine] on Android,
  /// Windows and Linux; null where there is no engine.
  String? get engineName;

  Future<VisionAvailability> availability();

  /// Loads the two models. Safe to call again: a no-op when the same files
  /// are already loaded.
  Future<void> load(VisionModels models);

  /// Detects, crops and embeds. Exactly one of [path] and [bytes] is set.
  Future<VisionAnalysis> analyze({String? path, Uint8List? bytes});

  /// Runs only the loaded people detector over a photo (issue #5887): the
  /// diver check of a photo already scanned for animals. Exactly one of
  /// [path] and [bytes] is set. Read as [analyze] reads its people. Throws
  /// `not_loaded` with no models loaded; with no people detector loaded its
  /// people are null.
  Future<PeopleAnalysis> detectPeople({String? path, Uint8List? bytes});

  /// Runs the detector over the video at [path] from [startMs] to [endMs],
  /// one frame every [sampleIntervalMs] (issue #4675). Boxes are
  /// normalised against the video as the player displays it.
  ///
  /// [onFrame] is told each frame's time as its detection is done, so a
  /// slow device shows the chunk moving (issue #5141); an engine whose
  /// native pass replies once for the whole chunk tells it nothing.
  ///
  /// [animals] false runs no animal detector: each frame's boxes are
  /// empty. [people] runs the people detector on the same frame (issue
  /// #5887): each frame carries its people, null where the detector did
  /// not run, with the reason in [VideoDetections.peopleFailure].
  Future<VideoDetections> detectVideo({
    required String path,
    required int startMs,
    required int endMs,
    required int sampleIntervalMs,
    bool animals = true,
    bool people = false,
    void Function(int ms)? onFrame,
  });

  /// Crops and embeds each of [moments] of the video at [path], in order.
  /// An entry is null where that frame could not be read or the crop was
  /// too small.
  Future<List<VisionMomentCrop?>> embedMoments({
    required String path,
    required List<VisionMoment> moments,
  });

  /// Frees the models' memory.
  Future<void> unload();

  /// The app's memory now, for the debug log. Fields the platform does not
  /// report are null.
  Future<VisionMemory> memory();

  /// Marks [directory] as not to be included in device backups.
  Future<void> excludeFromBackup(String directory);
}

/// An engine that can fetch a hardware engine for this device's GPU or NPU
/// (Windows ML on Windows), as part of the pack's download and never at
/// another time, so the confirmation can say so.
abstract interface class HardwareEngineSource {
  /// Whether the pack's download would also fetch an engine.
  Future<bool> offersEngineToFetch();

  /// Fetches it; true when one became ready. Never fails the download: the
  /// models still run on DirectML or the processor without it.
  Future<bool> fetchEngine();
}

/// An engine that can make a run's next photo ready while it analyses
/// another (issue #6264): decoded and resized, up to where the models start.
abstract interface class PhotoAheadEngine {
  /// Starts on a photo and returns the ticket to ask for it with. Exactly
  /// one of [path] and [bytes] is set. Best effort, so it never throws: only
  /// the last photo started waits, and only for a while.
  int prepareAhead({String? path, Uint8List? bytes});

  /// [VisionEngine.analyze] of the photo [ticket] was given for, which is
  /// passed again: it is read from here when it is not ready after all.
  Future<VisionAnalysis> analyzeAhead(
    int ticket, {
    String? path,
    Uint8List? bytes,
  });
}

/// A failure the native engine reported.
class VisionEngineException implements Exception {
  const VisionEngineException(this.code, [this.message]);

  /// The models are not in memory: never loaded, or freed by the system.
  static const String notLoaded = 'not_loaded';

  /// An iOS app may not use the GPU from the background: a video scan
  /// stops there and carries on the next time the video is opened.
  static const String notForeground = 'not_foreground';

  /// The device is too hot to keep scanning a video.
  static const String tooHot = 'too_hot';

  /// The photo or video cannot be decoded here: a format this device does
  /// not know, or a damaged file.
  static const String decodeFailed = 'decode_failed';

  /// [notLoaded], [decodeFailed], `inference_failed`, or another native
  /// code.
  final String code;
  final String? message;

  @override
  String toString() =>
      'VisionEngineException($code${message == null ? '' : ': $message'})';
}
