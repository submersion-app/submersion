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

- A scan reads the user's own timeline plus every shared album, the user's
  own shared albums included (buddies' additions are on no timeline the
  search reads). Album reads are bounded by the scanned range, widened like
  the timeline search. An album that fails to load is skipped.
- With albums chosen on the settings page, a scan reads only those, in the
  same range. The choice syncs (`immich_<account>_album_ids`).
- Matches become `serviceConnector` media rows (`remoteAssetId`,
  `connectorAccountId`). Confident matches attach, ambiguous ones become
  `PendingPhotoSuggestions`, and known asset ids are skipped.
- Capture time is Immich `localDateTime` (wall clock, stored as UTC). The
  Immich search filters on the UTC instant, so the query widens by 14 h each
  side and the app filters on `localDateTime`.
- Scans of one account run in sequence. A scan from the dive Media card or the
  trip Photos card holds its rows in the sitting until Save. A one-dive scan
  also finds assets that already have a suggestion.
- Suggestions show on the dive page while it is unlocked
  (`connector_suggestions_row.dart`). Accept reads the asset from Immich (a
  suggestion keeps no media type) and holds the row in the Media card;
  Dismiss is a held change. Both are written at Save.
- A startup poll scans the dives of the last 90 days at most every 6 hours
  per device, for each account with its key here and auto-poll on (synced
  `immich_<account>_auto_poll`, default on). Its writes are filed under the
  automatic change-log label `connector_poll`.
- The scans of the dive Media card and the trip Photos card live in the
  card's add menu (`media_add_menu.dart`), below the adds, so the header keeps
  one add control however many photo services are signed in.
- A poll or full scan that fails is kept per device as the account's last
  error. Data health reports it (`mediaImmichKeyRejected` for a refused key,
  `mediaImmichFailing` otherwise, subject `immich`), marked on the Immich card
  of Media sources, the Photos page's Photo sources row and the automatic
  check row. A key that answers on the settings page, or a full scan that
  reaches the server, clears it.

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
- Zooming a photo past 1.25x in the viewer fetches the original
  (`ConnectorOriginalLayer`) and draws it over the preview at the same fit,
  under the viewer's usual decode bound, so face boxes and labels stay put.
  A RAW the platform cannot decode, or a key without `asset.download`,
  leaves the preview alone.

## Back-compat

Builds since schema 280 skip unknown account kinds, so older devices do not
see the Immich account. An older device with Lightroom may try Lightroom for
an Immich row, gets a 404 and falls back to the stored thumbnail.

## Sharing and export

- Share and photo overlay export read the original
  (`/assets/{id}/original`, which needs `asset.download`) through
  `OriginalBytesResolver`, never cached. Overlay export falls back to the
  preview when the original cannot be decoded (a RAW). The export preview
  stays on the preview.
- A shared Immich video streams its original to a `.part` file in the
  item's share folder, renamed when complete (`connectorVideoShareProvider`),
  and goes out as that file, colour-corrected from it when the video has a
  correction. A connector video that cannot be fetched (a Lightroom video,
  no key here) shares nothing in its place: its stored bytes are a poster.

## Partner sharing

- Immich's timeline search already returns the assets of partners who share
  their library with the user, when the user shows them in their timeline
  (`inTimeline`). No API reads a partner hidden from the timeline.
- `includePartners` (synced `immich_<account>_include_partners`, default
  on) leaves them out: the scan reads `/users/me` and keeps timeline assets
  the user owns. Shared albums are read whoever added to them.
- The settings page lists partners (`/partners?direction=shared-with`,
  needs `partner.read`) to name the ones included, or to say how to include
  a hidden one; without partners or the permission it offers no switch.
