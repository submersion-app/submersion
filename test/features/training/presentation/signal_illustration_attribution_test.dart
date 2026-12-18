import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/training/presentation/signal_illustration_attribution.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('registers the credits for the signal illustrations', () async {
    LicenseRegistry.reset();
    addTearDown(LicenseRegistry.reset);

    SignalIllustrationAttribution.registerLicense();
    final entries = await LicenseRegistry.licenses.toList();
    final entry = entries.singleWhere(
      (e) => e.packages.contains(SignalIllustrationAttribution.packageName),
    );
    final text = entry.paragraphs.map((p) => p.text).join(' ');

    expect(text, contains('CC BY-SA 3.0'));
    expect(text, contains('Peter Southwood'));
    expect(text, contains('Thomei08'));
    expect(text, contains('Submersion Contributors'));
    // Where the illustrations show in the app.
    expect(text, contains('Training > Reference > Hand signals'));
  });
}
