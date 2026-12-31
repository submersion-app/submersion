# Equipment catalogue: browse, compare and suggest

Date: 2026-12-05
Status: approved by the maintainer, 2026-12-05
Program: `2026-11-27-equipment-catalogue-program.md` (a fifth phase)
Issue: #5301

## Intent

Phases 1 to 4 put the built-in equipment catalogue behind the gear editor:
the brand and model fields suggest names from it, a named model offers its
details for review, and linked gear hears when a record changes. All of
that starts from a name the diver already knows. There is no way to look
at the catalogue itself.

The maintainer named two reasons a diver wants to look:

1. **To compare specs on similar items:** which lights of a given output
   last longest, which first stages have the most ports, which 7 mm suits
   are front-zip and which back-zip.
2. **To find something close when their own model is not there:** see what
   the catalogue has of that type and maker, and pick the nearest, or know
   it is missing.

The second reason leads to the other half of this phase: the catalogue is
curated by hand, so when a diver finds a model missing or a value wrong,
the app should make telling the curators easy. Suggestions go where the
records are edited, the `submersion-app/equipment-catalogue` repository,
as prefilled GitHub issue forms the diver reviews and posts from their own
browser, the way species and category suggestions already work.

Terms. A **record** is one model in the built-in catalogue
(`EquipmentCatalogueRecord`). A record is **in your gear** when one of the
active diver's items stores its id in `catalogueId`. The **browser** is the
new list of records; the **model page** is one record's page; **Compare**
is the side-by-side page.

## What exists today

- **The catalogue.** 2,652 records from 77 makers across 37 types, bundled
  (`assets/data/equipment_catalogue.json`, format 1) and refreshed daily
  from the repository's latest release, read through
  `equipmentCatalogueProvider` into `EquipmentCatalogue`, which indexes by
  type with normalised maker and model keys.
- **Spec coverage is uneven.** 2,187 records carry attributes. Strong
  types: lights (lumens 141 of 163, burn time 118), video lights, housings
  (depth rating 212 of 222), regulators and first stages (port counts),
  tanks, wetsuits (thickness), DPVs. Weak: computers carry only
  `connectivity` (144 of 359); 465 records carry no attributes at all.
- **Showing a record's values.** The review sheet already formats a
  record's values for the diver: `catalogueOfferValueText` (choice labels,
  units through `formatAttributeValue`), `catalogueSourceLine` (publisher
  and checked date). `catalogueAttributeDefs(type)` is the set of keys a
  record of a type may carry (spec keys of an offerable kind, never
  purchase, appearance, app-written or per-item keys such as a tank
  identifier, size or prescription), in `EquipmentAttributeCatalog`
  order; the catalogue repository's validator uses the same list. Its
  kinds are text, number, thickness, choice, flag and focal length;
  thickness (`"7/5"`, `"6.5"`) and focal length (`"8-15"`) are stored as
  text.
- **The gear editor.** `/equipment/new` takes `type`, `serial`, `parent`
  and `cloneFrom` (`NewGearItemRequest.fromQuery`). `GearCatalogueOfferLine`
  under brand and model offers a review once `catalogue.resolve` names one
  record; "the review never opens by itself" while typing.
- **Linked items.** `GearManufacturerCard` shows a linked item's product,
  manual and support links, read live from its record.
- **Suggestions.** `buildSpeciesSuggestionUrl` and
  `buildEquipmentSuggestionUrl` build prefilled issue-form URLs (template
  file name plus one query key per form field id), trimmed to
  `speciesSuggestionMaxUrlLength`; `openLinkOrOfferCopy` opens them or
  offers to copy the link. Forms apply their own labels, because GitHub
  drops a `labels=` parameter for anyone who cannot triage (#5103).
- **The catalogue repository** has issues enabled, no issue forms and no
  issues yet. Records change by pull request, under its sourcing rules
  (the maker's own page or document first; never a retailer or review
  site).

## What was decided

Chosen by the maintainer on 2026-12-05.

- **Purpose:** compare specs on similar items, and find something close
  when the diver's model is not listed.
- **Add to wanted:** a model page offers adding the model as a Wanted
  (wishlist) item as well as to the diver's gear, since browsing and
  comparing is often shopping.
- **Routed pages** (approach A below): a browser page, a model page and a
  Compare page, each with its own address under `/equipment/catalogue`.
- **Suggestions land in `submersion-app/equipment-catalogue`**, as issue
  forms added there by a small pull request of its own.

Proposed in the design conversation and approved with the document:

- Two ways in: "Browse catalogue" in the Equipment list's menu, and a
  "Browse" button beside the gear editor's brand field that opens the
  browser in pick mode.
- One type at a time, with a maker filter and text search; each row shows
  the type's main specs in the diver's units.
- A model page with every spec, the maker's links, each source with its
  publisher and checked date, and "Similar models".
- Compare: two to four models of one type, side by side.
- "Suggest a correction" on a model page; "Suggest adding this model" for
  an item of the diver's that is not linked, and from the browser when a
  search finds nothing.

## Goals

1. A diver can list the catalogue's records of any type, narrow them by
   maker and by words, and sort them by name or by a numeric spec.
2. Every record has a page showing everything the catalogue holds for it,
   in the diver's units, with its sources.
3. A model page lists the records of its type whose specs are closest.
4. A diver can put two to four records of one type side by side.
5. From the gear editor a diver can pick a model in the browser instead of
   typing it, and gets the existing field-by-field review.
6. From a model page a diver can start a new item of that model, in
   their gear or as a Wanted item.
7. A diver can suggest a correction to a record, or a model the catalogue
   lacks, as a prefilled issue in the catalogue repository, and sees
   exactly what will be posted before it leaves the app.
8. A record that is in the diver's gear says so wherever it is shown.

## Non-goals

- Editing the catalogue from the app, or sending anything to GitHub from
  the app. The diver posts the issue in their browser.
- Filling the catalogue's spec gaps (computers, the 465 bare records).
  That is catalogue work in its repository.
- Searching across all types at once from the browser, or catalogue rows
  inside the Equipment list, its table or its counts (approach C).
- Comparing records of different types, or more than four at once.
- Filtering by spec ranges ("lights over 1,000 lm"). Sorting by a spec
  covers the comparing case; range filters can come later.
- Prices, reviews, ratings or photos. Media is stored as links only.
- Firmware data (it lives in the firmware catalogue).
- Changing how the editor's offer line, the gear review or the linked
  updates of phases 1 to 4 behave.

## Anti-goals

- A catalogue record mistaken for one of the diver's own items.
- A second item made without the diver seeing they already have that
  model (they may still want two; they must know).
- A suggestion that posts anything personal: serial numbers, prices,
  purchase dates, notes, places, owners, or the diver's name.
- A catalogue value saved into an item without the diver reviewing it.
- A comparison that ranks records as better or worse. Specs are shown;
  judging them is the diver's.
- A "similar" list padded with records that share no spec with the one
  shown, presented as if they were close.

## Constraints

- **No schema change.** Nothing touches the main database, sync or the
  catalogue cache format.
- **File size.** New pages and widgets are new files, 800 lines at most,
  200 to 400 typical. `app_router.dart` (2,824 lines) gains route entries
  only; the routes come from a helper in the equipment feature returning
  a `GoRoute` list, as `transmitterEditRoutes()` does today.
- **Route order.** `catalogue` routes go before the `:equipmentId`
  catch-all, like `catalogue-review`.
- **Units.** Every spec is shown in the active diver's units through the
  existing attribute formatting; a choice key shows its localized label.
- **Localization.** Every new string goes through the ARB files.
- **UI conventions.** Colours, type, spacing and radii from
  `docs/developer/ui-conventions.md`.
- **Range of divers.** A diver with three items and one with three
  hundred; a type with 2 records (tank bands) and one with 359
  (computers); long maker and model names; phone and desktop widths.
- **Web.** The web build has the bundled copy only; every page works
  there.

## Approaches

**A. Routed pages (chosen).** `/equipment/catalogue` lists one type at a
time; `/equipment/catalogue/:recordId` is a record's page;
`/equipment/catalogue/compare?ids=...` puts records side by side. Wide
windows show list and model page together, as the gear list does. The
editor's Browse opens the same list in pick mode and returns the chosen
record. Every record has an address, so a linked item's manufacturer card
and the similar-models list can link to it. Costs three pages and route
entries.

**B. A sheet only.** One full-height sheet from the menu and the editor,
no routes. Less to build, but nothing can link to a record, Compare has
no room on a phone, and back navigation and wide windows need their own
handling. Rejected for those reasons.

**C. Catalogue rows inside the Equipment list.** Rejected: built-in rows
would be mistaken for the diver's own (the site catalogue's anti-goal),
and they would disturb the list's counts, table and selection.

## Design

### Routes

| Address | Page |
| --- | --- |
| `/equipment/catalogue?type=<EquipmentType>&maker=<name>&q=<words>` | Browser |
| `/equipment/catalogue/compare?ids=<id>,<id>[,<id>[,<id>]]` | Compare |
| `/equipment/catalogue/:recordId` | Model page |

`compare` is declared before `:recordId`. Unknown or missing query values
fall back to the defaults below. Pick mode is not an address: the editor
pushes the browser with a pick callback and awaits the chosen record.

### Browser

- **Type.** A dropdown of the types that have at least one record, in
  `EquipmentType` order, each with its record count. Default: the `type`
  query value; otherwise the last type browsed on this device (held in
  memory for the session only); otherwise the first type with records.
- **Maker.** A dropdown: Any, then the makers of that type
  (`catalogue.manufacturers(type)`). Changing type resets maker to Any.
- **Search.** Text matched with `catalogueNameKey` against maker, maker
  aliases, model and aliases, contains-match, as the editor's
  suggestions do.
- **Sort.** Name (maker, then model; default) or any measurable key of
  the type that at least one record of the type has, high to low, with a
  toggle for low to high. Measurable keys are number keys, and thickness
  and focal length read by their **leading figure** (`"7/5"` sorts as 7,
  `"8-15"` as 8); the shown value is unchanged. Records without the
  value sort last, by name.
- **Row.** `<maker> <model>` as the title; a subtitle of up to three spec
  values, joined with ` · `, taken from `catalogueAttributeDefs(type)` in
  order, skipping keys the record lacks; a
  record with none shows no subtitle. When a numeric sort is chosen, the
  sorted spec is always the first of the three. A record in the diver's
  gear carries an "In your gear" tag.
- **Compare tick.** Each row has a trailing checkbox. Ticks belong to the
  current type and clear when the type changes. At two ticks a "Compare
  (n)" button shows in the app bar; a fifth tick is refused with a
  snack bar saying four is the most. Pick mode shows no checkboxes.
- **Empty result.** "No <type> models match." with a "Suggest a model"
  button that opens the new-model suggestion with the type and the typed
  words as the model.
- **End of a list.** A last row, "Can't find your model? Suggest it",
  opening the same suggestion with the type and maker filter.
- **Header.** One line under the filters: "<n> models · catalogue of
  <date>" from `catalogue.generatedAt`, so the diver knows how current
  it is.
- **Catalogue not loaded or empty.** The page says the catalogue is not
  available on this device, with no filters.
- **Wide windows.** List on the left, the selected record's model page on
  the right. `MasterDetailScaffold` is not reused: it rewrites the address
  to `?selected=<id>` on every selection, which would drop `type`,
  `maker` and `q`, and pick mode is a callback, not an address. The
  browser has its own two-pane layout; the selection lives in the page's
  state and the filters stay in the address. A phone pushes the model
  page.

### Model page

- **Header.** Model as the title, maker and the type's label under it.
- **In your gear.** When items are linked to the record: "In your gear:
  <item name>" for one, "<n> items in your gear" for more, each opening
  that item. Shown above the specs. Which items count is defined in "In
  your gear" below.
- **Specs.** Every attribute the record has, in `catalogueAttributeDefs`
  order, label and value in the diver's units. A record with none says
  "The catalogue has no specs for this model yet." with the correction
  suggestion beside it.
- **Also known as.** The record's aliases and maker aliases, when any.
- **Maker's pages.** Product, manual and support links, opened with the
  existing launcher.
- **Sources.** One line per source: publisher, checked date, the fields
  it gives (as labels), and its page when it has a URL.
- **Similar models.** Up to five records, each a row as in the browser,
  opening its model page. Ranking below.
- **Actions.** "Add to my gear" (primary), "Add to wanted" and "Suggest
  a correction". With the record already in the diver's gear, both Add
  actions stay and the In your gear line above them tells them. In pick
  mode the primary action is "Use this model" instead, and neither Add
  is shown.
- **A record id the catalogue does not have** (an old link, a record
  removed in a newer copy): "This model is not in the catalogue on this
  device." and a way back to the browser.

### In your gear

An item counts for a record when it is one the active diver can see in
their gear list (their own, or shared with them), its `catalogueId` is
the record's id, and the link is live: `catalogueIdAfterRename` still
gives that id (a renamed item whose name no longer names the record does
not count, as `GearManufacturerCard` already treats it). Every status
counts, so the diver knows before adding a second one; an item that is
not active shows its status beside its name ("Sold", "Wanted"). The
browser's tag reads "In your gear" for any of them.

### Similar models ranking

For a record R of type T, every other record C of type T is scored over
the attribute keys both R and C have:

- a measurable key (number, and thickness and focal length by their
  leading figure as in Sort): `|r - c| / max(|r|, |c|)`, which is 0 for
  equal values and approaches 1 as they diverge; 0 when both are 0; a
  thickness or focal length with no readable figure is treated as text;
- a choice, text or flag key: 0 when equal (by normalised text), else 1.

C's distance is the mean over the shared keys. A C sharing no key with R
is left out. The list is the five lowest distances; ties go to a record
of R's maker, then by name. Records with the same distance are not
labelled as equal or ranked visibly; the section is a list, not a score
board. When no record shares a key with R, the section is not shown.

This sits in a pure domain function with its own tests
(`similarCatalogueRecords`). It is separate from the value estimate's
"similar model" (#5145), which puts the same maker first because prices
follow makers; similar models here follow specs. The two answer different
questions and are not made to agree.

### Compare

- Columns: one per record, in the order ticked, headed by maker and
  model, each opening its model page.
- Rows: every attribute key any of the records has, in
  `catalogueAttributeDefs` order,
  label first; a record without the key shows "Not listed". Then a "Maker's pages" row with the links.
- Rows where the values differ are not coloured or ranked (anti-goal);
  the diver reads them.
- Phone: the label column stays fixed and the record columns scroll
  sideways. Desktop: all columns fit.
- Ids from the address that are unknown are dropped; fewer than two left
  shows the browser's not-found message with a way back.
- Each column has a remove button; removing down to one returns to the
  browser.

### Pick mode from the gear editor

- A "Browse" button sits beside the brand field, in the new-item editor
  and the existing-item editor.
- In a new item, the browser opens on the editor's current type and the
  type can be changed. In an existing item, the browser's type is fixed
  to the item's type: changing type changes which attributes the item
  has, and the header editor already does that in place, so a diver
  retypes there first.
- The brand typed so far, when it names a maker of that type, starts the
  maker filter; the model typed so far starts the search.
- Choosing "Use this model" closes the browser and opens the review
  sheet on the chosen record. Because the diver explicitly chose it, the
  review opens at once (the "never opens by itself" rule is about
  typing). Nothing is written to the working copy before the review:
  - The review's offer always carries brand and model rows when they
    differ from the item's, ticked, so on an existing item the rename is
    reviewed like any other field and can be turned down. `offerFor`
    already builds these rows when the names differ; pick mode relies on
    that, and on a new item with empty names they are simply filled.
  - In a new item, the type is set to the record's type when the diver
    applies the review (the type is not a reviewable row; a new item has
    nothing to lose).
  - Closing the review without applying leaves the item as it was.
  - At Save the existing rules apply unchanged: an item whose names now
    name the record is linked; one whose names no longer name its old
    record loses that link, as when a diver retypes the names by hand.

### Add to my gear and Add to wanted

- "Add to my gear" opens `/equipment/new?type=<type>&catalogue=<recordId>`;
  "Add to wanted" adds `&status=wanted`.
- `NewGearItemRequest` gains `catalogueId` and `status`
  (`EquipmentStatus` by name; an unknown value is ignored). The new item
  starts with the record's type and the given status (the seed's
  default, active, otherwise), and the review sheet opens on the record
  once the page is built, with brand and model rows ticked. The diver
  reviews fields as in pick mode, then saves as usual; the status stays
  editable in the form.

### Links into the browser from existing screens

- The Equipment list's menu gains "Browse catalogue", beside the
  existing "Check gear against catalogue".
- `GearManufacturerCard` on a linked item gains "View in catalogue",
  opening the model page. A linked record with no links still has no
  card (unchanged); the model page is then reached from the browser.

### Suggesting a correction

From a model page. A dialog asks for:

- **Field:** a dropdown of the record's fields (model name, maker, type,
  each key of `catalogueAttributeDefs(type)`, whether or not the record
  has it, and the three link kinds), plus "Something else". Keys outside
  that list are never offered: the catalogue's schema rejects them.
- **Current value:** shown read-only, as the app displays it, or "Not
  listed".
- **Suggested value:** free text, required, with the field's unit shown
  as a suffix for a number key in the diver's units.
- **Source:** a link where the maker publishes it, optional, with a note
  that the catalogue takes the maker's own pages and documents, not shops
  or reviews.
- **Note:** optional free text.

The dialog shows the issue's text before Open: what will be public.
Open builds the URL and hands it to `openLinkOrOfferCopy`.

Issue form `catalogue-correction.yml` in the catalogue repository, title
`Correction: <maker> <model>`, label `correction`. Fields (id: content):

| id | content |
| --- | --- |
| `record_id` | the record id |
| `record` | `<maker> <model> (<type name>)` |
| `field` | the field's English label and key, `Lumens (lumens)` |
| `current` | the current value as displayed, with unit |
| `suggested` | the diver's text, with the unit shown in the dialog |
| `source` | the link, or empty |
| `note` | the note, or empty |
| `catalogue_date` | `generatedAt` of the copy the diver saw |
| `app_version`, `locale` | as the other suggestion builders |

Number values carry the unit the diver saw, so a curator converts to
storage units; the app does not convert free text.

### Suggesting a model

From three places:

1. An item of the diver's with a brand and model, not linked to a record:
   its page's menu gets "Suggest for the catalogue".
2. The browser's empty result ("Suggest a model").
3. The browser's last row ("Can't find your model? Suggest it").

A dialog asks for maker, model and type (prefilled from the item, or from
the browser's filters and search), and, from an item, lists the item's
values for the keys of `catalogueAttributeDefs(type)` only, with a tick
each, all ticked, so the diver chooses which specs to include. Per-item
keys (identifier, size, prescription, cell slot, cylinder use, worn as)
are outside that list and never offered. It never includes serial number, purchase
details, price, notes, places, service history, tags, owner or photos.
Source link and note as above. The issue text is shown before Open.

Issue form `new-model.yml`, title `New model: <maker> <model>`, label
`new-model`. Fields: `maker`, `model`, `type` (English label and enum
name), `specs` (one `Label: value unit` line per ticked attribute, in the
diver's units), `source`, `note`, `app_version`, `locale`.

Both builders trim free text to fit the URL limit with
`longestFittingPrefix`, least identifying first: note, then specs, then
source, and the maker and model only as a last resort.

### The catalogue repository's pull request

A pull request in `submersion-app/equipment-catalogue`, its own and
separate from the app's, adds:

- `.github/ISSUE_TEMPLATE/catalogue-correction.yml` and `new-model.yml`
  with the field ids above, each with a short public-page warning like
  the app repository's forms;
- `.github/ISSUE_TEMPLATE/config.yml` keeping blank issues allowed;
- the labels `correction` and `new-model`;
- a "Suggesting a change" section in its README.

It merges before the app's pull request, so no released app links to a
form that does not exist. The app's tests pin the template names and
field ids its URLs use; the form files are checked against the same list
by hand in review (the repositories share no test).

### Program document

`2026-11-27-equipment-catalogue-program.md` gains a fifth row for this
phase, pointing at this design.

## Left to the builder

- Widget structure, provider shapes and file split, within the file size
  limits.
- The exact wording of labels, empty states and dialog help, in the
  project's voice and through ARB.
- Icons for the menu entry, Browse button and actions.
- How the master-detail scaffold is reused for the browser's wide layout.
- Whether the sort control is a menu or a dropdown.

## Testing

- Domain: `similarCatalogueRecords` (shared keys only, numeric and choice
  distance, ties, no shared keys, a record compared with itself left
  out, leading figures of thickness and focal length); browser filtering
  and sorting (maker aliases, search keys, missing values last, leading
  figures); In your gear (shared items, every status, a dead link left
  out); both URL builders (every field id, trimming order, the URL limit,
  a per-item key never in the specs list).
- Widgets: browser at phone and desktop widths with a 2-record and a
  359-record type; model page with full specs, no specs, an unknown id,
  in-your-gear one and many; Compare with 2 and 4 records and a missing
  value; pick mode returning a record and the review opening; Add to my
  gear and Add to wanted opening the new item with the record's names and
  the right status.
- Routes: `catalogue` and `compare` are never read as an equipment or
  record id.
