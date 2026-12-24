# submersion_google_sign_in_web

`google_sign_in_web` loads Google's sign-in script in its constructor, which
Flutter's plugin registration runs before `main()`, so every page load contacted
Google (issue #4168).

This package registers in its place and creates the real plugin on first use:

- `lib/submersion_google_sign_in_web.dart` is the registration. Web only.
- `lib/deferred_google_sign_in.dart` is the stand-in. It has no web imports, so
  the app can import it on every platform and test it on the VM
  (`test/core/services/cloud_storage/google_drive/deferred_google_sign_in_test.dart`).

`google_sign_in_web`'s `renderButton` needs its own plugin registered, so it does
not work with this package. The app does not use it.
