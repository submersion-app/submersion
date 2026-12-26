# Dive site "From SSI": design

Issue: #5659. Release: v1.8.9. Size: a small change. One page reader, one
fetch service, one sheet and one button. No schema change.

## Intent

A diver who dived a site listed in SSI's dive site locator has its page or its
SSI number, and today still types the name and the coordinates by hand. They
should be able to paste the link or the number and have the site filled in.

The issue's fallback, a field to hold the SSI link, already exists: a site's
Website field on the Contact card.

**Goals**

- Fill a site's name, position and Website from an SSI dive site link or
  number.
- Fill the place names (country, region and the rest) the way every other
  position source in the editor does.
- Never lose anything the diver typed.

**Not in this change**

- A stored SSI ID. The link in Website records where the site came from.
- SSI's description and photo. They are SSI's wording and images, and the
  site catalogue already keeps no wording from the pages it reads.
- Maximum depth. The page gives it only inside a sentence ("can reach a depth
  of 22 meters"), so reading it would be a guess.
- The web build. SSI's pages send no CORS header, so a browser may not read
  them.
- Searching SSI by name, refreshing a site from SSI later, or filling many
  sites at once.
- Pages from other dive site directories.

**What would make it a failure**

- A typed value silently replaced.
- A diver told "no such site" when the page in fact could not be reached or
  read.
- The app asking any address other than SSI's own locator for a pasted link.

## How often this happens

Once per site, and only for divers who log sites SSI lists. That is a real
group, since SSI is one of the large agencies, but an occasional act for each
of them and never for most divers. The design is sized to that: a quiet entry
point, the existing fill-the-empty-fields flow, and nothing stored that needs
a schema rung or sync.

## What SSI offers

SSI's dive site locator is scubago.com. Checked on 2026-12-25:

- There is no API. Each site has a public page,
  `https://www.scubago.com/en/explore/divesite/<slug>-<id>`, and the page
  answers to the number alone: `.../divesite/107845`.
- The number is SSI's own site ID: SSI's image server files that site's
  photos under `divesites/10/78/45/`.
- The page carries one `application/ld+json` block, a schema.org `Place`
  with `name`, `url`, `geo` (`GeoCoordinates` with `latitude` and
  `longitude`), `description`, `image` and `containedInPlace`.
- An unknown number redirects to `/en/404`, which answers 200 with no such
  block.
- The page is served to the app's own user agent
  (`LocationService.userAgent`). Neither site's `robots.txt` closes these
  pages to ordinary clients, and the terms of use say nothing on automated
  reading in either direction.

## Approaches

Where the details come from:

| Approach | Trade-off |
| --- | --- |
| **Read the SSI page (picked)** | Name and exact position from one paste; no schema change; breaks if SSI changes its markup; no web build |
| The same, plus a stored SSI ID | Could drive a later refresh or a "View on SSI" button; a schema rung and sync work for an occasional act |
| Link only | Nothing to break; the diver still types the coordinates, which is the complaint |

Where the action sits:

| Approach | Trade-off |
| --- | --- |
| **Location card, beside the other position sources (picked)** | Open on every new site; one more quiet text button in a row that exists; sits where the position it fills lives |
| Header, under the name | Most visible, as a dive center's "Search for details"; an SSI button at the top of every site for every diver |
| Contact card, under Website, once it holds an SSI link | Seen by nobody else; Contact is not open on a new site, a bare number cannot go in Website, and few would find it |

The maintainer picked the rows marked above. Everything below is a proposal by
the author of this document.

## The button

"From SSI" is a third text button on the Location card's editor, after "Use my
location" and "Pick from map", with the same style and size. It is off while
one of those is busy, as they are for each other. It is not built on the web.

## The sheet

```
 Fill from SSI
 [ Link or dive site ID                  ] (Fill)
 Paste a link to the site's page on scubago.com, SSI's dive
 site locator, or the number at the end of it.
```

- It follows the dive center search sheet: scroll-controlled, safe area, drag
  handle, the keyboard up on the box.
- Fill, or Enter, reads the box. Fill is off while the box is blank or a read
  is running. Typing alone never asks SSI anything.
- Fill sits beside the box, and under it when the box would be left less
  than 200 wide: a small phone, a large text size, a long word for Fill.
- While it reads, the box and Fill are off and a progress line shows.
- What the box may hold: digits alone, or a link, with an `http` or `https`
  scheme or with none, whose host is `scubago.com` or `www.scubago.com` and
  whose path holds `/explore/divesite/` followed by a segment that ends in
  digits (with or without a language segment before `explore`). Surrounding
  spaces are dropped, and so are zeros that lead the number. A link may come
  with the words it was copied with, in brackets or quotes, or with a full
  stop after it: the first word that is such a link is read. A number counts
  only alone (a number among words is not the site's), in ASCII, full-width
  or Arabic-Indic digits. Anything else is "That isn't an SSI dive site link or number",
  said under the box without asking SSI.
- Three outcomes stay in the sheet, each in its own words: that one; "SSI
  has no dive site with that number" (the redirect to the 404 page); and
  "Couldn't read the page from SSI" with Try again (no connection, a timeout
  of 10 seconds, a status other than 200, a redirect off the locator, or a
  page with no readable place, which includes a page about another site).
- A place that was read closes the sheet and fills the site, unless the
  diver has dismissed the sheet meanwhile: a read that ends while it leaves
  fills nothing and closes nothing else. A sheet that another page has
  covered meanwhile (a dialog the app opened) is closed from under it, and
  still fills the site.

## The read

- The app builds the address itself from the digits:
  `https://www.scubago.com/en/explore/divesite/<digits>`. The pasted text is
  never used as an address, so a link can only ever lead to SSI's locator.
- One GET per press of Fill, with the app's own user agent, through
  `createPlatformHttpClient`. Nothing is cached and nothing runs in the
  background. The 10 seconds are for the whole read, redirects included,
  and a request that runs out of them is ended, not left running: the
  client is told to end it, and the service stops reading its answer whether
  or not the client does.
- A redirect is followed only on the locator, and never to the page of
  another dive site: that page may hold a place with no address, which would
  be read as the site that was asked for.
- The blocks are found in one pass over the page, each script taken from
  its opening tag to its closing one, so a page of tags that never close
  cannot hold the app.
- A place with no address on the locator stands for the site only when no
  place on the page names the site, and never when one names another dive
  site: what such a page lists beside that site is not the site asked for.
- The reader takes the first `application/ld+json` block that holds a
  `Place` (alone, in a list, or in an `@graph`) and reads `name`, `geo` and
  `url`. A latitude outside -90 to 90, a longitude outside -180 to 180, or
  one of the pair missing, is no position. `url` is kept only when it is an
  `https` address on scubago.com; otherwise the address the app asked stands
  in. A place with neither a name nor a position is unreadable.
- Before the sheet closes, a place with a position also gets the app's own
  place lookup (`LocationService.reverseGeocode`, in the diver's place name
  language), as "Use my location" does. A lookup that fails, finds nothing,
  or takes more than 8 seconds does not stop the fill.
- An answer of more than 4 MB, about ten times a site page, is unreadable
  and is not kept. A name is cut at 200 characters, and loses what text
  cannot be drawn from: half of a surrogate pair, control characters.
- The Website is the path of the page's `url` on `https://www.scubago.com`,
  without any query, port or user info that address carries.
- The log names the reason a read failed (status, timeout, unreadable) and
  never the link or number the diver entered.

## Filling

The fill changes the sitting only; nothing is saved until the diver saves.

| Detail | Filled when |
| --- | --- |
| Name | it is blank |
| Position | the site has none, and no half-typed coordinates are in the rows |
| Website | it is blank |
| Country, region, city, body of water | each is blank, and the position was filled |

- The position goes through `moveSiteTo` and `scheduleAltitudeAfterMove`, so
  place names, the country's code and an empty altitude behave exactly as
  after "Pick from map".
- Place names come only with a position this fill set. An existing position
  is the diver's, and SSI's place says nothing about it.
- A message says how many details were filled, with Undo, in the words the
  dive center fill uses; with nothing to fill it says so and has no Undo. The
  position counts as one detail.
- Undo puts back each field the fill set, except any the diver has changed
  since. With the position goes the altitude that position brought: left
  behind, it would outlast the position, since a later move fills only an
  empty altitude. It goes too when the diver has moved the site since: their
  position stays, the altitude of the place SSI gave does not, and the
  altitude of their own position is then looked up.
- A filled Website opens the Contact card, without moving the diver to it:
  a new site does not lay that card out, and the fill should be in view.

## Also changed

- `PRIVACY.md`: SSI's dive site locator joins the table of services, with a
  sentence saying that "From SSI" sends the site number to scubago.com, which
  also sees the IP address, and only when the diver presses Fill.
- `docs/user/dive-sites.md`: "From SSI" under Location.
- Every string is localized in each language the app ships.

## Calls made by the author

- No remote off-switch. Place lookups have one because OpenStreetMap's usage
  policy asks for it; SSI publishes no such policy, and a read that stops
  working already says "Couldn't read the page from SSI". Stopping the
  feature would take an app release.
- The page is always asked in English (`/en/`). Only the name and position
  are read, and the place names come from the app's lookup in the diver's
  own language.
- The Website value is the page's own `url`, which keeps the readable slug.

## Left to the builder

- Telling the 404 redirect from an unreadable page (reading the redirect
  without following it, or the final address).
- How the coordinate rows tell the sitting that they hold a half-typed
  position, as the dive center Map card does.
- Whether an altitude found for a position that Undo takes away is taken
  away with it. (It is: see Filling.)
- Where the reader, service, provider and sheet live under
  `lib/features/dive_sites/`, following the dive center search files.

## Testing

- The link and number reader: every accepted and refused shape, including
  other hosts, a look-alike host (`scubago.com.example`), a path with no
  digits, and surrounding spaces.
- The page reader: a saved copy of a real page's JSON-LD, a list and an
  `@graph`, a place with no `geo`, coordinates out of range or as text, and a
  page with no block.
- The service, over a fake client: found, the 404 redirect, a refusal, a
  timeout, no connection; and that the address asked is the built one.
- The fill: each "filled when" row, the count, and Undo with a field changed
  since.
- The sheet and button as widgets: each outcome, the busy state, and no
  button on the web. A long site name and a long pasted link wrap on a phone
  width.
