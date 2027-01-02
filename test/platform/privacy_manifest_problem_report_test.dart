import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A problem report sends the diver's own text, an installation ID and, if the
/// diver agrees, the debug log. Apple asks an app to declare these (issues #5979
/// and #6239).
void main() {
  for (final platform in ['ios', 'macos']) {
    test('the $platform privacy manifest declares problem reports', () {
      final manifest = File(
        p.join(platform, 'Runner', 'PrivacyInfo.xcprivacy'),
      ).readAsStringSync();

      for (final type in [
        'CustomerSupport',
        'DeviceID',
        'OtherDiagnosticData',
      ]) {
        final entry = RegExp(
          '<dict>\\s*<key>NSPrivacyCollectedDataType</key>\\s*'
          '<string>NSPrivacyCollectedDataType$type</string>(.*?)</dict>',
          dotAll: true,
        ).firstMatch(manifest)?.group(1);

        expect(entry, isNotNull, reason: type);
        expect(
          entry,
          matches(
            RegExp(r'NSPrivacyCollectedDataTypeTracking</key>\s*<false/>'),
          ),
        );
        expect(
          entry,
          contains('NSPrivacyCollectedDataTypePurposeAppFunctionality'),
        );
      }
    });
  }
}
