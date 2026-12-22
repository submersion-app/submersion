import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;

/// The trademark notice for the bundled certification agency logos
/// (issue #5349).
abstract final class AgencyLogoAttribution {
  /// The heading the notice is filed under on the license page.
  static const String packageName = 'Certification agency logos';

  static const String _notice =
      'assets/licenses/certification_agency_logos.txt';

  /// Adds the notice to the app's license page. Called once from `main()`;
  /// the text is read only when the page is opened.
  static void registerLicense() {
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(<String>[
        packageName,
      ], await rootBundle.loadString(_notice));
    });
  }
}
