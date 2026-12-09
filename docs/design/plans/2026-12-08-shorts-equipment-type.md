# Shorts Equipment Type Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add `EquipmentType.shorts` (issue #5548): a layer type for neoprene, tech and board shorts with a buoyancy prior that follows the kind.

**Architecture:** A new enum value wired through every per-type registry, following the Vest (#3108) and Socks (#2900) precedents. No schema change: `equipment.type` stores the enum `.name`.

**Tech Stack:** Flutter/Dart, ARB localisation (`flutter gen-l10n`), Python artwork builders in `scripts/artwork/` (the icon font needs fontTools: `/Applications/Xcode.app/Contents/Developer/usr/bin/python3` has it).

**Spec:** `docs/design/specs/2026-12-08-shorts-equipment-type-design.md`

## Global Constraints

- Type name `shorts`, display name `Shorts`; attribute key `shorts_type` with choices `neoprene`, `tech`, `board`.
- Buoyancy: neoprene `0.15 kg/mm`, clamped to `1.5 kg`; a thickness with no kind is neoprene; tech and board `0.0`; type default `0.2 kg` lift, `0.3 kg` dry mass.
- Shorts are never a suit: not in `EquipmentAttrCondition.suitTypes`, never in a suit zone ahead of a suit.
- "shorty" / "shortie" / "short john" stay wetsuits in every reader.
- Labels in all 12 locales; German keeps the loanword "Shorts".
- No em-dashes anywhere; no emojis; colours and sizes from the existing APIs.

## Review Focus

1. **"1.5mm neoprene shorts" through the CSV/Subsurface suit field:** today `classifySuit` reads the thickness token and returns a wetsuit; it must return shorts with thickness `1.5`. Test in Task 4.
2. **"Shorty 3mm" and "Short john":** must stay wetsuit after the shorts pattern lands. Test in Task 4.
3. **"Drysuit shorts" / "Wetsuit shorts":** tech shorts named for the suit they go over must be shorts, not the suit (the socks rule). Test in Task 4.
4. **Shorts with wetsuit, drysuit+undersuit+baselayer on the figure:** never takes the suit zone, and finds a slot before the tray when the underlayer anchor is full. Test in Task 3.
5. **Alphabetical gear menus:** "Shorts" now sorts between "Second Stage" and "Snorkel"; widget tests that scroll a type menu (as `rental_gear_note_sheet_test.dart` did for Socks) may tap an item pushed off the edge. Run them in Task 1.

---

### Task 1: The type, its orders, label and icon

**Files:**
- Modify: `lib/core/constants/app_enums.dart` (add `shorts('Shorts')` after `vest`, with a `// Requested in #5548 ...` comment)
- Modify: `lib/features/equipment/domain/constants/equipment_type_order.dart` (after `vest` in `kHeadToToeTypeOrder`, `kDressingTypeOrder`; after `vest` in `kCanonicalTypeOrder`)
- Modify: `lib/features/equipment/domain/constants/equipment_type_groups.dart` (exposureProtection)
- Modify: `lib/features/equipment/domain/constants/equipment_type_synonyms.dart` (`['board shorts', 'boardshorts', 'tech shorts', 'neoprene shorts']`)
- Modify: `lib/features/equipment/domain/constants/observation_tag_catalog.dart` (tear + seamFailure arm)
- Modify: `lib/features/equipment/presentation/utils/equipment_enum_display.dart`
- Modify: `lib/features/equipment/presentation/utils/equipment_type_icon.dart`, `lib/core/icons/submersion_icons.dart` (`static const IconData shorts`, next free code point)
- Modify: `scripts/artwork/equipment_glyphs.py` (append a `shorts` glyph: waistband, two legs with a centre split), rebuild `assets/fonts/submersion-equipment.ttf`
- Modify: `test/core/icons/vendored_icon_font_coverage_test.dart` if it lists glyphs
- Modify: all 13 `lib/l10n/arb/app_*.arb` (`enum_equipmentType_shorts`), regenerate
- Test: `test/features/equipment/domain/equipment_type_shorts_test.dart` (new)

**Interfaces:**
- Produces: `EquipmentType.shorts`, `SubmersionIcons.shorts`, `l10n.enum_equipmentType_shorts`.

- [ ] **Step 1: Write the failing test** `equipment_type_shorts_test.dart`, group "type": `EquipmentType.shorts.displayName == 'Shorts'`, `.name == 'shorts'`, `localizedName(en) == 'Shorts'`, `equipmentTypeIcon(EquipmentType.shorts) == SubmersionIcons.shorts`; every non-en locale label `isNot('Shorts')` unless the locale's word is genuinely "Shorts" (de, nl, fr use "Shorts"/"Short": compare against a per-locale expected map instead); in each body order `indexOf(shorts) == indexOf(vest) + 1`; `kCanonicalTypeOrder.indexOf(shorts) == indexOf(vest) + 1`; `observationTagsFor(shorts) == observationTagsFor(wetsuit)`; `EquipmentAttrCondition.suitTypes` does not contain it.
- [ ] **Step 2: Run** `flutter test test/features/equipment/domain/equipment_type_shorts_test.dart`. Expected: compile FAIL (no `shorts`).
- [ ] **Step 3: Implement** the enum value and every registry above; add ARB keys and run `flutter gen-l10n`; add the glyph and run `/Applications/Xcode.app/Contents/Developer/usr/bin/python3 scripts/artwork/build_equipment_icon_font.py` then `--verify`.
- [ ] **Step 4: Run** the new test plus `test/features/equipment/domain/` files that assert the order tables are permutations (`equipment_type_order_test.dart`), the icon coverage test, and `rental_gear_note_sheet_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(equipment): add a Shorts equipment type`.

### Task 2: Fields and buoyancy

**Files:**
- Modify: `lib/features/equipment/domain/constants/equipment_attribute_catalog.dart` (`EquipmentAttrKeys.shortsType = 'shorts_type'`; `EquipmentType.shorts: [_size, _thickness, choice shorts_type ['neoprene','tech','board']]`)
- Modify: `lib/features/equipment/presentation/utils/equipment_attribute_l10n.dart` and 13 ARB files (`attrLabel_shorts_type`, `attrChoice_shorts_type_neoprene|tech|board`)
- Modify: `lib/core/buoyancy/gear_buoyancy_traits.dart` (`final String? shortsType;` in ctor and props)
- Modify: `lib/features/equipment/domain/services/gear_feature_mapper.dart` (read `shorts_type`)
- Modify: `lib/core/buoyancy/gear_feature.dart` (`_attributePrior` arm, `_typeDefault`, `_typeDryMass`, legacy-name thickness for shorts)
- Test: `equipment_type_shorts_test.dart`, groups "attributes" and "buoyancy"

**Interfaces:**
- Consumes: `EquipmentType.shorts`.
- Produces: `EquipmentAttrKeys.shortsType`, `GearBuoyancyTraits.shortsType`.

- [ ] **Step 1: Write failing tests:**
  - attributes for shorts minus shared keys `== [size, thicknessMm, 'shorts_type']`; `shorts_type` is a choice with `['neoprene','tech','board']`; every field and option labelled in every locale (copy the vest test's loop).
  - `shorts(mm: 1.5, kind: 'neoprene').priorKg` closeTo `0.225`; `shorts(mm: 3).priorKg` (no kind) closeTo `0.45`; `shorts(mm: 3, kind: 'tech').priorKg == 0.0`; `kind: 'board'` `== 0.0`; `shorts(mm: 15).priorKg == 1.5`; `shorts().priorKg == 0.2`, `.dryMassKg == 0.3`; name `'1.5mm neoprene shorts'` with no traits closeTo `0.225`; mapper reads `shorts_type: tech` from a stored item and gives `0.0` despite a 3 mm thickness.
- [ ] **Step 2: Run** the test file. Expected: FAIL.
- [ ] **Step 3: Implement.** `_attributePrior`: `if (t.shortsType == 'tech' || t.shortsType == 'board') return 0.0; if (mm == null) return null; return (0.15 * mm).clamp(0.0, 1.5);`. Legacy name branch: include shorts in the `legacyMm` condition, prior `(0.15 * legacyMm).clamp(0.0, 1.5)` unless the traits say tech or board.
- [ ] **Step 4: Run** the test file and `test/core/buoyancy/` files touching `GearBuoyancyTraits` props. Expected: PASS.
- [ ] **Step 5: Commit** `feat(equipment): shorts fields and buoyancy by kind`.

### Task 3: Diver figure and trim view

**Files:**
- Create: `scripts/artwork/figure/shorts_front.svg`, `shorts_back.svg` (viewBox 0 0 200 400: hip band `rect x=68 y=176 w=64 h=26 rx=8`, legs `M76 190 L73 252 L98 252 L100 190 Z` and mirror, waistband shade `rect x=68 y=176 w=64 h=5 rx=2`)
- Create: `scripts/artwork/figure_side/shorts_side.svg` (viewBox 0 0 400 200: hip `ellipse cx=146 cy=103 rx=16 ry=17`, thigh `M144 86 L182 88 L182 114 L144 118 Z`)
- Modify: both `manifest.json` files (front/back layer 24, roles `itemColor` x3 + `itemShade`; side segment `torso`, layer 21)
- Regenerate: `figure_artwork.gen.dart`, `trim_artwork.gen.dart` via `python3.14 scripts/artwork/build_figure_artwork.py` and `build_trim_artwork.py` (then `--verify`)
- Modify: `lib/features/equipment/figure/domain/figure_placement.dart` (zones `[waist, thighLeft, underlayer, suit]`, all unmirrored so no position choice is offered, pieces `['shorts_front','shorts_back']`, default `FigureColors.black`)
- Modify: `lib/features/dive_log/domain/services/trim/trim_piece_ids.dart` (`'shorts': ['shorts_side']`)
- Test: `equipment_type_shorts_test.dart` group "figure"; `test/features/dive_log/domain/services/trim/` piece id test if one exists

- [ ] **Step 1: Write failing tests:** wetsuit + shorts: suit in `FigureZone.suit`, shorts in `underlayer` with `['shorts_front','shorts_back']`, tray empty; drysuit + undersuit + baselayer + shorts: tray empty, shorts in `waist`; `trimPieceIdsForGearPieces(['shorts_front','shorts_back']) == ['shorts_side']`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** SVGs, manifests, builders, placement, trim map.
- [ ] **Step 4: Run** the tests plus `diver_figure_painter_test.dart` and the builders' `--verify`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(equipment): draw shorts on the diver figure and trim view`.

### Task 4: Importers

**Files:**
- Modify: `lib/features/universal_import/data/services/macdive_value_mapper.dart` (`static final shortsGarment = RegExp(r'\bshorts\b|boardshorts\b|\bkurze[\s-]*neoprenhosen?\b|badeshorts\b')`, checked right after socks)
- Modify: `lib/features/universal_import/data/services/divelogs_reference_mappers.dart` (ask the MacDive reader, ahead of the suit rows, as socks do)
- Modify: `lib/features/universal_import/data/services/suit_classifier.dart` (`hasAccessory` also on `shortsGarment`; `_layerTypes` gains shorts; `shortsThickness(text)` sharing a private `_garmentThickness(text, RegExp)` with `vestThickness`)
- Modify: `lib/features/equipment/domain/services/equipment_type_from_name.dart` (thickness for shorts too)
- Test: `macdive_value_mapper_test.dart`, `divelogs_reference_mappers_test.dart`, `suit_classifier_test.dart`, `equipment_type_from_name_test.dart`

Note against the spec: a bare "Neoprenhose" also names long neoprene trousers, so only "kurze Neoprenhose" and the loanword "Shorts" are read as shorts.

- [ ] **Step 1: Write failing tests:** `equipmentType('Board shorts') == shorts`, `'Drysuit shorts'`, `'Wetsuit shorts'`, `'Tech shorts'`, `'Kurze Neoprenhose'` all shorts; `'Shorty 3mm'`, `'Short john'` stay wetsuit; `'Shorts bag'` is bag; divelogs `equipmentTypeForGeartypeName('Neopren-Shorts') == shorts`; `classifySuitGear('1.5mm neoprene shorts') == (type: shorts, thickness: '1.5mm')`; `classifySuitGear('Wetsuit 5mm, shorts')` thickness null; `typeFromName('Neosport 1.5mm Xspan Shorts') == (type: shorts, thickness: '1.5mm')`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the four test files. Expected: PASS.
- [ ] **Step 5: Commit** `feat(universal-import): read shorts in imported gear names`.

### Task 5: Verify

- [ ] `dart format .`; `flutter analyze` (whole repo, no issues).
- [ ] Run every test file this plan touched, by path.
- [ ] After screenshots (widget goldens): type picker Exposure Protection group, the gear editor's Shorts fields, the diver figure with a wetsuit and shorts, light and dark.
