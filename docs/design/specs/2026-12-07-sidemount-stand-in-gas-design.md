# Sidemount with a stand-in gas: design

Date: 2026-12-07. Release: v1.8.8.

## Why

Some air-integrated computers have no sidemount mode. The Scubapro Galileo G2
HUD is the case that prompted this (its wrist sibling, the G2, has one), and
the reporter says other older computers share the gap. A sidemount diver on
such a computer works around it by giving the two transmitters two different
gases: Air on transmitter 1 (T1) and a stand-in such as EAN20 or EAN22 on
transmitter 2 (T2). They then "switch gas" on the computer every time they
change cylinders, so the computer follows the pressure of the cylinder in the
diver's mouth.

The reporter asked whether Submersion can recognise this and put the dive
data right afterwards.

### How such a dive arrives today

- libdivecomputer's Uwatec parser ties each cylinder to one gas slot (pressure
  sample tank id equals gas index) and logs no transmitter serial. The dive
  arrives as two cylinders, Air and EAN22. Both get the Back Gas role from
  `openCircuitGasRole` (O2 under 41%).
- The computer's logged gas switches already point at the right cylinder at
  the right time. The timing of each cylinder change is correct.
- Two things are wrong:
  - **The gas on cylinder 2.** EAN22 feeds deco and tissue loading, CNS and
    OTU, the MOD and gas checks, gas labels, and nitrox counts in Insights.
  - **The roles.** Both cylinders are Back Gas, so the tank configuration
    classifier and Insights count the dive as two back-gas cylinders, not as
    sidemount.
- If the diver forgets to switch on the computer, the existing
  missing-gas-switch detector (#165, #4335) already finds cylinder changes from
  the pressure falls. This feature does not change that.
- Cylinder configurations that name their transmitter (open PR #5326, issue
  #5323) match on transmitter serials, which Uwatec does not log. They cannot
  recognise these dives.

How often this comes up: only a few divers (sidemount on a HUD or an older
computer), but for each of them it is every dive.

## Goals

- A diver can tell Submersion, once per computer, that this computer logs
  sidemount dives with a stand-in gas.
- Every later download and re-parse from that computer turns a qualifying dive
  into the sidemount dive it was: both cylinders carry the real gas, and the
  cylinders are Sidemount Left and Sidemount Right.
- Dives already in the log from that computer can be fixed in one step.
- A single dive from anywhere (a file import, a dive from a computer without
  the setting) can be fixed from its cylinders card.

## Non-goals

- Detecting sidemount with no setting (a heuristic suggestion). Eric turned
  that kind of guessing down for twin sets (#3374).
- Inferring cylinder changes from pressure. The existing detector already
  does it, and the computer's own switches are kept as they are.
- Any change to libdivecomputer or to what the parser reports.
- A new bulk-edit operation. Bulk edit can already set the gas on every
  cylinder and set roles by position (#4412).
- Cylinder configurations or the transmitter registry. The setting belongs to
  the computer.

## Anti-goals (a failure even if it works)

- Overwriting a real second gas. Air with EAN50 is a deco dive, and it must
  never become Air with Air.
- Overwriting a value the diver set by hand.
- Writing EAN22 and then rewriting it, so each re-parse churns the change log
  and sync stamps, or a corrected gas later reads as a hand edit.

## The rule

A dive **qualifies** when, among the cylinders this computer reported, there
are exactly two breathing open-circuit cylinders with transmitter readings
whose mixes are **close** (a gas the computer lists with no readings, such as
an unused third gas, neither blocks the pair nor joins it; final review I1):
O2 within 3 percentage points of each other, and helium within 3 points. This
is the builder's call, settled here: it covers Air with EAN20, EAN22 or EAN23,
and EAN32 with EAN30 or EAN34. It never covers Air with EAN50 or with any real
deco gas.

The tolerance is a named constant, `kStandInGasMaxDifferencePct = 3.0`, kept
apart from `sameGasTolerancePct` (0.5), which means something else.

- A rebreather dive (CCR or SCR) never qualifies.
- A dive with one cylinder, or with three or more breathing cylinders from this
  computer, does not qualify. A diver with a real stage as well as the
  sidemount pair is out of scope for the automatic path. The dive action can
  still be used on such a dive (see below).
- Transmitter numbers are the computer's tank slots: Transmitter 1 is the
  parsed tank with index 0 (`sourceTankIndex` 0 on a stored row), Transmitter 2
  is index 1. A qualifying pair must be slots 0 and 1.
- Both cylinders must carry transmitter readings from the computer (a
  pressure series, or a start or end pressure it reported). A dive where T2's
  gas was configured but its transmitter never reported, such as a
  single-cylinder dive with the same computer, does not qualify, so no phantom
  Sidemount Right cylinder appears. (Builder's call, from the review.)
- Identical mixes qualify. A computer that allows two equal gases may log a
  sidemount dive as Air and Air; the gas step then changes nothing and only the
  roles are set. The setting is the diver's own statement that this computer
  logs sidemount dives, so no guess is involved. (Builder's call, from the
  review.)

On a qualifying dive:

1. The **stand-in** cylinder (the slot the setting does not name as the real
   gas) takes the **real** cylinder's O2 and helium.
2. The cylinder on the slot the setting names as left becomes
   `TankRole.sidemountLeft`, and the other `TankRole.sidemountRight`. Both get
   a new role source, `TankRoleSource.sidemountStandIn`, stored by name in
   `dive_tanks.role_source` like `transmitterName`. It says the role came from
   this rule and not from the diver, so a re-parse may set it again or take it
   away (see Re-parse below). An older build reads the unknown name as no
   source, which it treats as the diver's own role: safe. (Builder's call,
   from the review.)
3. Nothing else changes: pressures, pressure series, serials, sizes, names,
   gas switches and their times stay exactly as the computer logged them.

After this, the logged switches move between two cylinders of one gas. Deco,
CNS, OTU, SAC per cylinder, gas use and Insights all follow from the corrected
cylinders through the code that reads them today.

## The setting

Stored on the computer record, so it syncs between devices and belongs to that
computer for every diver who uses it. Three new columns on `dive_computers`
(one schema rung, v425 after main took 422 to 424; renumber if main moves):

| Column | Type | Meaning |
| --- | --- | --- |
| `sidemount_stand_in` | bool, default false | The setting is on |
| `stand_in_real_slot` | int, default 0 | Which transmitter carries the real gas: 0 is T1, 1 is T2 |
| `stand_in_left_slot` | int, default 0 | Which transmitter's cylinder is on the left: 0 is T1, 1 is T2 |

Defaults: real gas on T1, T1 on the left, matching the reporter's setup.

### On the computer's page

A new card on the dive computer's gear page, beside the auto-download and
clock sync cards, edited under the page's lock and saved with its Save, as the
other computer settings are (#4527):

```
Sidemount with a stand-in gas                     [ On ]
For a computer with no sidemount mode. On a dive with two
close mixes, the other cylinder takes the real gas.
  Real gas is on            [ Transmitter 1 v ]
  Transmitter 1 is          [ Left          v ]
  [ Apply to past dives ]
```

The two picks show only while the switch is on. The card shows for every
saved computer: there is no reliable list of models without a sidemount mode.

## Where the rule runs

One pure domain function holds the rule. It takes the cylinders and the
setting, and returns the per-cylinder changes (gas and role) or nothing when
the dive does not qualify. It is called from four places.

1. **Download.** In `DiveImportService`, on the parsed tanks, after
   `applyTransmitterRegistry`, before the rows are written, on two download
   paths (the third, a planned dive's attach, is left out: see the final
   review note below): a new dive (`_importNewDive`), and a download onto a
   dive already in the log (`_updateExistingDive`, replace and re-download).
   As first designed, also a
   download attached to a planned dive (`attachToPlannedDive`). The sidemount
   roles win over a role the registry stamped, because the computer setting is
   the more specific statement about this dive. A size, label or gear link the
   registry set is kept.
   - **Final review (C1):** on a download onto a dive already in the log,
     the stored cylinders are fixed after the switches are linked, with the
     sweep's rule for that one dive inside the download's History entry. A
     download attached to a planned dive is left as the computer logged it:
     the plan's cylinders are merged by mix and carry no transmitter slot, so
     a re-parse or the cylinders card fixes such a dive.
   - **Switch linking on an existing dive.** A new dive links each gas switch
     to its cylinder by parsed index. A download onto an existing dive links by
     gas mix (`tankIdByGas` in `DiveComputerRepositoryImpl.importProfile`),
     which would put every switch on one cylinder once both hold the same gas.
     That path must link a switch first to the stored cylinder with the same
     `sourceTankIndex` (this computer's), and fall back to the mix only when
     there is none. That keeps the anti-goal "switches stay as logged" true
     for re-downloads. (Builder's call, from the review.)
2. **Re-parse.** In `ReparseService`, on the freshly parsed tanks, before they
   are compared with and written over the stored rows. A re-parse then produces
   the corrected gas directly, so it is never compared against EAN22 and never
   reads as a hand edit. The existing hand-set rules (v418 `handSetFields`,
   #5057) still decide whether a value the diver set by hand stays. For roles:
   - Setting on, dive qualifies: both cylinders take the sidemount roles and
     `sidemountStandIn` source, replacing a stored role whose source is null
     only when that role is the parser's O2 guess (`openCircuitGasRole`) or
     already `sidemountStandIn`. A role the diver chose stays. This makes a
     dive downloaded before the setting was turned on come out whole on
     re-parse: Air Left and Air Right, not Air Back Gas and Air Right.
   - Setting off, or the dive no longer qualifies: a cylinder whose role source
     is `sidemountStandIn` takes the parser's role again, and its source is
     cleared. The gas, being computer-owned and not hand-set, goes back to
     what the computer logged. The dive returns whole to the computer's
     version, never to Air Left with EAN22 Right.
3. **Past dives (the sweep).** Turning the setting on and saving the page
   offers once: "Fix 38 past dives from this computer?" The count is the
   qualifying dives. "Apply to past dives" under the setting offers the same
   later. The sweep:
   - reads the stored cylinders this computer reported, mapped to slots by
     `sourceTankIndex` (null means the same as `tankOrder`, as today),
     leaving out a row a reassignment left without a parsed tank, a cylinder
     the diver added on a dive whose computer rows are attributed, and a
     cylinder another computer owns (`sharedComputerIds`, whose source
     index is that computer's) (final review I2);
   - never writes a field marked hand-set on that cylinder;
   - writes each cylinder's own update and marks the cylinders and their
     dives pending set-wise, as the bulk gas-mix writer does, so every dive
     is restamped for sync and the change log records it, with one History
     entry for the sweep that Undo reverts;
   - does not mark anything hand-set, because a later re-parse applies the
     same rule while the setting is on.
4. **One dive (the dive action).** A "Make sidemount pair" action on the
   dive's cylinders card. It is offered when the dive's breathing open-circuit
   cylinders contain exactly one pair with close mixes, and that pair is not
   already a sidemount pair on one gas. This one works on any dive, including
   file imports and dives with a third cylinder (the third is left alone).
   - It opens a small sheet with the same two picks, "Real gas is on" and
     "Left cylinder". The picks name the two cylinders as the cylinders card
     shows them (their names, in card order), not transmitter slots, because a
     file import or a third cylinder means the pair need not be slots 0 and 1.
   - Defaults: when both cylinders are the dive computer's slots 0 and 1 and
     that computer has the setting, its picks map through `sourceTankIndex`.
     Otherwise the first of the two on the card holds the real gas and is
     on the left.
   - It writes like the diver's own edit, within the dive page's editing
     sitting. The gas it changes is marked hand-set with the existing
     `CylinderHandSetField.gasMix` key, so a later re-parse keeps it. The
     roles are written with no role source, which is how a role the diver
     chose is stored and kept on re-parse today. No new hand-set key is
     needed. (Builder's call, from the review.)

### Turning the setting off

New downloads keep the computer's gases and roles again. Dives the sweep or a
download fixed stay as they are until they are re-parsed. A re-parse then
returns them whole to the computer's version (see Re-parse above). Dives fixed
with the dive action keep the fix, because it is the diver's own edit. No
automatic undo.

### Dives from two computers

On a consolidated dive, the rule looks only at the cylinders the setting's
computer reported (matched by `computerId`). A cylinder another computer owns
that this one also logged (`sharedComputerIds`) is left out of the sweep,
since its source index is the other computer's (final review I2).

## Things the builder must check

- The gas-switch efficiency analysis (late or missed switch rows) and the
  planner-style checks must produce nothing for a switch between two cylinders
  of one gas.
- The tank configuration classifier and Insights read the two cylinders as a
  sidemount pair once the roles are set.
- Every reader of `TankRoleSource` handles the new `sidemountStandIn` value.
  Today's readers assume `transmitterName` is the only source (the
  "unconfirmed role" wording, the transmitter registry's claim rules); a
  sidemount role is not unconfirmed and must not read as one.
- The rule runs before the unused open-circuit gas cleanup
  (`unused_oc_gas_cleanup.dart`) can drop the stand-in cylinder, or the cleanup
  leaves a qualifying pair alone. Either order must end with both cylinders on
  a qualifying dive.
- `dive_computers` is synced and merged: the new columns need the sync
  serializer, the conflicts catalogue (`equipment_fields.dart`, beside
  `autoDownloadDisabled`), the merge rules for two computer records
  (`dive_computer_merge_rules.dart`: on wins, and the record with the setting
  on supplies its two picks), the agent-access documents and column notes, and
  a `beforeOpen` backstop, following the checklist in the database split
  notes.
- New strings in all 12 locales, including the Arabic plural forms for the
  sweep's dive count.
- The user guide gets a short section on sidemount with a computer that has no
  sidemount mode.

## Approaches considered

1. **Fix the parsed cylinders before they are written (chosen).** One pure
   function, called by download, re-parse, the sweep and the dive action. Four
   call sites, but a re-parse produces the corrected values directly, nothing
   is written twice, and nothing reads as a hand edit.
2. **Rewrite after writing.** One service fixes stored cylinders after any
   write. One code path, but every download writes EAN22 and then overwrites
   it (two change-log entries, an extra sync stamp), and each re-parse puts
   EAN22 back before the fix runs again, in conflict with how hand-set values
   are kept. Rejected.
3. **Hang it on the transmitter registry.** A per-channel "this gas is a
   stand-in" flag on registry entries. It reuses the registry screen, but it
   is not the computer setting Eric chose, a rule about a pair does not fit
   one transmitter's entry, and PR #5326 is reworking that matcher. Rejected.

## Decided with Eric (2026-12-07)

- Automation: a setting on the computer applied at download and re-parse, not
  a one-tap fix only and not a heuristic suggestion.
- The setting has a switch plus two picks: which transmitter carries the real
  gas, and which side transmitter 1 is on (option B).
- Past dives: a sweep offered when the setting is turned on, with an "Apply to
  past dives" button kept under it, plus a per-dive action on the cylinders
  card. No new bulk-edit operation.
- Approach 1.

## Left to the builder

- Names of the function, card, sheet and providers.
- Exact wording of the card, sheet and sweep prompt, within the meaning above.
- Where on the cylinders card the action sits (its overflow menu or a row
  action), following the card's existing actions.
- Test layout, following TDD.
