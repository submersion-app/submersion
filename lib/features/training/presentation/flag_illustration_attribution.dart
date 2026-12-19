import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;

/// The credits for the flag and shape artwork in Training's Reference tab,
/// under Flags and shapes. Half the pictures come from Wikimedia Commons and
/// half were drawn for Submersion; the notice lists each file's author and
/// licence.
abstract final class FlagIllustrationAttribution {
  /// The heading the credits are filed under on the license page.
  static const String packageName = 'Flag and shape artwork';

  static const String _notice = 'assets/licenses/flag_illustrations.txt';

  /// Adds the credits to the app's license page. Called once from
  /// bootstrap; the text is read only when the page is opened.
  static void registerLicense() {
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(<String>[
        packageName,
      ], await rootBundle.loadString(_notice));
    });
  }
}
