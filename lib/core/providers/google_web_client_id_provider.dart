import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/browser_origin_storage.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_drive_client_config.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_sign_in_authenticator.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_web_client_id_store.dart';

/// The store of the Google client id a browser signs in with (issue
/// #4121); tests hand it an in-memory keychain.
final googleWebClientIdStoreProvider = Provider<GoogleWebClientIdStore>(
  (ref) => GoogleWebClientIdStore(),
);

/// Submersion's own web client id where this site is one it is authorised
/// for, else null ([GoogleDriveClientConfig.builtInWebClientId]); tests
/// override it.
final googleBuiltInWebClientIdProvider = Provider<String?>(
  (ref) => GoogleDriveClientConfig.builtInWebClientId,
);

/// The client id the user entered on this site, or null: what the Sync
/// page's row shows (issue #4167). Whatever writes one invalidates it.
final storedGoogleWebClientIdProvider = FutureProvider<String?>(
  (ref) => ref.watch(googleWebClientIdStoreProvider).read(),
  // Storage that refuses to be read once will again; the row stays away.
  retry: (_, _) => null,
);

/// Reads the client id Google sign-in started with on this page
/// ([GoogleSignInAuthenticator.pageClientId]); tests override it.
final googlePageClientIdProvider = Provider<String? Function()>(
  (ref) =>
      () => GoogleSignInAuthenticator.pageClientId,
);

/// Reloads this tab so Google sign-in starts with a changed client id. Only
/// this tab: the others keep the sign-in they have. Tests put a recorder in
/// its place.
final googleClientIdReloadProvider = Provider<void Function()>(
  (ref) => BrowserOriginStorage.reloadPage,
);
