# Cmd/Ctrl+F Opens Global Search Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Cmd/Ctrl+F opens global search and Cmd/Ctrl+K opens the Dives search row (the two keys swap).

**Architecture:** Both shortcuts live in `AppShortcuts` (`lib/core/accessibility/app_shortcuts.dart`): a catalog entry per key for the help sheet, and a binding per key in `globalBindings`. The swap moves each binding body and each catalog activator to the other key; the labels stay, so `shortcut_display.dart` and the translations do not change.

**Tech Stack:** Flutter, go_router, Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-11-29-search-shortcuts-swap-design.md`

## Global Constraints

- Labels stay `'Search dives'` and `'Search everything'`, category `'Search'`.
- Cmd/Ctrl+F keeps every behaviour Cmd/Ctrl+K had; Cmd/Ctrl+K keeps every behaviour Cmd/Ctrl+F had.
- Older plans and release notes are not edited.

## Review Focus

- Cmd/Ctrl+F pressed with the caret in a list's search row: opens global search over that page (the binding sits around the shell, the field does not consume the key). Covered by the existing "pushes over the current page" test on the new key.
- Cmd/Ctrl+K pressed on the global search page: switches to Dives with the row open, like any other section. Add the test in Task 1.
- The help sheet pairs each label with its new key on macOS and elsewhere. Add the catalog test in Task 1.

---

### Task 1: Swap the bindings and the catalog keys

**Files:**
- Modify: `lib/core/accessibility/app_shortcuts.dart` (catalog entries in `ensureRegistered`, bindings in `globalBindings`)
- Modify: `lib/features/global_search/presentation/providers/global_search_providers.dart:16`, `lib/features/global_search/presentation/pages/global_search_page.dart:57,95`, `lib/features/dive_log/presentation/providers/dive_search_providers.dart:24` (comments naming the keys)
- Test: `test/core/accessibility/app_shortcuts_navigation_test.dart`, `test/accessibility/keyboard_shortcuts_test.dart`, `test/features/global_search/presentation/global_search_page_phone_test.dart`

**Interfaces:**
- Consumes: `platformShortcut(LogicalKeyboardKey)`, `kGlobalSearchLocation`, `globalSearchFocusPendingProvider`, `diveSearchBarOpenProvider`, `diveSearchFocusPendingProvider`.
- Produces: catalog entry `'Search everything'` on `platformShortcut(keyF)`, `'Search dives'` on `platformShortcut(keyK)`.

- [ ] **Step 1: Move the tests to the new keys and add the new ones**
  - `app_shortcuts_navigation_test.dart`: the two global search tests press `keyF`; the four dive search row tests press `keyK`. Add `'on the search page the dive search shortcut switches to Dives'`: start at `/search`, press `keyK`, expect `locationOf(router) == '/dives'` and `diveSearchBarOpenProvider` true.
  - `keyboard_shortcuts_test.dart`, AppShortcuts group: add `'search shortcuts pair F with everything and K with dives'`: find each entry by label and expect `activator.trigger` (already a `SingleActivator`) to be `LogicalKeyboardKey.keyF` for `'Search everything'` and `LogicalKeyboardKey.keyK` for `'Search dives'`.
  - `global_search_page_phone_test.dart`: the Ctrl+K test presses `keyF`; rename its description and the two comments to Ctrl+F.

- [ ] **Step 2: Run the three files and see the moved and new tests fail**

Run: `flutter test test/core/accessibility/app_shortcuts_navigation_test.dart test/accessibility/keyboard_shortcuts_test.dart test/features/global_search/presentation/global_search_page_phone_test.dart`
Expected: FAIL on the moved key presses and the pairing test.

- [ ] **Step 3: Swap the keys in `app_shortcuts.dart`**

Catalog: `'Search everything'` takes `keyF` and moves above `'Search dives'`, which takes `keyK`. Bindings: the dive search row body moves under `keyK`, the global search body under `keyF`; their comments name the new keys. Update the four lib comments listed above.

- [ ] **Step 4: Run the three files again**

Same command. Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/core/accessibility/app_shortcuts.dart lib/features/global_search/presentation/providers/global_search_providers.dart lib/features/global_search/presentation/pages/global_search_page.dart lib/features/dive_log/presentation/providers/dive_search_providers.dart test/core/accessibility/app_shortcuts_navigation_test.dart test/accessibility/keyboard_shortcuts_test.dart test/features/global_search/presentation/global_search_page_phone_test.dart
git commit -m "feat(accessibility): Cmd/Ctrl+F opens global search, Cmd/Ctrl+K the dive search row"
```

### Task 2: Docs

**Files:**
- Modify: `docs/user/dive-logging.md` (search section: global search on Cmd/Ctrl+F; mention Cmd/Ctrl+K for the Dives row)
- Modify: `docs/design/specs/2026-10-30-global-search-design.md` section 6, Keyboard bullet: a note that the keys swapped, pointing at the new spec.

- [ ] **Step 1: Edit both files.**
- [ ] **Step 2: Run** `python3.14 scripts/checks/check_docs_links.py` **and expect OK.**
- [ ] **Step 3: Commit** `docs(accessibility): name the swapped search shortcuts`.
