import 'package:equatable/equatable.dart';

import 'package:submersion/features/universal_import/data/models/import_enums.dart';

/// Result of format detection on an imported file.
///
/// Contains the detected format, probable source app, confidence score,
/// and any warnings encountered during detection.
class DetectionResult extends Equatable {
  /// Detected file format.
  final ImportFormat format;

  /// Probable source application, if identifiable.
  final SourceApp? sourceApp;

  /// Confidence score from 0.0 (no idea) to 1.0 (certain).
  ///
  /// Thresholds:
  /// - >= 0.85: auto-proceed with confirmation
  /// - < 0.85: show result with manual override option
  final double confidence;

  /// For CSV files: suggested column-to-field mappings detected from headers.
  final Map<String, String>? suggestedMapping;

  /// Warnings encountered during detection (e.g., truncated file).
  final List<String> warnings;

  /// Raw CSV headers, if the file was detected as CSV.
  final List<String>? csvHeaders;

  const DetectionResult({
    required this.format,
    this.sourceApp,
    required this.confidence,
    this.suggestedMapping,
    this.warnings = const [],
    this.csvHeaders,
  });

  /// Whether the detection is confident enough to auto-proceed.
  bool get isHighConfidence => confidence >= 0.85;

  /// Whether the detected format has a parser implementation.
  bool get isFormatSupported => format.isSupported;

  /// The source app's name to show beside the format, or null when none is
  /// known or the format's name already starts with it ("MacDive XML"), so
  /// the app is not named twice. [SourceApp.generic] marks a dive CSV no app
  /// could be matched to; its English placeholder name is never shown.
  String? get describedSourceApp {
    final app = sourceApp;
    if (app == null || app == SourceApp.generic) return null;
    final appDisplay = app.displayName;
    if (format.displayName.toLowerCase().startsWith(appDisplay.toLowerCase())) {
      return null;
    }
    return appDisplay;
  }

  /// A human-readable description of the detection result, in English for
  /// logs. Screens show `detectionDescription`, which translates it.
  String get description {
    final formatDisplay = format.displayName;
    final appDisplay = describedSourceApp;
    if (appDisplay == null) return 'Detected $formatDisplay file';
    return 'Detected $appDisplay $formatDisplay file';
  }

  @override
  List<Object?> get props => [
    format,
    sourceApp,
    confidence,
    suggestedMapping,
    warnings,
    csvHeaders,
  ];
}
