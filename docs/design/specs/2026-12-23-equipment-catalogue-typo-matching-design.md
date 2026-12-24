# Equipment catalogue: matching names with typos

Date: 2026-12-23
Status: approved by the maintainer, 2026-12-23
Program: `2026-11-27-equipment-catalogue-program.md`
Issue: #5770

## Intent

A small spelling mistake in a brand or model hides the catalogue from the
diver: "Shearwatr Perdx 2" suggests nothing, pairs with nothing and finds
nothing. The right model should still turn up, as something the diver
confirms. The app never links gear on a guess.

Goals:

- The gear editor, the gear review page and the catalogue browser's search
  each find a model through an everyday typo.
- Gear whose model the catalogue lacks is not offered a sibling model.

Not goals: typos inside short model codes, missing or extra words combined
with a typo, a fuzzy "The catalogue has this model" line in the editor, and
any change to searches or names that match today, except that a misspelled
model is no longer offered as a shorter one.

## The rule: word by word

A name is split into runs of letters and runs of digits, lower case, with
"+" read as "plus": "Perdix2" and "Perdix 2" are both `perdix`, `2`.

- Two words are the same, or close, or different. Close means one edit for
  words of 4 to 7 letters and two for 8 or more, going by the shorter word.
  An edit is a letter added, dropped, changed, or swapped with its
  neighbour.
- Digits, words under 4 letters and Roman numerals (only i, v and x) are
  never close. They are the same or different.
- A model name is close to another when it has as many words, each the same
  or close in order. Fewer edits is closer.
- A maker name is compared as one word with its spaces removed, so
  "Aqualng" is close to "Aqua Lung". Its digits, if any, must agree.

Aliases count for makers and models, as they do today.

### Why so strict

The catalogue holds 315 pairs of different models by one maker with the same
digits and at most two edits between them: "AL1200NP" and "AL1200WP", "R6
Mark II" and "R6 Mark III", "i550" and "i550C". Matching digits exactly is
not enough to tell a typo from a sibling.

## Approaches

Measured on 1,200 records, each given one random typo, and each looked up
with its own record removed (gear the catalogue lacks):

| Rule | Brand typo resolved | Model typo resolved | Wrong model offered when the right one is missing |
| --- | --- | --- | --- |
| **A. Word by word (chosen)** | 94% | 62% | 0.1% |
| B. The query language's `NameSuggester` at a 0.8 score | 93% | 94% | 35% |
| C. The same at its own 0.5 score | 94% | 99% | 64% |

The maintainer chose A for all three places. What it misses is mostly typos
inside short codes, where a typo and a sibling look alike. A package was not
considered further: the edit distance needed is already in
`lib/core/query/syntax/query_suggestions.dart`.

## Behaviour

### Gear editor suggestions

Chosen by the maintainer: a plain list, with no label on close spellings.

- Names that contain what is typed are listed as today. Close spellings are
  listed only when there are none. Listing both put unrelated makers under
  a correct start: "Shea" also brought SEABOB and Sherwood.
- While the diver is still typing, the last word may also be close to the
  start of a longer one, so "Shearwt" already suggests Shearwater. A brand
  is compared as one word too, so "Aqua Lng" suggests Aqua Lung.
- When the brand names no maker, but is close to exactly one (the nearest,
  with no tie), the model field suggests that maker's models.
- Picking a suggestion sets that field and nothing else, as today. Once
  both names are right, the existing Review line appears.
- Enter takes the highlighted name, as today, but a close spelling only once
  the arrow keys have moved through the list. The catalogue may simply lack
  what is typed, and Enter must not overwrite it with a guess. The models of
  a maker the brand is only close to are guesses in the same way.

### Gear review page

For an unlinked item with a brand and a model that are not a catalogue
model exactly:

- A brand close to exactly one maker stands for that maker, and the exact,
  spelling and extra-words rules run within it, in that order.
- The one nearest model by spelling is offered before one with extra words
  (the maintainer's decision): the extra-words rule takes a misspelled word
  for an extra one, so "BZ420X Heatd" was offered as the BZ420X, not the
  BZ420X Heated. Two kinds of name are no typo: one that is exactly a model
  marked "Not this model", and one whose words are all in a longer model
  name ("Seawing" beside the Seawing Nova).
- These pairs go under "Check these", unticked. A tie offers nothing, not
  even a shorter model with extra words, and a record marked "Not this model"
  stays out.
- An item with no brand keeps today's exact rule.

**Applying such a pair corrects the spelling.** The misspelled brand or
model is ticked in its review, over the diver's text, and the row says
"Corrects: Brand Shearwater, Model Perdix 2". A name that is right, or an
alias, is left alone. A diver who unticks a correction keeps their own
spelling and still gets the link. That is not remembered as a declined field:
if they clear the name later, the record's is offered again.

For that, a link stays live while the item's names are the record's exactly,
with extra words, or by a close spelling. Today a link needs one of the
first two, so applying a misspelled pair would be skipped without a word.
Names that are exactly another model, or a typo nearer to one, name that
one. That holds over extra words too, in the review page's order: an item
linked to the BZ420X and renamed "BZ420X Heatd" loses the link.

A tick in the open list never agrees to a correction the diver has not seen:
when a sync gives a listed item a misspelled name, its row is un-ticked.

### Catalogue browser search

Chosen by the maintainer: list the closest models.

- Only when a search finds nothing in the chosen type and maker, the list
  shows records where every word typed is a word of a name, close to one, or
  (for a word that may hold a typo) contained in a name. Digits, short words
  and Roman numerals must be the same word, so "Scubpro Mk2" does not list
  the MK25. The parts of a code written together stay together, so it does
  not list the MK17 EVO 2 either. The last word may be the start of one, as
  in the editor.
- They are the usual rows under "No exact match. Closest models:", in place
  of the model count, fewest edits first, then by the sort in use.
- "Can't find your model? Suggest it" stays at the end. When nothing is
  close either, today's empty message shows.

## Parts

- `lib/core/text/edit_distance.dart` (new): the bounded edit distance, moved
  out of `query_suggestions.dart`, which then imports it. No change to query
  suggestions.
- `lib/features/equipment/domain/catalogue/catalogue_name_typo.dart` (new):
  the rule above, as pure functions.
- Callers: `catalogue_name_field.dart`, `gear_catalogue_pairing.dart`,
  `catalogue_name_match.dart`, `catalogue_browse.dart` and the browser and
  review pages.
- Two new strings, in every language.
- No database, sync or settings change. The largest type has 359 records, so
  this runs as the diver types without a cache or a background worker.

## Testing

- The rule: real typos that must match, and the sibling pairs above, which
  must not.
- A guard over the bundled catalogue: with its own record removed, a
  catalogue name is offered another model in under 1% of cases.
- Each place: a typo finds the model, a name that matches today gives the
  same result as before, and a tie or a "Not this model" offers nothing.
- Applying a pair with the spelling ticked, and with it unticked: both keep
  the link.

## Left to the builder

Names of functions and classes, the exact split between the files above, and
the translations.
