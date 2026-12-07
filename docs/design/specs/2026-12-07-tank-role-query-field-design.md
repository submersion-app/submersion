# Cylinder role in queries and logbook rules

## Why

A diver asked on the "How to tag dives automatically with logbook rules" wiki
page how to tag their Nitrox dives with a "Nitrox" dive type. The only gas
condition a rule can use today is a cylinder's oxygen (`tanks.o2`), and that
cannot tell back gas from a stage or deco bottle: an air dive with an EAN50
deco bottle matches `tanks.o2 > 21` too. Every dive cylinder already records
its role, so the query language only needs to expose it.

## Goal

A `role` field on the cylinder (`tanks`) entity of the query language, so a
condition can test a cylinder's role and its gas together:

```
tanks[role = backGas and o2 > 21]
tanks[role in [sidemountLeft, sidemountRight] and o2 > 21]
tanks[role = suitInflation]
```

Because logbook rules, the dive filter's query, saved queries and smart
collections all compile from the same registry, each one gains the field.

## Non-goals

- No dive-level "Nitrox" field and no grouped "main gas" field (considered,
  see Approaches).
- No new control in the dive filter's Refine sheet.
- No database change: `dive_tanks.tank_role` exists, non-null, default
  `backGas`.

## Approaches

1. **Plain `role` enum field on cylinders (chosen).** Exact, composes with
   every existing operator (`=`, `!=`, `in [...]`), smallest change. Twin and
   sidemount divers list several roles with `in [...]`.
2. Plain role plus a yes/no `mainGas` field (back gas, twin set, sidemount
   left or right, hydrotank). One recipe for every configuration, but the app
   would own a definition of "main gas" (CCR diluent?). Not chosen.
3. A dive-level "Nitrox" yes/no. Easiest to pick but fixes one definition of
   Nitrox and is the least flexible. Dropped.

## Design

- `tankQueryEntity` (`lib/features/dive_log/query/dive_child_query_entities.dart`)
  gains `QueryField(key: 'role', type: FieldType.enumName, sql: '{r}.tank_role',
  labelKey: 'query_tanks_role', enumValues: TankRole names in declaration order)`.
- It is not limited to breathing gas, so a suit inflation bottle is findable by role (the
  O2 and He fields leave it out because it holds no breathing gas; its role
  is still a fact about the dive).
- An empty or unknown role (a newer peer's) reads as back gas, the fallback
  `TankRole.fromName` and the tank configuration classifier use, so a cylinder
  the dive page shows as back gas matches `role = backGas`. The field compiles
  to `CASE WHEN tank_role IN (<known names>) THEN tank_role ELSE 'backGas' END`.
- The role is therefore never unset, so the field offers only `=`, `!=` and
  `in`: `tanks.role:none` and `tanks.role:any` are refused.
- Labels: `query_tanks_role` ("Role") in every ARB locale, and the value
  labeller in `app_query_labels.dart` maps the field's values through the
  existing `TankRoleDisplay.localizedName`, so the builder's value list shows
  translated role names. The Text tab suggests the stored names (`backGas`),
  which are what the parser reads.

## Follow-ups from review

- Text-tab completions inside a scoped group (`tanks[role = `) resolve
  against the group's entity, not the root, so the recipe gets role and
  cylinder field suggestions.
- The agent-access query-language resource states the scoped group syntax
  and lists the fields of subjects reached only through a relation
  (cylinders, weights, custom fields), so an agent can find `tanks.role`.

## Left to the builder

- Tests: the compiled query matches a back gas EAN32 dive and not an air dive
  with an EAN50 deco bottle for `tanks[role = backGas and o2 > 21]`; `in`
  over sidemount roles; the value labeller returns the localized name.
- The wiki recipe for Nitrox tagging is updated outside this repository once
  the release ships.
