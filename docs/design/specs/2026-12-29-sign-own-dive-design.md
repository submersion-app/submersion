# Sign your own dive

Date: 2026-12-29. Release: v1.9.0. Status: approved 2026-12-29.

Request: [discussion 6245](https://github.com/submersion-app/submersion/discussions/6245#discussioncomment-20883407).

## Intent

A diver wants to sign a dive in their own logbook, without asking a buddy to
do it. SSI allows this from Divemaster up. Today the Signatures card lists only
the dive's buddies, so the diver has no row, and a dive without buddies or a
course has no card at all.

## Goals

1. Every diver can sign their own dives, solo dives included.
2. A self-signature is always labelled as the diver's own. It never appears as
   a buddy's signature or as an instructor's verification, on screen or in a
   PDF.
3. No schema migration, and nothing wrong on a synced device that still runs
   an older version.

## Non-goals

- No certification check. Agencies differ, and it is the diver's own logbook.
- No reuse of an earlier signature, no signature stored in the profile, and no
  signing of many dives at once.
- No change to how buddies and instructors sign.

## Approaches

| | What Sign does | Trade-off |
| --- | --- | --- |
| **A (picked)** | Opens the drawing sheet every time | Smallest change; each dive is signed by hand |
| B | Same, plus "Use my last signature" | Saves only the drawing; each dive is still opened |
| C | Places a signature saved in the profile, on many dives at once | Helps with a backlog, but needs a synced field, a profile screen and a bulk action |

A was picked because it covers the request. C can be built on top of it.

## Design

### Storage

A self-signature is a `media` row like the others, with:

- `file_type = 'buddy_signature'`, `source_type = 'signature'`
- `signature_type = 'self'`
- `signer_id` null (it references `buddies`), `signer_name` the diver's name
  when they signed

`file_type` keeps the buddy value on purpose. `parseMediaType` reads a value it
does not know as a photo, so a new one would put signatures among the dive
photos on an older version. Older versions leave `buddy_signature` rows out of
the media library and find buddy signatures by `signature_type`, so they skip
the row.

`SignatureType` gains `self`. The service's two "all signatures" reads include
it; the buddy read does not.

### The Signatures card

- The diver's row comes first, then the buddies in their present order. It
  shows the diver's name with "You" beneath it, and the same status icon,
  signed date and preview as a buddy's row.
- The diver is the dive's owner (`diveOwnerProvider`), not the active profile.
  On another profile's dive the line beneath the name reads "Diver", not "You".
- The row is on every dive the card is on. A dive with no buddy, no course and
  no signature shows no card while it is locked. Unlocking the dive offers
  Signatures in the Add strip, as the page does for its other empty cards. Once
  the diver has signed, the card always shows. The diver can still hide the
  section.
- The badge counts the diver: 1/2 for the diver and one buddy, one signed. Its
  screen reader text says how many have signed, without the word "buddies".
- With the card open for editing, an unsigned row has a **Sign** button. It
  opens the drawing pad at once, skipping the "Hand your device to" step.
- A signed row can be deleted while editing, after the usual confirmation, and
  then signed again. If a merge or a sync left more than one self-signature on
  the dive, the newest shows and deleting removes them all.
- Signing and deleting are held in the sitting and written at Save, like every
  other signature. Removing a buddy never drops the diver's signature.
- If the buddies or the signatures cannot be read, the card behaves as it does
  today.

The full-size view titles it "Diver Signature".

### PDFs

- Detailed: the signature block is labelled "Diver". On a dive the diver signed,
  the section is headed "Signatures" instead of "Verified by".
- PADI and NAUI styles: a "Diver" line is added only when the diver signed, so
  other pages do not change. The instructor slots take instructor signatures
  only. They currently take anything that is not a buddy's, which would print
  a self-signature as a verification.
- Simple: no signatures, as today.
- Course training log: the same as Detailed. It prints every signature of a
  dive after "Verified by:", which becomes "Signatures:" on a dive the diver
  signed.

### Text

New strings go into all the app's languages.
The user guide's signature section in
`docs/user/buddies-and-dive-centers.md` covers signing your own dive.

## Testing

- Storage: a self row is saved, read by both "all signatures" reads, left out
  of the buddy read, and not listed as a photo.
- Sitting: sign, sign again, delete, Save and Discard; removing a buddy keeps
  the diver's signature.
- Card: solo dive, one buddy, many buddies, long names at phone width, locked
  and unlocked, and a dive owned by another profile. An unsigned solo dive has
  no card while locked and a Signatures chip once unlocked.
- PDFs: the self-signature lands on the Diver line and never in the instructor
  slot.

## Left to the builder

File and widget names, whether the drawing pad is shared or extracted, and the
exact spacing of the PDF line.
