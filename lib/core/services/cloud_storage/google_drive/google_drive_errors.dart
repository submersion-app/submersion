import 'package:googleapis_auth/googleapis_auth.dart' as gauth;

import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';

/// A browser has no Google client id to sign in with yet (issue #4121);
/// the sign-in dialog asks for one before this can be reached by hand.
const String googleDriveWebClientIdMissing =
    'Google Drive in a browser needs a Google client id. Choose Google Drive '
    'again and enter the client id of your own Google Cloud project.';

/// The browser refused to open Google's account and consent popup. It allows
/// one only shortly after a tap, which the first load of Google's script can
/// outlast (issue #4168); by the next tap the script is there.
const String googlePopupBlocked =
    "The browser blocked Google's sign-in window. Try again, or allow pop-ups "
    'for this site.';

/// Google's sign-in script never arrived. Its loader does not say why.
const String googleScriptNotLoaded =
    "Google's sign-in could not be loaded. Check your connection or content "
    'blocker, then try again.';

/// The sign-in is gone and a silent refresh found no grant to replace it.
CloudStorageException driveSignInExpired(Object cause) =>
    CloudAccessRefusedException(
      'Google Drive sign-in expired. Please sign in again.',
      _shownCause(cause),
    );

/// The refresh itself failed, which a dropped network does as well as
/// anything else, so it says nothing about the account (issue #3811). Were
/// the grant really gone, the sign-out shows at the next isAuthenticated.
CloudStorageException driveRefreshFailed(Object cause) => CloudStorageException(
  'Could not refresh the Google Drive sign-in. Check your connection and try '
  'again.',
  _shownCause(cause),
);

/// [cause], unless it is the auth client's rejection, whose text is the raw
/// challenge header, which displayMessage would append. The provider has
/// already logged it.
Object? _shownCause(Object cause) =>
    cause is gauth.AccessDeniedException ? null : cause;

/// The 403 reasons that mean this account may not use Drive. An allowlist: a
/// reason it does not name (a quota, a rate limit, one Google adds later) must
/// not ask a diver to sign in again.
const driveRefusedReasons = {
  'insufficientPermissions',
  'insufficientFilePermissions',
  'ACCESS_TOKEN_SCOPE_INSUFFICIENT',
  'authError',
};
