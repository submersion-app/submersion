# Immich media-source connector

Phase 5.1 of `docs/design/specs/2026-04-25-media-source-extension-design.md`,
on the account model of `2026-07-12-media-linking-storage-program-design.md`.
It replaces the closed live-view attempt (PR 5590), which the maintainer
rejected because Immich photos showed only on a device with the Immich
settings and only while the server was reachable.

## Decisions

- Immich is a `ConnectedAccounts` account, `AccountKind.immich`. The synced
  row holds the server URL in `accountIdentifier`; the API key stays in the
  keychain under `account_<id>_credentials`, per device. A device without the
  key shows "sign in", as Lightroom does. The id is deterministic
  (`accountIdFor`, natural key = normalized server URL + Immich user id), and
  the deduplicator leaves Immich rows alone.
- A scan saves the Immich assets taken during each dive as `serviceConnector`
  media rows (`remoteAssetId` = asset id, `connectorAccountId` = account id)
  linked through `MediaOwnerLinks`. Confident matches attach; ambiguous ones
  become `PendingPhotoSuggestions` (shown by a later PR); known asset ids
  are skipped. The scan searches the owned timeline plus every album shared
  with the user; an album that fails to load is skipped. Scans of one
  account run one after the other, so two at once never attach an asset
  twice, and a sitting's Save links a held asset that a scan attached in the
  meantime instead of writing it again.
- Capture time is Immich `localDateTime` (wall clock, stored as UTC like every
  other import). The search filters on real UTC, so the query window widens
  by 14 h each side and the app filters on `localDateTime`.
- Media store: Immich items are thumb-only. The pipeline hashes the Immich
  preview (`contentHash`) and uploads only its thumbnail, so every device can
  show the dive's photos offline. The rule is "every connector row whose
  account is not Lightroom's", so the rows of a removed Immich account stay
  thumb-only.
- Full size: online with the key, the viewer loads the Immich preview
  (about 1440 px, cached and verified against `contentHash`). Offline or
  without the key it falls back to the stored thumbnail. Grid tiles read the
  small Immich thumbnail, which is not cached under the row's hash.
- Videos stream the original from Immich with the key, through the network
  video cache; offline shows the stored poster.
- Species identification reads the preview bytes through the resolver, the
  same path every other photo uses.
- `http://` servers are allowed, with a warning that the key travels
  unencrypted.

## Build steps

1. `AccountKind.immich` and every exhaustive switch over `AccountKind`;
   deduplicator and account chooser exclusions; usage kind.
2. `ImmichApiClient` and models (`lib/core/services/immich/`).
3. `ImmichAccountAdapter` (`MediaSourceCapable`), registered with the
   account registry.
4. Settings page (server URL, API key, test, save, scan, a link to the
   account's page for sign out and remove), route, media sources entry,
   sign-in and pending-setup routing.
5. Scan service sharing the Lightroom matcher core; triggers: settings
   "Scan all dives" and the dive media section (held in the sitting).
6. `ConnectorMediaResolver` dispatch by account: Immich accounts read
   Immich, the Lightroom account and legacy rows with no account read
   Lightroom, any other account is not read.
7. Thumb-only rule (Dart `isThumbOnlyMedia` and the SQL `_uploadDone`
   twin).
8. Full-size requests fall back to the stored thumbnail for thumb-only rows.
9. Viewer: video streaming and "Open in Immich".

## Later PRs

- A suggestions row for Immich (the Lightroom row stays as it is).
- "View original" in the viewer.
- A periodic auto scan.

## Back-compat

Builds since schema 280 skip unknown account kinds, so older devices never
see the Immich account. An older device with a Lightroom account may try
Lightroom for an Immich row, gets a 404 and falls back to the stored
thumbnail; this build never does. Only the scanning device uploads Immich rows.

## Tests

Unit tests per step (API client with `MockClient`, adapter with the fake
keychain, scan service, resolver dispatch, pipeline thumb-only, repository
`_uploadDone`, tile resolver fallback, deduplicator). They run in CI.
