# Cylinder Role Query Field Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `role` enum field to the query language's cylinder (`tanks`) entity, so rules and queries can write `tanks[role = backGas and o2 > 21]`.

**Architecture:** One `QueryField` on `tankQueryEntity` reading `dive_tanks.tank_role`; a label key in every ARB locale; one `case` in the app's value labeller mapping role names through `TankRoleDisplay.localizedName`. Every consumer (rules, dive filter query, saved queries) reads the shared registry, so nothing else changes.

**Tech Stack:** Flutter, Drift (SQLite), the in-house query compiler (`lib/core/query`).

**Spec:** `docs/design/specs/2026-12-07-tank-role-query-field-design.md` (issue #5495)

## Global Constraints

- No database change; no breathing-gas CASE (a suit inflation bottle is findable by role). Changed in review round 1: an empty or unknown role reads as back gas, like `TankRole.fromName`, so the field compiles to `CASE WHEN tank_role IN (<known names>) THEN tank_role ELSE 'backGas' END` with `emptySql: '0'`.
- Enum values: `TankRole.values` names, in declaration order.
- Label key `query_tanks_role`; text per locale copied from `diveLog_tank_label_role` (en Role, de Rolle, es Función, fr Rôle, it Ruolo, nl Rol, pt Função, hu Szerep, he תפקיד, ar الدور, ja 役割, zh 角色), with `"@query_tanks_role": {"description": "Field label in the query builder"}` in app_en.arb.
- Run only the test files this plan touches, by path.

## Review Focus

1. A dive with air back gas and an EAN50 deco bottle must NOT match `tanks[role = backGas and o2 > 21]` (both conditions on one row). Pinned in Task 1.
2. A suit inflation bottle is findable by role though its O2 is ignored: `tanks[role = suitInflation]` matches the argon dive. Pinned in Task 1.
3. `in [...]` over two roles (sidemount) works. Pinned in Task 1.
4. A role name unknown to this build shows as its raw name in the builder, not a crash. Pinned in Task 2.
5. The text parser accepts `role` inside `tanks[...]` and validates. Covered by every Task 1 query going through parse + validate.

---

### Task 1: The `role` field on cylinders

**Files:**
- Modify: `lib/features/dive_log/query/dive_child_query_entities.dart` (tankQueryEntity fields, after `he`)
- Modify: `lib/l10n/arb/app_*.arb` (12 files, beside `query_tanks_o2`), then `flutter gen-l10n`
- Test: `test/features/dive_log/query/dive_query_tank_role_test.dart` (new; fixture style of `dive_query_suit_inflation_test.dart`)

**Interfaces:**
- Produces: field `role` on `QuerySubject.tanks`, `labelKey: 'query_tanks_role'`, `type: FieldType.enumName`, `enumValues: [for (final r in TankRole.values) r.name]`, `emptySql: "({r}.tank_role IS NULL OR TRIM({r}.tank_role) = '')"` (replaced in review round 1; see Global Constraints).

- [ ] **Step 1: Write the failing test.** Dives: `nx` (backGas 32), `airDeco` (backGas 21, deco 50), `sm` (sidemountLeft 32, sidemountRight 32), `argon` (backGas 21, suitInflation 21). Parse, validate and compile against `QuerySubject.dives` as the existing tests do. Assertions:
  - `tanks[role = backGas and o2 > 21]` gives `{nx}`
  - `tanks.o2 > 21` gives `{nx, airDeco, sm}` (documents the gap the field closes)
  - `tanks[role in [sidemountLeft, sidemountRight] and o2 > 21]` gives `{sm}`
  - `tanks[role = suitInflation]` gives `{argon}`
  - `tanks[role = deco]` gives `{airDeco}`
- [ ] **Step 2: Run it** `flutter test test/features/dive_log/query/dive_query_tank_role_test.dart`; expect FAIL (parse error: unknown field `role`).
- [ ] **Step 3: Add the field and the 12 ARB entries; run `flutter gen-l10n`, then `python3.14 scripts/codegen/gen_query_label_lookup.py`** (regenerates `lib/features/query/presentation/query_label_lookup.dart`, which maps `query_tanks_role` to its getter).
- [ ] **Step 4: Re-run the test file;** expect PASS.

### Task 2: Translated role names in the builder

**Files:**
- Modify: `lib/features/query/presentation/app_query_labels.dart` (`enumValue` switch)
- Test: `test/features/query/presentation/query_labels_test.dart`

**Interfaces:**
- Consumes: Task 1's field; `TankRoleDisplay.localizedName(AppLocalizations)` from `lib/features/dive_log/presentation/widgets/tank_enum_display.dart`.

- [ ] **Step 1: Write the failing test** beside the existing `enumValue` expectations (English):
  - `labels.field(tanks.field('role')!)` is `'Role'`
  - `labels.enumValue(tanks.field('role')!, 'sidemountLeft')` is `'Sidemount Left'`
  - `labels.enumValue(tanks.field('role')!, 'backGas')` is `'Back Gas'`
  - `labels.enumValue(tanks.field('role')!, 'futureRole')` is `'futureRole'`
- [ ] **Step 2: Run it;** expect FAIL (raw `sidemountLeft`).
- [ ] **Step 3: Add `case 'query_tanks_role':`** resolving through `byName(TankRole.values)?.localizedName(_l10n) ?? value`. Do not use `TankRole.fromName`, which maps an unknown name to back gas.
- [ ] **Step 4: Re-run the test file;** expect PASS.
- [ ] **Step 5: Checks and commit.** `dart format .`, `flutter analyze`, both test files by path, then commit `feat(dive-log): match a cylinder's role in queries and logbook rules`.
