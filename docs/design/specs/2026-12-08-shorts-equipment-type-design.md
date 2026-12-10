# Shorts equipment type (issue #5548)

## Intent

Divers wear neoprene shorts, pocketed tech shorts or cloth board shorts, alone
in warm water or layered with a suit. Neoprene adds lift that the lead has to
cancel; cloth adds none. Logging them as their own type lets the buoyancy
history tell those configurations apart.

## Goals

- A Shorts type in the Exposure Protection group, after Vest in every type
  order, found by search as board shorts, tech shorts and neoprene shorts.
- Fields: Size, Thickness, and Kind (`shorts_type`: neoprene, tech, board),
  the way `sock_type` and `glove_type` tell those items apart.
- A buoyancy prior that follows the kind.
- A drawing on the diver figure and the trim view, and an icon glyph.
- Importers that read shorts without stealing a shorty wetsuit.
- The issue's example item, and one or two more sourced pairs, in the
  equipment catalogue (a separate change in the catalogue's own repository).

## Non-goals

- No schema change: the type is stored by its enum name, like every other.
- No separate pockets field: "tech" carries the pockets.

## Anti-goals

- Shorts must never count as a suit. A 5 mm suit with 1.5 mm shorts is still
  one suit for the suit statistics, the suit-thickness filter and the buoyancy
  history (the Vest precedent, #3108).
- "Shorty" must stay a wetsuit in every importer, and "neoprene shorts" must
  stop importing as one.

## Approaches

1. **A new `EquipmentType.shorts` layer type** (chosen). Follows Vest and
   Socks; every per-type registry gets an arm.
2. A wetsuit `suit_style` of shorts. Rejected: it makes shorts worn with a
   suit a second suit.
3. Other with a name. Rejected: no buoyancy prior, which is the point of the
   request.

For telling one pair from another, a single kind choice (neoprene / tech /
board) was chosen over a material choice plus a pockets switch: simpler, and
the same shape as socks and gloves.

## Design

- **Buoyancy:** neoprene 0.15 kg per mm, clamped at 1.5 kg. A thickness with
  no kind reads as neoprene (only neoprene is sold by the millimetre). Tech and
  board shorts add 0. With nothing filled in, the type default is 0.2 kg lift
  and 0.3 kg dry mass. A thickness parsed from a legacy name ("1.5mm shorts")
  feeds the same neoprene rate. With no kind stored, a name that says board,
  tech, cargo or swim shorts ("Boardshorts", "Badeshorts") reads as cloth and
  adds 0; a stored kind wins over the name.
- **Figure:** front, back and side artwork on the hips, labelled from the
  waistband so the leader points at the shorts (chosen over the vest's
  underlayer anchor, whose leader pointed at the shoulder). A weight belt or
  waist pocket keeps the waist; the shorts then fall back to the left thigh,
  the underlayer and the suit zone, and never take the suit slot from a
  wetsuit or drysuit in the same set. The trim view maps it to a `shorts_side` piece.
- **Icon:** a drawn shorts glyph in the equipment icon font.
- **Importers:** MacDive, divelogs.de and the name reader match "shorts",
  "boardshorts" and German "Shorts"/"kurze Neoprenhose" as whole words ahead
  of the suit words; `short(y|ie)` stays a wetsuit. A bare "Neoprenhose" is
  not read as shorts, because it also names long neoprene trousers.
- **Catalogue:** not in this change. The built-in catalogue is built in the
  `submersion-app/equipment-catalogue` repository, whose schema lists every
  type and attribute key, and reaches the app by intake. The Neosport 1.5mm
  XSPAN Shorts and one or two more sourced pairs go there in a separate
  change, once its schema learns `shorts` and `shorts_type`.
- **Localisation:** the type label, the kind field and its three choices in
  all locales.

## Left to the builder

The exact artwork shapes, the layer number that orders the shorts against the
suit and weight belt on the figure, and the observation tags the type shares
with the other exposure garments.
