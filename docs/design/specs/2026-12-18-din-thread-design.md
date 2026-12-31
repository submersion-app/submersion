# DIN thread on regulators and first stages (issue #5808)

## Why

`connection` offers only DIN and Yoke, but DIN covers threads that do not fit
each other (EN 144-3): G 5/8" for air at 200 bar (5 threads) or 300 bar
(7 threads), and M26x2 for nitrox and oxygen above 21% O2. A diver with stage
regulators for EAN50 and O2 cannot record which first stages are M26 and which
are G 5/8, which is what decides the cylinder a regulator fits.

## Goals

- A new choice attribute, **DIN thread** (`din_thread`), with options
  `g58_200` (G 5/8", 200 bar), `g58_300` (G 5/8", 300 bar) and `m26x2`
  (M26x2, EN 144-3). Empty means not recorded.
- On regulator and first stage, the two types that carry `connection`, placed
  directly after it.
- Shown and kept only while `connection` is `din`.

## Non-goals

- A list column for the thread (columns are a fixed `EquipmentField` list;
  connection has none either).
- The hint when a G 5/8" first stage meets gas above 21% O2.
- Describing a cylinder valve's outlet with the same choice.
- Moving set values to the first stage part: that is #5807, which should add
  `din_thread` to the keys it moves when it lands.

## Anti-goals

- No stored record may say "Yoke" (or no connection) together with a DIN
  thread, whichever path wrote it.
- Existing `connection` values and saved Connection filters stay valid
  untouched: no migration.

## Approaches considered

- **A. Dependency declared in the catalog, enforced at save (chosen).**
  `EquipmentAttributeDef` gains an optional `shownWhen` (a parent key and the
  parent value it requires). The editor and the detail page read it, and
  `saveAttributes` drops any attribute whose condition is unmet, so the rule
  holds for the editor, imports and catalogue records alike. A later cylinder
  valve thread is one more declaration.
- **B. Editor-only special case.** Less code, but imports and catalogue
  records could still store a contradiction, and the detail page would need
  its own copy of the check.
- **C. Fold the threads into `connection`.** No dependency to manage, but
  every stored `din` and every saved Connection filter would need migrating;
  the issue rules it out.

## Behaviour (decided)

- **Editor:** the DIN thread dropdown appears only while the Connection being
  edited is DIN. Switching to Yoke or clearing Connection hides it; switching
  back to DIN before saving shows the value still there.
- **Save:** on save, a DIN thread whose Connection is not DIN is dropped
  (decided by the diver: clear on save, not keep hidden). Enforced in
  `EquipmentRepositoryImpl.saveAttributes` through one domain function, so
  every full save path obeys it.
- **Detail page:** the DIN thread row shows under Connection only when
  Connection is DIN (defensive; the save rule means the other case should not
  be stored).

## Builder's calls (mine, open to correction)

- Option order: G 5/8" 200 bar, G 5/8" 300 bar, M26x2.
- English labels: "DIN thread"; "G 5/8\", 200 bar"; "G 5/8\", 300 bar";
  "M26×2 (nitrox/O2)". Translated in all 11 locales.
- Filters: the equipment and dive filters build their chips from the catalog,
  so DIN thread chips appear for regulator and first stage with no widget
  change. They stay visible regardless of the Connection chips: a thread chip
  already implies DIN.
- Catalogue records (#5145): `din_thread` becomes an offerable key, and the
  catalogue keys fixture is regenerated. A record that gives a thread must
  also give `connection: din`, or the save rule drops the thread.
- Sync: rows arriving by sync are written as sent; the sending device already
  enforced the rule.
- CSV export and import, the agent write rules and the query name index pick
  the key up from the catalog; the plan checks each.
