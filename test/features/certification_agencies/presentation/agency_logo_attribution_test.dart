import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/certification_agencies/presentation/agency_logo_attribution.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('registers the trademark notice for the agency logos', () async {
    LicenseRegistry.reset();
    addTearDown(LicenseRegistry.reset);

    AgencyLogoAttribution.registerLicense();
    final entries = await LicenseRegistry.licenses.toList();
    final entry = entries.singleWhere(
      (e) => e.packages.contains(AgencyLogoAttribution.packageName),
    );
    final text = entry.paragraphs.map((p) => p.text).join(' ');

    expect(text, contains('trademarks of'));
    expect(text, contains('padi.com'));
    expect(text, contains('iart.de'));
  });
}
