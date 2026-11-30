# Cmd/Ctrl+F opens global search

## Intent

Cmd/Ctrl+F is the customary "find" key, and divers reach for it expecting to
search everything. Global search (#3882) took Cmd/Ctrl+K and left Cmd/Ctrl+F on
the Dives search row, so the familiar key searched only dives. The maintainer
asked for the customary key to open global search.

This reverses one line of the global search design
(`2026-10-30-global-search-design.md`, section 6: "Cmd/Ctrl+F stays the Dives
search").

## Design

The two shortcuts swap:

| Key | Before | After |
| --- | --- | --- |
| Cmd/Ctrl+F | Dives search row | Global search |
| Cmd/Ctrl+K | Global search | Dives search row |

- **Cmd/Ctrl+F** keeps everything Cmd/Ctrl+K did: it opens `/search` over the
  page that is up, so Back returns to it, and pressed on the search page it puts
  the caret back in the field.
- **Cmd/Ctrl+K** keeps everything Cmd/Ctrl+F did: it opens the Dives search row
  with the caret in it, switching to Dives from another section (and from the
  phone map view), and staying put on a dive list pushed over another page.
- **Shortcuts help:** "Search everything" lists Cmd/Ctrl+F and "Search dives"
  lists Cmd/Ctrl+K. The labels and their translations are unchanged.
- **Unchanged:** Cmd/Ctrl+Enter (Ask) inside the dive search field, the
  **Search everything for ...** row under every list's search field, and the
  Search navigation destination.

## Approaches

- **Swap the keys (chosen).** The maintainer asked for Cmd/Ctrl+F to be global
  and for Dives search to take Cmd/Ctrl+K.
- **Cmd/Ctrl+F global, Cmd/Ctrl+K removed, Dives search without a key.**
  Proposed first; the maintainer chose to give Dives search Cmd/Ctrl+K.
- **Cmd/Ctrl+F searches the current list, Shift+Cmd/Ctrl+F global.** The
  pattern some editors use; it does not give the customary key to global
  search, which is the point of the change.

## Docs

- The user guide's search section (`docs/user/dive-logging.md`) names
  Cmd/Ctrl+F for global search and Cmd/Ctrl+K for the Dives row.
- The global search spec's section 6 gets a note pointing here. Older plans and
  release notes stay as written: they record what shipped at the time.

## Tests

- Cmd/Ctrl+F opens global search from Dives and from another section, and
  refocuses the field on the search page.
- Cmd/Ctrl+K opens and focuses the Dives search row, switching sections as
  Cmd/Ctrl+F used to.
- The catalog pairs "Search everything" with F and "Search dives" with K.
