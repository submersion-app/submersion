# Setting to stop suggesting a regulator for a new tank

## Why

A diver on ScubaBoard (thread "Submersion - free, open-source dive log app",
post #789) owns 7 cylinders and 5 regulators and swaps them often. Choosing a
cylinder size in the tank editor fills in the regulator last used with that
size, which for them is usually the wrong one. They want the field left empty
so it reminds them to pick the right regulator.

Retiring a regulator does not stop the suggestion today:
`EquipmentRepository.getLastRegulatorsForPreset` takes the newest tank of that
preset that names a regulator still in the kit, so it falls back to an older
dive's regulator.

## Goals

- A per-diver switch, "Suggest regulator from last dive", that turns the
  prefill off. With it off, choosing a cylinder size leaves the regulator
  field as it was (empty on a new tank).
- On by default: nothing changes for existing divers until they turn it off.
- Synced with the rest of the diver's settings, so one change covers every
  device.

## Non-goals

- Changing the fallback to an older in-kit regulator (decided: keep it).
- A shortcut in the tank editor to turn the setting off (considered, dropped).
- Changing the other ways a regulator reaches a tank (a regulator picked by
  hand, a cylinder scan or a "My cylinders" pick, imports, dive computer
  downloads). Only the preset prefill is affected; none of the others
  suggests a regulator today.

## Approaches

1. **Synced diver setting (picked).** A new `diver_settings` column, toggled
   from Cylinder Presets > Default Cylinder (`TankPresetsPage`), next to
   "Also apply to imported dives". Follows the diver across devices; costs a migration rung, sync
   serializer and conflict catalogue entries, and strings in every locale.
2. **Device-only preference.** No schema change, but every device needs its
   own toggle, and moving a device preference into synced settings later is
   a known trap here. Dropped.
3. **Approach 1 plus a "Don't suggest regulators" link under a suggested
   regulator in the tank editor.** Easier to find, but one more line on an
   already dense editor. Dropped by the maintainer.

## Design

- **Storage:** `diver_settings.suggest_regulator_from_last_dive INTEGER NOT
  NULL DEFAULT 1`, added by a new migration rung; Drift column
  `suggestRegulatorFromLastDive` with `withDefault(true)`. No backfill: the
  column default is the current behaviour.
- **Settings model:** `AppSettings.suggestRegulatorFromLastDive` (default
  `true`), `copyWith`, repository read and write, a
  `setSuggestRegulatorFromLastDive` setter on the settings notifier, a sync
  serializer default, and a conflict catalogue field with its label.
- **UI:** a `SwitchListTile` in Cylinder Presets > Default Cylinder
  (`TankPresetsPage`), under "Also apply to imported dives". Title "Suggest regulator from last dive";
  subtitle along the lines of "Choosing a cylinder size fills in the
  regulator used with it on your last dive".
- **Behaviour:** `_TankEditorState._prefillRegulatorFor` returns before the
  lookup when the setting is off. The check sits in the editor, not in the
  repository query, so the query stays a plain "last used" lookup.

## Left to the builder

- Exact subtitle wording and translations for every locale.
- The migration rung number (the next free one at build time).
