# Immich media-source connector

Phase 5.1 of `docs/design/specs/2026-04-25-media-source-extension-design.md`,
on the account model of `2026-07-12-media-linking-storage-program-design.md`.

## Account and key

- Immich is a `ConnectedAccounts` account, `AccountKind.immich`. The synced
  row holds the normalized server URL in `accountIdentifier`.
- The API key stays in each device's keychain. A device without the key
  shows "sign in", as for Lightroom.
- The account id comes from `accountIdFor` with the natural key server URL
  plus Immich user id. A new key keeps the account; the deduplicator leaves
  Immich rows alone.
- `http://` servers are allowed, with a warning that the key travels
  unencrypted.

## Scan and matching

- A scan reads the user's own timeline plus every album shared with the
  user. An album that fails to load is skipped.
- Matches become `serviceConnector` media rows (`remoteAssetId`,
  `connectorAccountId`). Confident matches attach, ambiguous ones become
  `PendingPhotoSuggestions`, and known asset ids are skipped.
- Capture time is Immich `localDateTime` (wall clock, stored as UTC). The
  Immich search filters on the UTC instant, so the query widens by 14 h each
  side and the app filters on `localDateTime`.
- Scans of one account run in sequence. A scan from the dive Media card holds
  its rows in the sitting until Save.

## Media store and display

- Immich rows are thumb-only: the pipeline hashes the Immich preview as
  `contentHash` and uploads only its thumbnail, so every device can show the
  dive offline. Rule: every connector row whose account is not Lightroom's
  (`isThumbOnlyMedia`, SQL twin `_uploadDone`).
- `ConnectorMediaResolver` dispatches by account: Immich accounts read
  Immich; the Lightroom account and rows with no account read Lightroom.
- Online with the key, full size is the Immich preview (about 1440 px,
  verified against `contentHash`). Otherwise the stored thumbnail stands in.
  Grid tiles read the small Immich thumbnail, which is never cached.
- Videos stream the original with the key through the network video cache;
  without it the viewer shows the poster and "Open in Immich".

## Back-compat

Builds since schema 280 skip unknown account kinds, so older devices do not
see the Immich account. An older device with Lightroom may try Lightroom for
an Immich row, gets a 404 and falls back to the stored thumbnail.

## Later work

- A suggestions row for Immich.
- "View original" in the viewer.
- A periodic auto scan.
