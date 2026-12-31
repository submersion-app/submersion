# Estimated weight and buoyancy Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Offer an estimate for an empty gear weight or buoyancy from the closest catalogue model, and keep an accepted one marked as an estimate everywhere it is shown or used.

**Architecture:** The estimate is chosen in the domain layer from the loaded `EquipmentCatalogue`; the mark lives in the item's existing `EquipmentCatalogueAnswers` JSON (no schema change) as the source record id and the estimated value, and a field counts as estimated only while its value still equals that figure. The editor's attribute section renders the offer and the tag; the gear page, assembly totals, buoyancy mapper and catalogue offer read the mark.

**Tech Stack:** Flutter, Riverpod, the unified editing session (EditSession fields), Drift (unchanged).

**Spec:** `docs/design/specs/2026-11-28-gear-value-estimates-design.md`

## Global Constraints

- Keys estimated: `dry_weight_kg` and `buoyancy_kg` only.
- Units follow the active diver's settings (`UnitFormatter`), values stay canonical kg.
- Strings in all 12 ARBs; no literal "1" in `=1` plural branches; no em dashes.
- UI styling from `docs/developer/ui-conventions.md` APIs, never literals.

## Review Focus

1. An item with no maker and no spec values: no offer (never a type-wide guess).
2. A value edited by an older build after an estimate: reads as the diver's own (value no longer equals the estimate).
3. Pounds diver: the offer line, tag and totals read in lb, and Use stores kg.
4. A wetsuit 7 mm full vs a shorty: the spec score picks the matching style and thickness.
5. Linking a record that has the real value: the offer row is ticked and applying it drops the mark.

---

### Task 1: The mark in catalogue answers

**Files:** Modify `lib/features/equipment/domain/entities/equipment_catalogue_answers.dart`; Test `test/features/equipment/domain/entities/equipment_catalogue_answers_estimates_test.dart`

**Interfaces:**
- Produces: `typedef GearValueEstimateMark = ({String from, double value});` `final Map<String, GearValueEstimateMark> estimates;` (JSON key `est`, `{key: {"from": id, "v": value}}`), `withEstimate(String key, String from, double value)`, `withoutEstimate(String key)`, `estimateFor(String key, double? current)` returning the mark only when `current` equals its value (within 1e-9).

- [ ] Failing tests: round-trips `est`; a malformed `est` entry is skipped; `estimateFor` is null once the value differs; an older answers text keeps `est` through `unknown` before this build (already true) and through `estimates` after; `isEmpty` counts estimates.
- [ ] Implement; tests pass; commit `feat(equipment): remember an estimated gear value in catalogue answers`.

### Task 2: Choosing the closest model

**Files:** Create `lib/features/equipment/domain/catalogue/gear_value_estimate.dart`; Test `test/features/equipment/domain/catalogue/gear_value_estimate_test.dart`

**Interfaces:**
- Consumes: `EquipmentCatalogue`, `catalogueNameKey`, `catalogueAttributeDefs(type)`, `catalogueComparableValue`.
- Produces: `class GearValueEstimate { final String key; final double value; final EquipmentCatalogueRecord source; }` and `GearValueEstimate? estimateGearValue(EquipmentItem item, EquipmentCatalogue catalogue, String key)`; `const gearEstimableKeys = {'dry_weight_kg', 'buoyancy_kg'}`.

- [ ] Failing tests: ordering is `(sameMaker desc, specMatches desc, catalogue order)`, so a same-maker candidate beats another maker's even with fewer spec matches; no candidate shares maker or a spec value -> null; the item's linked record and records the diver said are not this item are skipped; a field with a value -> null; a key outside the two -> null; a maker alias (`manufacturerKeys`) counts as the same maker; 7 mm full wetsuit picks the 7 mm full over a 3 mm shorty of the same maker.
- [ ] Implement; tests pass; commit `feat(equipment): pick the closest catalogue model for an empty weight or buoyancy`.

### Task 3: Where an estimate feeds in

**Files:** Modify `lib/core/buoyancy/gear_feature.dart`, `lib/features/equipment/domain/services/gear_feature_mapper.dart`, `lib/features/equipment/domain/services/assembly_totals.dart`, `lib/features/equipment/domain/catalogue/equipment_catalogue_offer.dart`, and the save-time clean-up in `lib/features/equipment/presentation/editing/gear_item_edit_fields.dart` (`gearItemCatalogueAtSave`); Tests beside each.

**Interfaces:**
- Produces: `GearFeature.fromEquipment(..., bool buoyancyIsEstimate = false)` (estimate -> strength 4, `hasUserSpec` false); `PartsSum` gains `int estimated`; `offerFor` starts an estimated field's row ticked; at save, marks whose value no longer matches are dropped.

- [ ] Failing tests: an estimated buoyancy prior has strength 4 and is not a user spec; totals count estimated parts; the offer row for an estimated field starts ticked; save drops a stale mark and keeps a live one.
- [ ] Implement; tests pass; commit `feat(equipment): treat an estimated weight or buoyancy as an estimate`.

### Task 4: The editor offer and the tag

**Files:** Modify `lib/features/equipment/presentation/widgets/equipment_attribute_form_section.dart`, `lib/features/equipment/presentation/editing/gear_item_details_editor.dart`; Create `lib/features/equipment/presentation/widgets/gear_value_estimate_line.dart`; ARBs; Tests `test/features/equipment/presentation/widgets/gear_value_estimate_line_test.dart` and an editor test.

**Interfaces:**
- Consumes: `estimateGearValue`, `equipmentCatalogueProvider`, the session's `gearCatalogueAnswersField`.
- Produces: `EquipmentAttributeFormSection(estimateOffers: Map<String, GearValueEstimate>, estimatedFrom: Map<String, String> /* key -> source model name */, onUseEstimate: void Function(GearValueEstimate))`. Strings `equipment_estimate_offer` "About {value}, like the {model}", `equipment_estimate_use` "Use", `equipment_estimate_tag` "est.", `equipment_estimate_source` "Estimated from the {model}", `equipment_estimate_about` "about {value}".

- [ ] Failing tests: line shows under an empty weight in the diver's unit; Use fills the field and writes the mark; typing a value removes the tag; no line when the catalogue has no candidate; tag names the source.
- [ ] Implement; tests pass; commit `feat(equipment): offer an estimated weight or buoyancy in the gear editor`.

### Task 5: The gear page and assembly totals

**Files:** Modify `lib/features/equipment/presentation/pages/equipment_detail_page_sections.dart`, `lib/features/equipment/presentation/widgets/assembly_totals_section.dart`; Tests beside each.

- [ ] Failing tests: an estimated weight row reads "about 1.1 kg" with the source; a total with an estimated part reads "about".
- [ ] Implement; tests pass; `dart format .`, `flutter analyze`; after screenshots; commit `feat(equipment): show estimated gear values as estimates`.
