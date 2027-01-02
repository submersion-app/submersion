# Gas blender hub

Issue #6157.

Status: approved 2026-12-25.

## Why

The trimix blender sat among the gas calculators, which answer what a gas does
on a dive. Filling a cylinder is a different job, and three common fills had no
calculator: partial-pressure nitrox, topping up a part-filled cylinder with one
gas, and transfilling from a storage cylinder.

## What

A Planning card "Gas blender" beside "Gas Calculators", with four calculators:

| id | Calculator | Answers |
| --- | --- | --- |
| `trimix` | Trimix blender (moved, unchanged) | Fill procedure, billing, invoices |
| `nitrox` | Nitrox blender | From a start and an end state: how much oxygen, then how much air; MOD; drain hint |
| `top-up` | Top-up | The mix after adding one gas up to a pressure |
| `transfill` | Transfill | End pressures and mix after gas flows over |

## Decisions

- **One gas model for all four.** Real-gas model, fill temperature and settled
  temperature come from the Trimix Mixer settings, so the same cylinder never
  gets two answers. The settings button is on every calculator. The trimix
  blender's opens the whole page, the others' only the settings they use, and
  the page says which settings are shared.
- **The nitrox blender mixes oxygen and air only.** Its form is a start and an
  end, and the result is the two amounts. Other top-up gases belong to the
  trimix blender. Its icon is a cylinder with a contents band that reads
  EAN, the way nitrox cylinders are marked. The trimix blender's reads Tx,
  and the hub shows O2, N2 and He in a cycle of arrows.
- **Transfill uses the settled temperature only.** How warm the receiving
  cylinder gets depends on the fill rate, which nobody enters. The info sheet
  says that it reads higher right after filling.
- **Transfill balances amounts, not pressures.** Volume times molar density is
  conserved, and the storage cylinder keeps its mix because gas only flows out
  of it. Trimix is allowed on both sides.
- **The hypoxic, MOD and oxygen limits are the app's existing ones.** Cylinders
  come from the diver's own gear and the tank presets. No new lists.
- **Notices inform, they never block.** Over working pressure, not breathable at
  the surface, oxygen-clean cylinder, analyze the mix. The working pressure is
  held against the highest gauge reading, which for a warm fill is the one to
  stop at rather than the settled one.
- **Helium a cylinder came with stays until it is set to zero.** The nitrox
  blender shows a He field for such a cylinder and refuses the blend. Editing
  the oxygen share or removing the cylinder does not clear it.
- **Inputs of the three new calculators live in memory**, like those of the
  other gas calculators. Only the trimix blender's settings are stored.
- **Stored navigation shortcuts keep working.** `gas-blender` stays the id of
  the trimix blender; the hub is `gas-blender-hub`. The old locations under
  `/planning/gas-calculators/blender` and `?calc=blender` redirect.

## Out of scope

Continuous blending, cascades of several storage cylinders, and billing outside
the trimix blender.
