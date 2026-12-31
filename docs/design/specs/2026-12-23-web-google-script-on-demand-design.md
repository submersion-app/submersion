# Web app: load Google's sign-in script only for Google Drive users

Issue #4168. Follow-up from #4121.

## Intent

Every visit to the web app contacts Google, even from someone who syncs through
S3, Dropbox or WebDAV, or not at all. After this change only a Google Drive user's
browser does.

## Today

The app is already lazy: `GoogleSignInAuthenticator` calls `initialize()` only
when Drive is used. The plugin is not. The constructor of `google_sign_in_web`
1.1.3 adds `https://accounts.google.com/gsi/client` to the page, and Flutter's
generated plugin registration runs that constructor before `main()`, so app code
cannot stop it.

## Goals

- A visit that does not use Google Drive sends nothing to `accounts.google.com`.
- Connecting Drive, and the silent sign-in of someone already connected, work as
  they do now.
- A script that cannot load ends in an error and can be tried again.

## Non-goals

- Native apps: nothing changes there.
- A new dialog or step on the official site.
- Changing when the app checks an account's sign-in. A library that lists a
  Google Drive account counts as a Drive user's, on every browser that opens it:
  the app's existing checks of that account load the script.

## Behaviour

| Moment | What happens |
| --- | --- |
| Any visit without Drive | Nothing goes to Google. |
| Existing Drive user opens the app | The silent sign-in loads the script, as part of launch. |
| Self-hosted site, client id dialog opens | The script starts loading while the diver fills it in. |
| Official site, "Google Drive" tapped | The tap loads the script, then Google's popup opens. |
| The browser blocks the popup | "The browser blocked Google's sign-in window. Try again, or allow pop-ups for this site." The script is loaded by then, so the next tap opens it at once. |
| The script has not loaded after 20 seconds | "Google's sign-in could not be loaded. Check your connection or content blocker, then try again." The next tap starts a new load. |

Both messages are English constants in `google_drive_errors.dart`, shown in the
existing sign-in failure snackbar, like the other Drive errors there.

## Approaches

How to delay the script:

1. **A local package that registers in the plugin's place (chosen).** Flutter
   prefers an implementation the app depends on directly over the default one.
   Little code, and `google_sign_in_web` keeps updating normally.
2. A patched copy of `google_sign_in_web`, as with `auto_updater`. A one-line
   patch, but it has to be merged again at every update.
3. Swapping the implementation in `main()`. Too late: the request has gone.

What the official site does while the script loads:

1. **Load on tap (chosen by the maintainer).** No new UI. A slow first connect may
   have its popup blocked, which the message and a second tap resolve.
2. A "Continue to Google" step when the script is slow. Avoids that block, at the
   cost of a dialog for a rare case.
3. Load when the account list opens. Ruled out: someone adding S3 would contact
   Google.

## Design

**`packages/submersion_google_sign_in_web`**, a direct dependency of the app that
`implements: google_sign_in` for web only.

- `DeferredGoogleSignIn`, a `GoogleSignInPlatform` with no web imports, so it is
  testable on the VM. It takes a factory for the real plugin and the time limit.
  - `warmUp()` creates the real plugin, which starts the script. It never throws.
  - `init()` creates it if needed and waits for it. Past the limit it drops that
    plugin object and throws, so the next `init()` starts a fresh one.
    A warm-up older than the limit whose script is still missing is replaced
    within the same `init()`, since it may have failed before the network returned.
  - Before a successful `init()`, `signOut()` and `clearAuthorizationToken()` do
    nothing (there is no Google session in the page), and the calls that need one
    throw. The real plugin waits forever in all of these cases.
  - After it, every call goes to the real plugin.
- The registration class, which installs it with `GoogleSignInPlugin.new`.

**App**

- `GoogleSignInAuthenticator` shares one running `initialize()` between callers
  and clears it on failure. A slow script makes it likely that a tap arrives
  during the launch's silent sign-in, and the plugin refuses a second `init()`.
- It maps the blocked popup and the load timeout to the two messages, in a
  browser only.
- `GoogleWebClientIdDialog` calls `warmUp()` when it opens.

**Docs**: `docs/developer/web.md` says when the browser contacts Google.

## Testing

- VM tests for `DeferredGoogleSignIn`: nothing is created at registration;
  warm-up and init share one plugin; timeout then retry; calls before `init()`.
- Authenticator tests: concurrent callers initialize once, a failed one can be
  retried, both messages, and native wording unchanged.
- Dialog test: opening it warms up.
- Browser smoke: every existing test (first run, S3 sync, sample logbook, restore)
  also fails if the page asked `accounts.google.com` for anything. This runs on
  the built bundle, so it also proves Flutter picked our package.
- By hand before merging, by the maintainer: one real Google Drive connection in
  a browser, since CI has no Google account.

## Left to the builder

File names inside the package, and the order of the work.
