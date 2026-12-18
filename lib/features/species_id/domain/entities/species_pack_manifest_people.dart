part of 'species_pack_manifest.dart';

/// The manifest key of the optional people detector block (issue #5887).
const String _peopleDetectorKey = 'peopleDetector';

/// The people detector as a device running an engine can use it.
extension SpeciesPackManifestPeople on SpeciesPackManifest {
  /// [SpeciesPackManifest.peopleDetector] when [engine]'s model of it is
  /// among the pack's files, else null.
  PeopleDetectorConfig? peopleDetectorFor(String engine) {
    final people = peopleDetector;
    if (people == null) return null;
    final model = SpeciesPackManifest.modelFile(people.detector.file, engine);
    return fileNamed(model, engine) == null ? null : people;
  }
}

/// A pack's people detector (issue #5887): a detector of many classes, of
/// which only [classIndex]'s boxes are wanted, with overlapping boxes
/// suppressed at [suppressIoU]. It is not one of the pack's animal
/// detectors: its boxes are never merged with theirs, cropped or named,
/// and its id is not part of [SpeciesPackManifest.detectorSetId].
class PeopleDetectorConfig extends Equatable {
  const PeopleDetectorConfig({
    required this.detector,
    required this.classIndex,
    required this.suppressIoU,
  });

  /// The largest square input a people model may take. Its input is drawn
  /// and turned into a tensor of this side squared, so a larger one is an
  /// unreadable block rather than a buffer too big to allocate (or, in
  /// Swift, one whose size overflows).
  static const maxInputSize = 2048;

  /// The model and how it is run, as an animal detector's.
  final DetectorConfig detector;

  /// The index of the class kept among the model's class scores.
  final int classIndex;

  /// A box overlapping a better kept one this much or more is dropped.
  final double suppressIoU;

  /// Changes whenever the model or any setting of how it runs changes.
  String get id => detector.id;

  PeopleDetectorConfig copyWith({
    DetectorConfig? detector,
    int? classIndex,
    double? suppressIoU,
  }) => PeopleDetectorConfig(
    detector: detector ?? this.detector,
    classIndex: classIndex ?? this.classIndex,
    suppressIoU: suppressIoU ?? this.suppressIoU,
  );

  @override
  List<Object?> get props => [detector, classIndex, suppressIoU];
}

/// The manifest's people detector block, or why it could not be read.
///
/// `(null, null)` when the manifest has none. A block this build cannot
/// read never fails the pack: it gives `(null, <the reason>)`, so a later
/// pack may change the block without stranding this build's marine life
/// identification.
(PeopleDetectorConfig?, String?) _peopleDetector(
  Map<String, Object?> root,
  List<DetectorConfig> detectors,
) {
  if (!root.containsKey(_peopleDetectorKey)) {
    return (null, null);
  }
  try {
    final map = _map(root[_peopleDetectorKey], 'block');
    final detector = _detector(map);
    // The animal reading takes the best of every class; only RF-DETR's
    // one-class reading exists for people.
    if (detector.format != DetectorFormat.rfdetr) {
      _bad('format ${detector.format.name} cannot read one class');
    }
    if (detector.inputSize > PeopleDetectorConfig.maxInputSize) {
      _bad('inputSize is above ${PeopleDetectorConfig.maxInputSize}');
    }
    final file = detector.file.toLowerCase();
    if (detectors.any((d) => d.file.toLowerCase() == file)) {
      _bad('file ${detector.file} is an animal detector\'s');
    }
    final classIndex = _int(map, 'classIndex');
    if (classIndex < 0) _bad('classIndex is negative');
    final suppressIoU = _double(map, 'suppressIoU');
    if (suppressIoU <= 0 || suppressIoU > 1) {
      _bad('suppressIoU is not above 0 and at most 1');
    }
    return (
      PeopleDetectorConfig(
        detector: detector,
        classIndex: classIndex,
        suppressIoU: suppressIoU,
      ),
      null,
    );
  } on PackManifestException catch (e) {
    return (null, e.detail ?? e.reason.name);
  }
}
