# Which CCR parsers tag the diluent (issue #1801)

#1752 trusts `dc_gasmix_t.usage` to find the diluent and oxygen on a CCR dive
and ranks every untagged gas as a bailout candidate. This audit checks every
parser in the vendored fork (`packages/libdivecomputer_plugin/third_party/libdivecomputer`,
gitlink `ce20623` before this work) that can report `DC_DIVEMODE_CCR`.

## Method

`grep -l "DC_DIVEMODE_CCR"` over `src/` found 13 parsers; each one's
`DC_FIELD_GASMIX` case and gas bookkeeping was read. No raw dive exists in the
repo for any of them except Shearwater, so the verdicts come from the source.
`mares_iconhd_parser.c` reports SCR only (`DC_DIVEMODE_SCR`) and is out of scope.

## Result

| Parser | Where usage is set | Verdict |
| --- | --- | --- |
| `shearwater_predator_parser.c` | `DC_FIELD_GASMIX` from the gas's diluent flag (:826); tank records too (:553, :598, :845) | Reliable (verified in #1752) |
| `divesoft_freedom_parser.c` | `DC_FIELD_GASMIX` from the gas type: OXYGEN, DILUENT, else none (:801-808) | Reliable |
| `hw_ostc_parser.c` | `DC_FIELD_GASMIX` from `gasmix.diluent` (:560). In CC mode every header gas is a diluent (:340, :368) and a gas added by a bailout switch is not (:1023, :1216) | Reliable; OC models never set it, since `hw_ostc_is_ccr` is false |
| `suunto_eonsteel_parser.c` | `add_gas_type` from the gas type name: Diluent, Oxygen, Primary (:1175, :1177) | Reliable |
| `halcyon_symbios_parser.c` | Gas mixes hardcode `DC_USAGE_NONE` (:268); only the oxygen transmitter's tank record is tagged (:597) | Untagged (the issue's starting table had this wrong) |
| `mclean_extreme_parser.c` | Hardcoded `DC_USAGE_NONE` | Untagged before this work; now patched (below) |
| `atomics_cobalt_parser.c` | Hardcoded `DC_USAGE_NONE` (:151) | Untagged |
| `deepsix_excursion_parser.c` | Hardcoded `DC_USAGE_NONE` (:307) | Untagged |
| `diverite_nitekq_parser.c` | Hardcoded `DC_USAGE_NONE` (:155) | Untagged |
| `divesystem_idive_parser.c` | Hardcoded `DC_USAGE_NONE` (:294) | Untagged |
| `oceanic_atom2_parser.c` (DSX only) | Hardcoded `DC_USAGE_NONE` (:582) | Untagged |
| `suunto_d9_parser.c` (DX) | Hardcoded `DC_USAGE_NONE` (:368) | Untagged |

None of the reliable parsers depends on a tank or transmitter record to tag a
gas mix, so #1752's gas-mix path is reached for the right reason on all of them.

## What was done

- **App fallback** (`parsed_tank_resolver_ccr_diluent.dart`): on a CCR dive
  where no gas mix is tagged diluent, the gas logged on the dive's first sample
  is the diluent, or the only gas when there is one. With several gases and no
  gas on the first sample, nothing is inferred and the untagged gases keep the
  open-circuit threshold instead of the ranking. Atomics Cobalt, Dive Rite
  NiTek Q, DiveSystem iDive, Oceanic DSX and the Suunto D9 family name a gas
  on the first sample, so the fallback finds their diluent. Halcyon Symbios
  names a gas only in a gas-switch, gas-transmitter or repeated gas-config
  record, so it gets the inference only when its log opens with one; no
  Halcyon log here shows the record order. Deep Six Excursion names a gas only
  in a gas-change event (`deepsix_excursion_parser.c:681`), so its dives get
  no inference and keep the threshold roles.
- **Linked tank records:** an untagged tank record the computer linked to a
  gas now takes that gas's role, the gas mix's tag and on CCR the ranking.
  Atomics Cobalt lists every gas as a linked tank record, and Divesoft Freedom
  links tank i to gas i and tags only gas mixes; both took the open-circuit
  threshold before, so Divesoft's diluent and oxygen cylinders came out Back
  Gas and Deco. An untagged, unlinked tank record (DiveSystem iDive, Halcyon
  bailout transmitters) credited the diluent's gas still keeps a threshold
  role, so such a dive can end with no Diluent cylinder.
- **McLean Extreme** (fork PR submersion-app/libdivecomputer#8, patch
  `0013-mclean-extreme-diluent-usage.patch`): each sample's flag byte carries
  an on-the-loop bit (0x80), so a gas breathed on the loop in any sample is now
  reported as `DC_USAGE_DILUENT`. Pinned by `test_mclean_extreme_diluent_usage.c`.

## Left open

The other untagged formats were not patched: none has a test dive, and their
binary formats were not researched for a diluent or on-the-loop flag. A parser
patch for any of them needs that research and a real dive from that computer
first; until then the app fallback covers them.
