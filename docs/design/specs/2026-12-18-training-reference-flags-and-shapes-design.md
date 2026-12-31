# Training Reference: Flags and shapes

Date: 2026-12-18. Builds on the Reference tab from #5890 (issue #5864).

## Intent

Training's Reference tab holds a small, hand-picked set of things a diver
looks up. It is not an encyclopedia of dive training. Hand signals is the
first topic; Flags and shapes is the second, and the only one this design
adds.

A topic earns a place only if all of these hold:

1. **A set too big to keep in your head reliably.** Not five steps you
   already know.
2. **A real moment you would look it up.** For flags: walking onto a beach
   abroad for a shore dive, or seeing a boat flying something while you
   are at the surface.
3. **Not practised on every dive.** Things you do every dive never fade.
4. **The same everywhere, or the page says where it applies.** A lookup
   that gives a confident wrong answer is worse than none.

Topics considered and turned down, so they are not proposed again: buddy
check, safe ascent, out-of-air, lost buddy, equalising, navigation, rescue,
nitrox and oxygen first aid (procedures, practised or course material),
flying after diving and a nitrox depth table (the app already calculates
these), emergency numbers (the app's Emergency card already does this
better, by region), sting first aid (advice is disputed and differs by
species), rental cylinder markings (divers ask staff), line pull signals
(no common code: NOAA, the US Navy and dive teams give the same pulls
different meanings), and buoy colour and whistle conventions (regional,
with only one widely shared meaning each).

## Goals

- A Flags and shapes topic in the Reference list, after Hand signals.
- A diver can identify every flag, shape and light listed below by eye and
  know what it asks of them.
- Every meaning is sourced, and a beach flag whose meaning differs by
  country says where it applies.
- Works for every diver the app serves: phone and desktop, light and dark,
  12 languages including right-to-left, large text.

## Non-goals

- Legal advice. No stand-off distances (they differ by state and country).
- Every International Code of Signals flag. Only the ones a boat near
  divers might fly.
- Changes to Hand signals.

## Anti-goals

- Growing into a general seamanship or flag reference.
- A flag drawn wrong. A diver must be able to trust the picture.
- Stating one country's beach-flag meaning as if it held everywhere.

## Content

Four groups, in this order. Each entry has a name, what it means, and
(where meanings differ) where it applies. Sources are named in the doc and
in code comments, and summarised in a line at the foot of the page.

### Dive flags

| Entry | Means | Where | Source |
|---|---|---|---|
| Code flag A (Alpha) | I have a diver down; keep well clear at slow speed. Flown by vessels engaged in diving | International | International Code of Signals; COLREGS Rule 27 |
| Diver-down flag (red, white diagonal) | Divers in the water nearby; keep clear | North America and some other countries, often on a float | US state and Canadian rules; wording to be checked against a named source |

### Dive boat signals

| Entry | Means | Source |
|---|---|---|
| Ball, diamond, ball (day shape) | Vessel restricted in its ability to manoeuvre, including one engaged in underwater operations | COLREGS Rule 27(b) and 27(d) |
| Red, white, red lights (night) | The same, shown at night | COLREGS Rule 27(b) and 27(e) |

The Alpha card notes that a small dive boat shows a rigid replica of
Alpha, at least 1 m high (Rule 27(e)), so the boat group does not repeat
Alpha as an entry.

### Code flags

| Entry | Means | Source |
|---|---|---|
| O (Oscar) | Man overboard | International Code of Signals |
| V (Victor) | I require assistance (not distress) | International Code of Signals |
| W (Whiskey) | I require medical assistance | International Code of Signals |
| N over C | I am in distress and require immediate assistance | International Code of Signals |

N over C is one entry with one picture, N above C.

### Beach flags

| Entry | Means | Where | Source |
|---|---|---|---|
| Red and yellow (halved, or a pair) | Lifeguarded area; the safest place to swim | UK, Australia, US | RNLI; USLA |
| Red | Danger; do not enter the water (UK). High hazard (US) | Differs | RNLI; USLA |
| Double red | Water closed to the public | US | USLA |
| Yellow | Medium hazard; take care | US and others | USLA |
| Black and white chequered | Zone for surfboards and other craft; swimmers stay out | UK and others | RNLI |
| Purple | Dangerous marine life, such as jellyfish or stingrays (not sharks) | US | USLA |

ISO 20712-2 standardises beach flags but is paywalled; the builder may
cite it only for a meaning confirmed against a free source.

Red and yellow is one picture: a single flag halved red over yellow (they
are flown in pairs to mark the zone's edges; the card says so).

When a free source disagrees with a row (designer's call): narrow the
"where" line to what the sources support. Drop an entry only if no free
source supports its meaning anywhere, and say so in the PR description.
The user chose the groups; the entries within them were the designer's
proposal.

### Which entries get a "where" line

Every beach flag, plus the diver-down flag (designer's call, from the
anti-goal on beach flags). Alpha, the boat signals and the code flags are
international and have none; the Where column above for Alpha is for this
document only. Green (low
hazard, US) and the orange windsock (offshore wind, UK) are the designer's
call: left out to keep the set small. Add the windsock only if the user
asks, since offshore wind matters to shore divers.

## Approaches

1. **Picture as data (picked).** The card's picture is described by a
   small sealed type rather than a bare asset path, so a flag can say its
   own aspect ratio and be shown whole, while hand signals keep their
   square crop. One shared card and grid serve both topics.
2. **Everything as PNG, no card change.** Cheapest, but flags would be
   cropped to squares or every asset padded by hand, and white flags would
   vanish in dark mode.
3. **Draw everything in code.** No assets, but about 15 designs to get
   exactly right in painting code, and drawn art has been rejected before.

The user picked 1. It was chosen when line and buoy signals were still in
scope and would have been drawn; with those dropped it applies to flag
artwork only, so its picture type starts with one variant (below).

## Design

### Model

- `lib/features/training/domain/flag_catalogue.dart`: `enum FlagGroup
  { diveFlags, boatSignals, codeFlags, beachFlags }` and a `FlagEntry(id,
  group)` list, mirroring `signal_catalogue.dart`. The id names the asset
  and, in camel case, the translation keys.
- A sealed picture type shared by both topics, for example
  `ReferencePicture` with one variant `AssetPicture(path, aspectRatio,
  fit)`. Hand signals use `AssetPicture(path, 1, BoxFit.cover)`; flags use
  their own ratio with `BoxFit.contain`. A drawn variant is added only if
  the boat signals need one (see Left to the builder).

### Card and grid

- Generalise `SignalCard` into a reference card that takes a
  `ReferencePicture` and its text lines; Hand signals keeps its look and
  its tests. The grid is `SignalGroupGrid`'s equal-height rows, made
  generic (the parked branch `ericgriffin/training-reference-ideas-5964a5`
  has an `EqualHeightGrid` extraction with tests that can be carried over).
- A flag sits on a fixed light backing with a thin outline in both themes,
  so white flags (Victor, Alpha's white half) keep their edges in dark
  mode. The red, white, red lights sit on a fixed dark backing instead,
  since they are seen at night (designer's call). The backing is part of
  the picture's data.
- Picture frames (designer's call): every card in a group shares one frame
  ratio and its picture is fitted whole inside it, so text starts at the
  same height across a row. Flag groups use 3:2 (N over C fits inside,
  height-limited); the boat signals group uses a tall frame such as 3:4.
  The frame ratio belongs to the group, not to each picture.
- Card text: name, what it means, and a "where" line only for entries whose
  meaning differs by place. A screen reader hears the card as one item; the
  picture is skipped, as on Hand signals.

### Page

- `ReferenceTopic.flags('flags-and-shapes', <a flag icon>)` with its title
  and subtitle, after Hand signals.
- Same frame as `HandSignalsPage`: pane header when embedded on desktop,
  app bar on a phone; an opening note (recognise them here, follow local
  rules and the lifeguards; beach flags differ by country); the four groups
  under headings; a closing line naming the sources and the artwork credit.
- The briefing-note box is shared with Hand signals rather than copied.

### Artwork

- Code flags, Alpha and the diver-down flag: public-domain artwork from
  Wikimedia Commons, converted to PNG (the app has no SVG support),
  credited in a licence file under `assets/licenses/` and registered on the
  licence page like the hand-signal illustrations.
- Beach flags: licensed artwork if Wikimedia has it; they are plain
  colours and divisions.
- Every asset is checked against the source's construction sheet (Alpha's
  swallowtail, November's 4 by 4 checks).

### Strings

All 12 locales, no English left in a translated file, no figure with a
unit in the copy (there are none to format). Flag letter names (Alpha,
Oscar) stay as the phonetic alphabet in every language.

## Testing

- Catalogue: every entry has an asset that exists, strings in every
  locale, and a "where" line exactly for the entries that need one.
- Card: a 3:2 flag is shown whole (not cropped) and a hand signal is still
  square; screen reader hears name, meaning and where as one item.
- Page: groups in order; note first; sources line last; phone and desktop;
  embedded versus standalone header.
- Dark mode: the flag backing stays light.
- German at text scale 2 with no overflow; Arabic right to left.
- Hand signals' existing tests still pass unchanged.

## Left to the builder

- Artwork for the ball-diamond-ball shape, the red-white-red lights and
  any beach flag. Look for licensed artwork first. Any picture not taken
  from a licensed source (a PNG the builder makes, or one drawn in code)
  is shown to the user before it is built in, since drawn art has been
  rejected before. That review is a planned stop, not a surprise.
- The exact wording of each meaning, kept short, from the named sources.
- The diver-down flag's source: find a named body (a US state statute or
  the USCG) rather than a blog.
- Icon for the topic row, and the key names, following the Hand signals
  pattern. `SignalCard(entry:)` and `kSignalCardMaxWidth` may stay as thin
  wrappers so Hand signals' tests pass unchanged.

## Shipping

#5864 is closed, so the PR needs a new issue for this topic, linked with
`Closes`, plus `Refs #5864`. Opening it is outward-facing and waits for
the user's go-ahead at PR time (designer's call).
