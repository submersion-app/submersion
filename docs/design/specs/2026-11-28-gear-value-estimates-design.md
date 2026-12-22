# Estimated weight and buoyancy from similar gear (design)

Issue: #5145 (equipment catalogue phase 2), a follow-up in its app PR.
Status: approved 2026-11-28.

## Why

The catalogue only carries a weight or buoyancy a maker states for the whole
model. Makers often publish one per size or per version (DIN or yoke), so
most regulators, suits and fins have none, and the catalogue keeps it that
way rather than store a figure that is wrong for the diver's item. A diver
with an empty field still wants a sensible number for assembly totals and
the buoyancy model. The app offers one, from a similar model's known value,
and keeps it visibly an estimate.

## Goals and non-goals

- Offer an estimate for an empty `dry_weight_kg` or `buoyancy_kg` only.
- Never store an estimate as if the diver typed it; never put one in the
  catalogue.
- Not a general "fill every empty number" feature.

## Approaches

| Approach | Trade-off | Picked |
|---|---|---|
| Closest catalogue model of the same type | Grounded in a maker's figure; needs a similarity rule | Yes (maintainer's choice) |
| The diver's own gear of the same type | Personal, but most divers have one item per type | No |
| Both, own gear first | More moving parts for little gain | No |

Marking: an accepted value is marked as an estimate, not a plain value
(maintainer's choice).

## Behaviour

- **Offer.** In the gear editor (new and existing items), under an empty
  Weight or Buoyancy field of a type that has it: one line, "About 1.1 kg,
  like the Apeks XTX50", with Use. Units follow the diver's settings. No
  line when the field has a value or no candidate qualifies.
- **Closest model.** Candidates are catalogue records of the item's type
  that carry the value. Score: same maker (by `catalogueNameKey`) first,
  then the count of curated spec values equal on both sides. A candidate
  needs the maker or at least one spec value in common. Ties go to the same
  maker, then catalogue order (stable). The item's own linked record never
  qualifies (it has no value, or the field would not be empty).
- **Mark.** Accepting writes the value and records it in the item's
  catalogue answers as an estimate: key to the source record id. The gear
  page and editor show "about 1.1 kg" with an "est." tag naming the source
  model. Typing a value into the field, or clearing it, drops the mark.
  It syncs and travels in backups with the answers; no schema change.
- **Effects.**
  - Assembly totals read "about" when a counted part is an estimate.
  - The buoyancy model takes an estimated buoyancy at the attribute tier
    (strength 4), not as the diver's own figure (strength 8).
  - A catalogue offer for the real value treats an estimated field as
    empty: the row is ticked.
  - CSV export writes the plain number; the mark does not travel there.

## Left to the builder

- Which curated keys count toward the spec score per type (all shared
  curated keys of an offerable kind, except the two being estimated).
- Copy for the line, tag and source in all 12 languages.
