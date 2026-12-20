import 'package:submersion/features/universal_import/data/models/detection_result.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// What the source confirmation step says was detected, in [l10n]'s
/// language: the format, and the source app when it adds something
/// (issue #5945).
String detectionDescription(AppLocalizations l10n, DetectionResult detection) {
  final format = detection.format.displayName;
  final app = detection.describedSourceApp;
  if (app == null) return l10n.universalImport_detected_format(format);
  return l10n.universalImport_detected_appFormat(app, format);
}
