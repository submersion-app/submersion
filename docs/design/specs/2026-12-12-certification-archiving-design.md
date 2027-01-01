# Superseded and archived certifications

Issue: #5601

## Problem

A diver who keeps an expired card as a record is warned about it everywhere:
the certification list opens on a red "Expired" group, each tile carries a red
badge, the detail page shows a red warning banner, the wallet card turns red,
the home "certifications need attention" chip and the "Coming due" panel count
it. Muting the card's expiry rule (Currency, issue #2267) quiets the home chip
only. The only way to make the rest go away is to delete the card.

The reporter has two kinds of cards that should stop warning:

1. **Renewals.** Their agency issues a one-year licence (tied to the yearly
   medical), so every year adds a card of the same agency and level. Last
   year's card has expired, but it is not a problem: a newer one replaces it.
2. **Outgrown levels.** A 1-star card is never renewed because the diver went
   on to 2-star and 3-star. They still hold it and want to keep the record,
   but it plays no active role any more.

## Design

A certification is **active**, **superseded** or **archived**.

- **Superseded** is derived, never stored: another card of the same holder,
  same agency and same credential is newer. The diver does nothing.
- **Archived** is stored: the diver marks the card with "Archive" on its
  detail page and can undo it with "Restore".
- Archived wins over superseded when both apply.

An inactive (superseded or archived) certification:

- never warns: no red or orange badge, banner, wallet colour, status group,
  home chip, Coming-due row or summary count;
- is left out of currency evaluation, so its refresher rules do not count
  either;
- stays in the list, under its own neutral "Inactive" status group placed
  last, with a neutral "Superseded" or "Archived" badge;
- keeps its issue and expiry dates, which show as before, so the record of
  "held from ... until ..." remains.

### Supersession rule

Pure function in `lib/features/certifications/domain/services/
certification_supersession.dart`, the counterpart of
`documents/domain/clearance_supersession.dart`:

- Holder: `(diverId, buddyId)`. A buddy's card never supersedes the diver's.
- Credential key: the agency, the level (none and `other` count as the
  same) and the card name, trimmed and case folded. The name takes part even
  with a level, since first aid, oxygen provider and the specialty levels
  hold distinct courses. Additional credentials do not take part.
- Archived cards take no part, on either side.
- Card B supersedes card A of the same holder and key when B is strictly later:
  by issue date when both have one, otherwise by expiry date when both have
  one. Cards that cannot be compared supersede nothing. Equal dates supersede
  nothing.
- Mixing issue-date and expiry-date comparisons can form a cycle across
  three or more cards, each later than another, which would retire every
  one of them. Between two cards on such a cycle the total order below
  (issue date, then expiry date, then id) decides instead; every other pair
  keeps the rule above. The group always keeps an active card, and a
  renewal entered without an issue date still supersedes the dated card it
  replaces.
- The result maps each superseded card's id to the newest card that supersedes
  it (latest issue date, then expiry date, then id), for the banner text.

### Data

- `certifications.is_archived`, `BOOLEAN NOT NULL DEFAULT 0`, schema v438
  (main holds 437 and 439 and left 438 for this change). Additive, no backfill, re-asserted in
  `beforeOpen`; the floor does not move.
- Entity `Certification.isArchived` with `copyWith` and `props`.
- Repository create and read map the column; only `setArchived` writes it
  afterwards, so `updateCertification` from a stale or rebuilt entity (editor,
  buddy card, agent) never restores an archived card. `getExpiringCertifications`
  and `getExpiredCertifications` skip archived rows.
- Sync carries it through the generic row JSON; the conflict catalogue labels
  it with the existing "Archived" string.
- Agent access: the training document reports `is_archived`; the certification
  write family accepts `is_archived`; the SQL column notes are regenerated.

### Presentation

- `certificationSupersessionProvider`: the supersession map over
  `certificationMetadataProvider`, the list currency is evaluated over, so
  the two never disagree. A future provider, so a failed read leaves the map
  empty instead of throwing into every tile.
- `credentialCurrencyProvider` evaluates only active certifications; that
  quiets the home chip, the attention filter and the detail page's currency
  rows at once.
- Home "Coming due" panel: only active certifications.
- Status grouping takes the supersession map; inactive cards go to the new
  `inactive` group, last. Agency grouping and no grouping are unchanged; the
  tile badge tells the state.
- List tile, wallet card front and detail banner: neutral state for inactive
  cards. The detail banner reads "Archived" or "Superseded by the card issued
  on <date>".
- Detail page menu: "Archive" / "Restore", a whole-record operation like
  Delete (enabled under the same lock rule).
- Summary: valid, expiring and expired count only active cards; an "Inactive"
  count appears when there are any.
- Course picker: inactive cards stay selectable and show the neutral badge
  instead of "Expired".

## Decisions

1. **Outgrown levels are archived by hand, not detected from the level
   ladder.** `CertificationLevelCatalog.ladderFor` orders levels for the
   dropdown; it is not a supersession chain. The tech ladder mixes cave,
   trimix and rebreather; on the generic ladder Rescue does not replace
   Advanced Open Water; the CMAS ladder runs from diver stars into assistant
   instructor and instructor ranks. Deriving "outgrown" from it would silence
   cards that are still valid. One tap per outgrown card is predictable.
   Rejected: ladder-based automatic supersession.
2. **Renewals are derived, not stored.** Same agency and credential, newer
   date: the data already says it, as it does for medical clearances (#4541).
   Storing it would need a migration backfill and would go stale when a card
   is edited or deleted. Rejected: a stored "superseded by" link.
3. **A boolean, not an archive date.** The card's own issue and expiry dates
   are the "from ... until" the reporter asked for; the change log already
   records when the flag changed. Rejected: `archived_at`.
4. **One "Inactive" status group for both states.** Two near-empty groups add
   noise; the badge on each tile says which state applies. Rejected: separate
   "Superseded" and "Archived" groups.
5. **No override for supersession.** A newer card of the same agency and
   credential replacing the older is what renewal means; a diver who disagrees
   can correct a date. Rejected: a per-card "keep active" switch.
6. **Inactive cards stay in the course picker.** Linking a course to the card
   it produced is history, not a claim that the card is valid today; hiding
   an outgrown card would make an old course impossible to link. The subtitle
   says the card is inactive. Rejected: hiding them.
7. **Archived cards stay out of supersession.** Archiving the newest card
   means the diver no longer counts it; the previous card then is current
   again. Rejected: letting archived cards supersede.
8. **UDDF is unchanged.** UDDF has no field for it; an archived card exports
   as before. Rejected: a notes marker.
9. **Archive is a whole-record operation.** It sits in the record menu next to
   Delete, under the same lock rule, rather than as a field in the editor, so
   it is one tap and never mixed into a half-edited sitting.

10. **Supersession covers the diver's own cards.** The provider works over
    the diver's certification list, which is where the warnings live (list,
    wallet, home). A buddy's card can still be archived by hand. Rejected:
    loading every buddy's cards to derive supersession on their detail pages.
11. **The credential key ignores additional credentials.** A dual card
    (FFESSM N1 that is also CMAS 1-star) is renewed under its own agency and
    level; matching on every credential would let one agency's renewal retire
    another agency's card. Rejected: matching any shared credential.

12. **`updateCertification` leaves `is_archived` alone.** Several callers
    build a certification from scratch (buddy card import, agent writes, the
    editor's fields); writing the flag from those would silently restore
    archived cards. A dedicated `setArchived` is the one writer. Rejected:
    writing the flag on every update.
13. **Archive needs the page unlocked, like Delete.** It goes through the
    page's whole-record operation runner, which refuses while the record is
    locked or has unsaved changes. Rejected: a one-tap action on a locked page,
    which no other record operation offers.
14. **No query field for it yet.** Searches and rules over certifications
    keep their current fields; "archived" as a query field needs its own
    label and query documentation and can follow if divers ask for it.
    Rejected for now: adding it in this change.

## Tests

- Supersession: renewal pairs, three-year chains, incomparable dates, equal
  dates, other holders, buddy cards, `other` level by name, archived cards.
- Grouping by status with superseded and archived cards.
- Entity `copyWith`/`props`; repository round trip and expiry queries; v438
  migration and backstop.
- Currency provider skips inactive cards; Coming-due skips them.
- Widgets: tile badge, detail banner and menu action, summary counts.
