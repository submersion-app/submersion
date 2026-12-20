import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/universal_import/data/models/detection_result.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/presentation/widgets/detection_description.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));

  group('detectionDescription', () {
    test('names the format alone when no source app is known', () {
      const result = DetectionResult(format: ImportFormat.csv, confidence: 0.7);

      expect(detectionDescription(en, result), 'Detected CSV file');
      expect(detectionDescription(de, result), isNot(contains('Detected')));
      expect(detectionDescription(de, result), contains('CSV'));
    });

    test('names the source app and the format', () {
      const result = DetectionResult(
        format: ImportFormat.uddf,
        sourceApp: SourceApp.shearwater,
        confidence: 0.95,
      );

      expect(detectionDescription(en, result), 'Detected Shearwater UDDF file');
      expect(detectionDescription(de, result), contains('Shearwater'));
      expect(detectionDescription(de, result), contains('UDDF'));
      expect(detectionDescription(de, result), isNot(contains('Detected')));
    });

    test('leaves out the placeholder app of a generic dive CSV', () {
      // The format detector marks a dive CSV it cannot attribute as
      // SourceApp.generic, whose name is the English 'Unknown App'.
      const result = DetectionResult(
        format: ImportFormat.csv,
        sourceApp: SourceApp.generic,
        confidence: 0.4,
      );

      expect(detectionDescription(en, result), 'Detected CSV file');
      expect(result.description, 'Detected CSV file');
      expect(
        detectionDescription(de, result),
        de.universalImport_detected_format('CSV'),
      );
    });

    test('names the app once when the format name already starts with it', () {
      const result = DetectionResult(
        format: ImportFormat.macdiveSqlite,
        sourceApp: SourceApp.macdive,
        confidence: 0.95,
      );

      expect(detectionDescription(en, result), 'Detected MacDive SQLite file');
      expect(
        'MacDive'.allMatches(detectionDescription(de, result)),
        hasLength(1),
      );
    });

    test('matches the English description kept for logs', () {
      const results = [
        DetectionResult(format: ImportFormat.csv, confidence: 0.7),
        DetectionResult(
          format: ImportFormat.fit,
          sourceApp: SourceApp.garminConnect,
          confidence: 0.92,
        ),
        DetectionResult(
          format: ImportFormat.macdiveXml,
          sourceApp: SourceApp.macdive,
          confidence: 0.95,
        ),
      ];

      for (final result in results) {
        expect(detectionDescription(en, result), result.description);
      }
    });
  });
}
