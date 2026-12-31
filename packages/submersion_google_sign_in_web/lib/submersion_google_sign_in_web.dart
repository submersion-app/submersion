import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:google_sign_in_web/google_sign_in_web.dart';

import 'package:submersion_google_sign_in_web/deferred_google_sign_in.dart';

/// Registers Google sign-in in a browser without loading Google's script.
class SubmersionGoogleSignInWeb {
  static void registerWith(Registrar registrar) {
    GoogleSignInPlatform.instance = DeferredGoogleSignIn(
      create: () => GoogleSignInPlugin(),
    );
  }
}
