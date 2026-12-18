import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;

/// The credits for the dive hand-signal illustrations in Training's
/// Reference tab, under Hand signals (issue #5864). Most come from Wikimedia
/// Commons under CC BY-SA 3.0, which asks for the authors and licence to be
/// named.
abstract final class SignalIllustrationAttribution {
  /// The heading the credits are filed under on the license page.
  static const String packageName = 'Dive hand signal illustrations';

  static const String _notice = 'assets/licenses/signal_illustrations.txt';

  /// Adds the credits to the app's license page. Called once from `main()`;
  /// the text is read only when the page is opened.
  static void registerLicense() {
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(<String>[
        packageName,
      ], await rootBundle.loadString(_notice));
    });
  }
}
