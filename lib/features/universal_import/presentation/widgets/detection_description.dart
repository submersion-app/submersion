import 'package:submersion/features/universal_import/data/models/detection_result.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// What the source confirmation step says was detected, in [l10n]'s
/// language: the format, and the source app when it adds something
/// (issue #5945).
///
/// A format's name is spliced in as it is, since the formats are named
/// after a product or an app. The two that are not get a sentence of their
/// own: an unrecognised file, whose name is the English "Unknown", and a
/// SQLite database this device could not tell apart (the web app opens
/// none), whose name is "SQLite Database".
String detectionDescription(AppLocalizations l10n, DetectionResult detection) =>
    switch (detection.format) {
      ImportFormat.unknown => l10n.universalImport_detected_unknown,
      ImportFormat.sqlite => l10n.universalImport_detected_sqlite,
      _ => _namedFormat(l10n, detection),
    };

String _namedFormat(AppLocalizations l10n, DetectionResult detection) {
  final format = detection.format.displayName;
  final app = detection.describedSourceApp;
  if (app == null) return l10n.universalImport_detected_format(format);
  return l10n.universalImport_detected_appFormat(app, format);
}
