part of 'species_pack_manifest.dart';

/// A format 1 manifest's one detector block: the fish detector, its boxes
/// never merged, its crop padding the shared one.
(List<DetectorConfig>, BoxesConfig) _formatOneDetector(
  Map<String, Object?> detector,
) {
  final maxBoxes = _positiveInt(detector, 'maxBoxes');
  return (
    List.unmodifiable([
      DetectorConfig(
        id: _detectorId(detector),
        format: DetectorFormat.rfdetr,
        file: 'detector',
        inputSize: _positiveInt(detector, 'inputSize'),
        mean: _triple(detector, 'mean'),
        std: _triple(detector, 'std'),
        scoreThreshold: _double(detector, 'scoreThreshold'),
        maxBoxes: maxBoxes,
      ),
    ]),
    BoxesConfig(
      mergeIoU: 0.5,
      maxBoxes: maxBoxes,
      cropPadding: _double(detector, 'cropPadding'),
    ),
  );
}
