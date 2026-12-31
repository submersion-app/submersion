import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/training/presentation/flag_illustration_attribution.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('registers the credits for the flag artwork', () async {
    LicenseRegistry.reset();
    addTearDown(LicenseRegistry.reset);

    FlagIllustrationAttribution.registerLicense();
    final entries = await LicenseRegistry.licenses.toList();
    final entry = entries.singleWhere(
      (e) => e.packages.contains(FlagIllustrationAttribution.packageName),
    );
    final text = entry.paragraphs.map((p) => p.text).join(' ');

    // Where the artwork shows in the app, and where it came from.
    expect(text, contains('Training > Reference > Flags and shapes'));
    expect(text, contains('Wikimedia Commons'));
  });
}
