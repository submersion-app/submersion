# CCR roles for computers that tag no diluent (issue #1801)

## Intent

#1752 ranks the gases of a sensorless CCR dive against each other, but only
after it takes out every gas the computer tagged as diluent or oxygen
(`dc_gasmix_t.usage`). That works when the parser tags the diluent. The audit
for #1801 found eight parsers that report CCR dives and tag no gas at all, so on
their dives the diluent is the leanest gas in the ranking and becomes
**Bailout**, and the real bottom bailout becomes **Stage**. This change finds
the diluent on those computers and ranks the gases they report with no tank
record. A tank record the computer linked to a gas, with no usage tag of its
own, now takes that gas's role too (Atomics lists every gas that way, and
Divesoft tags only its gas mixes); see "Linked tank records" below.

## Audit result

Every parser in the vendored fork that can report `DC_DIVEMODE_CCR`, read from
source (no dive fixtures exist for any of them except Shearwater):

| Parser | Tags diluent/oxygen on the gas mix? | Verdict |
| --- | --- | --- |
| `shearwater_predator_parser.c` | Yes, from the gas's diluent flag | Reliable (verified in #1752) |
| `divesoft_freedom_parser.c` | Yes, from the gas type (oxygen, diluent, other) | Reliable |
| `hw_ostc_parser.c` | Yes: in CC mode every header gas is a diluent, a bailout switch is open circuit | Reliable |
| `suunto_eonsteel_parser.c` | Yes, from the gas type name (Diluent, Oxygen, Primary) | Reliable |
| `halcyon_symbios_parser.c` | No; only its oxygen transmitter's tank record is tagged | Untagged (the issue's table had this wrong) |
| `mclean_extreme_parser.c` | No (hardcoded `DC_USAGE_NONE`) | Untagged; fixed in the parser (below) |
| `atomics_cobalt_parser.c` | No | Untagged |
| `deepsix_excursion_parser.c` | No | Untagged |
| `diverite_nitekq_parser.c` | No | Untagged |
| `divesystem_idive_parser.c` | No | Untagged |
| `oceanic_atom2_parser.c` (DSX) | No | Untagged |
| `suunto_d9_parser.c` (DX) | No | Untagged |

`mares_iconhd_parser.c` reports SCR only, which is out of scope. The audit is
recorded in `docs/design/findings/2026-12-05-ccr-gas-usage-audit.md`.

## Goals

- On a CCR dive where the computer tags no gas as diluent, identify the
  diluent and rank only the remaining gases as #1752 does.
- McLean Extreme tags its own diluent, because its data says which gas was on
  the loop.

## Non-goals and anti-goals

- No change to the #1752 rules themselves (bailout, deco, stage thresholds).
- No change for parsers that do tag a diluent, except where they report a
  linked, untagged tank record (Divesoft Freedom): those cylinders take their
  gas's role, decided in review (see "Linked tank records").
- No SCR handling (tracked separately).
- No migration or backfill. New downloads get the new roles. A re-parse
  keeps a stored role it cannot tell from one the diver chose, and the old
  ranking's Bailout on a diluent is one of those, so existing dives keep their
  cylinder roles; the dive's diluent field is recomputed. With the diver's
  switch to omit unused open-circuit gases on, a re-parse also applies the
  #3668 cleanup to these dives, which it skipped while no diluent was known:
  a never-breathed bailout gas's row that the importer wrote is removed, and
  one the diver edited is kept.
- Never label a gas Diluent on a guess when nothing points to it (see the
  multi-gas case below).

## Approaches considered

1. **App fallback plus a McLean parser patch (chosen).** One vendor-agnostic
   rule in the resolver covers all eight parsers at once; McLean additionally
   gets correct tags at the source, because each sample carries an on-the-loop
   flag.
2. App fallback only. Covers everything, but leaves McLean on an inference when
   its data states the answer outright.
3. Turn the ranking off for untagged dives (the issue's suggestion). Safe but
   unhelpful: nothing is ever labelled Diluent.
4. Patch each parser. Needs per-format research with no real dives to check
   against; too slow and too risky for formats we cannot test.

## Design

### App fallback (`parsed_tank_resolver.dart`)

A CCR dive (`diveMode == 'ccr'`) where no gas mix has `usage == 2` gets an
**inferred diluent**:

1. The gas logged on the dive's first sample: a rebreather dive starts on the
   loop, so the starting gas is the diluent. A gas the samples first name later
   in the dive is a switch, not the starting gas: a parser that logs a gas only
   at a switch would otherwise make the bailout the diluent. A sample whose
   gas index names no gas mix is a bad value and is skipped; a sample with no
   gas at all (a null index) before the first named gas means the dive did not
   start on a named gas.
2. Otherwise, with exactly one gas mix, that gas (a CCR dive with one gas has
   only its diluent).
3. With several gas mixes and no gas on the first sample there is nothing to
   go on, so no gas is inferred and the untagged gases keep the old single-threshold
   heuristic (Back Gas, or Deco at 41% O2 and up) instead of the ranking, which
   would otherwise call the diluent Bailout.

The inferred diluent is applied once, at the resolver's entry points
(`resolveParsedTanks`, `resolveGasSwitches`, `sensorlessTankRole`), by treating
that gas mix as if the computer had tagged it `usage == 2`. Everything
downstream then reads it like a real tag: the gas becomes Diluent, the rest go
through the #1752 ranking, the dive's diluent field (#1879) is filled, and the
unused-bailout skip (#3668) applies, with one exception below.

A transmitter tank record with no usage tag that the computer linked to the
inferred diluent gets the Diluent role too. One that holds it only because its
pressure fell while the diluent was active does not: an unused bailout bottle
cools on the loop too, and Halcyon reports its bailout transmitters with no tag
and no link. On a dive with such a pressure-only transmitter the inferred
diluent does not switch on the unused-bailout skip either, so the bailout gas
that transmitter really holds is never dropped as unused (decided in review).
A tank with its own usage tag keeps it. When a pressure-only transmitter is
credited the inferred diluent's gas (DiveSystem iDive reports its tank record
that way too), it keeps the open-circuit threshold role, so no cylinder is
Diluent and the dive's diluent field stays empty; the other gases are still
ranked.

### Linked tank records

A tank record with no usage tag of its own that the computer linked to a gas
holds that gas, so it takes the role the gas would get with no tank record:
the gas mix's tag (oxygen, diluent, or an inferred diluent) and, on a CCR
dive, the bailout ranking. Before, such a record always took the open-circuit
threshold, whatever the gas's tag, so a Divesoft Freedom CCR dive with
transmitters got its diluent cylinder as Back Gas and its oxygen cylinder as
Deco, and an Atomics CCR dive got its bottom bailout as Back Gas. A record
with its own usage tag keeps it, a record placed only by its pressure
falling keeps the threshold (as above), and open-circuit dives resolve as
before. Decided in review: it changes Divesoft, a parser that tags its
diluent, which the first version of this design ruled out. New downloads
only, as above.

### McLean Extreme parser patch (fork)

`mclean_extreme_parser.c` already walks the samples to build its gas list, and
each sample's flags carry `ccr` (bit 0x80). The patch remembers, per gas, whether
any sample breathed it on the loop, and `DC_FIELD_GASMIX` reports
`DC_USAGE_DILUENT` for those gases and `DC_USAGE_NONE` for the rest. A diluent
breathed open circuit for a while is still the diluent cylinder, so "any loop
sample" decides. On an OC, TEC or gauge dive no sample has the flag and nothing
changes.

The patch lands on the fork's `submersion-patches` branch by PR, is mirrored as
`packages/libdivecomputer_plugin/patches/0013-mclean-extreme-diluent-usage.patch`,
and the app's submodule pointer moves forward to it. A native test builds a
McLean record by hand and checks the tags.

## Testing

- Resolver unit tests: untagged CCR dive with diluent plus bailouts (diluent
  first breathed), single-gas dive with no samples, multi-gas dive with no
  sample gas (threshold fallback), a tagged parser unchanged, an OC dive
  unchanged, an untagged transmitter holding the inferred diluent, and
  `sensorlessTankRole` agreeing with `resolveParsedTanks`.
- Native C test for the McLean patch.

## Left to the builder

- Where exactly the inference helper lives within the resolver file (the file
  is 769 lines, so it may need its own part file to stay under 800).
