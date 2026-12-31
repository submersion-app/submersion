# Media library scrubber

Date: 2026-12-06. Release: v1.8.8. Issue: #5449; the PR closes it.

## Intent

The Dives list has a scrubber: hovering the end edge shows a thumb, and
dragging it opens a panel of markers with the current value, reaching every
dive the list shows, loaded or not. The Media library (Photos/Videos tab,
Library section) has only the platform scrollbar. Divers with large photo
libraries need the same fast, labelled navigation, and the two lists should
behave the same way.

## Goals

- The Library's Grid, By dive and Timeline views get the scrubber the Dives
  list has, through the shared `ListScrubber`
  (`lib/shared/widgets/list_scrubber/`): hover reveal on the end edge, the
  drag panel, markers, the current value and its detail line, the loading
  panel, the idle fade and the reveal timings.
- It reaches the whole library under the active filter and sort, not just
  the loaded pages. A drop past the loaded photos loads through the dropped
  photo and lands on it.
- The thumb, its labels and the grid stay in step exactly, despite justified
  rows holding different numbers of photos and By dive group headers.

## Non-goals

- The Map view (no scrolling list).
- Other media grids (a dive's photos, a site's photos, trip galleries, the
  Documents tab, gear gallery).
- Changing how the Dives scrubber looks or behaves.

## Anti-goals

- The Dives scrubber must not change in any way a diver can see. Its
  straight-line slot mapping stays as it is.
- Labels must never disagree with the grid under the thumb: the index must
  use the same order as the grid's pages.

## Approaches considered

1. **Mirror Dives as is.** A whole-library index, a scrubber wrapper, and a
   `loadThrough`, with `ListScrubber`'s straight-line mapping from photo
   index to scroll offset. Least risk to Dives, but the grid drifts from the
   label during a drag, worst in By dive with many small dives, because rows
   hold different photo counts and each group adds a header.
2. **Mirror Dives, plus exact positioning (chosen).** As 1, and
   `ListScrubber` takes an optional mapping between slots and scroll offsets.
   Media supplies it from `JustifiedMediaTable`, which already knows every
   cell's rect. Dives passes none and keeps the straight line.
3. **Labels from loaded photos only, no index.** Dropped: it cannot reach
   the whole library.

Eric picked approach 2 (2026-12-06).

## Design

### Labels (approved)

The markers follow the order the grid is actually in.

| View | Sort | Markers | Value | Detail line |
| --- | --- | --- | --- | --- |
| Grid | Date taken | Years, and months when the span is short, as Dives does (`dive_scrubber_labels.dart`) | The photo's date | Its dive (`#412 Blue Hole`), else none |
| Grid | File name | First letters | File name | none |
| Grid | File size | Size steps | Formatted size | none |
| By dive | any | One per group, thinned by `thinMarkers` | The group's header text (`#412 Blue Hole`, a site, a gear item, a dive center, Unlinked) | The dive's date, for a dive group |
| Timeline | any | Years and months | The day | none |

All views and sorts: favourite photos get ticks on the track in
`AppColors.favorite`, as favourite dives do. Under the date sort in Grid,
the context column gets a stripe per dive run and the density column gets
photo counts per month, mirroring Dives' trip stripes and month bars. Dates
use the active diver's date format and sizes the app's byte formatter.

### Index

- `MediaLibraryRepository.getScrubberIndex(diverId, filter, sort, grouping)`
  returns every library row in exactly `getPage`'s order (the same group
  keys, sort expression and id tiebreak, the same where clause), carrying
  only what the labels read: id, date key, name key, size key, favourite
  flag, dive id, dive number, dive date, site name, and the By dive group
  identity and header fields. It shares the ordering code with `getPage` so
  the two cannot drift.
- `MediaScrubberEntry` (domain entity) and `MediaScrubberIndex` hold the
  entries and the library notifier they were read for (`builtFor`). A new
  diver, filter, sort or grouping builds a new notifier, so matching it
  matches the query, without the scrubber watching the diver itself.
- `mediaScrubberIndexProvider` (autoDispose) refetches on every library
  change tick (`watchLibraryChanges`) and for each new notifier.
  `MediaLibraryState` gains a `revision`, changed by a reload from the top
  only when the loaded rows change; the provider reads the index once the
  first page has landed (revision not 0) and the library holds 40 photos or
  more to load. `scrubberWanted` still hides the scrubber when the content
  is short.
- Refetch cost (builder's call, settled in review): the library's change
  stream ticks for many tables, so a long import or hashing run reloads the
  library over and over. The index refetches on every change tick, once a
  change, so labels for unloaded photos never go stale, but its reads are coalesced like the
  notifier's own: at most one index read runs and one waits, the waiting one
  absorbing any further reloads. The previous index stays in use until the
  new one lands, as in Dives, for the loaded rows it still lists in order,
  so reloads that keep the order (hashing, enrichment) never blank the
  scrubber. A reload that changes the order of loaded rows, such as newer
  photos arriving at the top, shortens or empties that run until the new
  index lands: the old one would label the wrong photos there.

### Exact positioning

`ListScrubber` gains an optional `ListScrubberMapping` with two functions
over the loaded slots: the scroll offset that shows a slot (fractional slots
interpolate between neighbours), and the fractional slot at a scroll offset.
When it is null the existing `scrollForSlot` and `slotPositionForScroll` are
used, so Dives is untouched. Track placement (`trackForSlot`) stays
proportional to slot count in both cases.

Media builds the mapping from the current `JustifiedMediaTable`: slot `i` is
loaded entry `i`, its cell is `tileCellOf(section, index)`, and its offset is
the top of its row plus the view's top padding, clamped to the scroll
extent. The first photo of a By dive or Timeline group maps to its group's
first header, so landing there shows the header.

### Scroll controller

`JustifiedMediaScrollView` has no `ScrollController` on purpose, to stay the
page's primary scroll view. The scrubber attaches through the primary
controller (`PrimaryScrollController`), or the view is given one in a way
that keeps it primary; the builder chooses, and keeps the scroll-to-top tap
and the wheel zoom behaviour (`MediaThumbnailWheelZoomPhysics`) working.

### Landing

As Dives' `_land`: a drop on a loaded photo leaves the grid where the drag
put it when the photo is fully in view, otherwise scrolls only as far as it
takes to show it. A drop past the loaded photos shows the loading panel,
calls `MediaLibraryNotifier.loadThrough(id, targetIndex)` (queued on the
paging queue, reads from the top through the target plus a page, reports
whether the photo is loaded), then places the photo at the top. Only the
latest drop lands.

### Wiring

`MediaLibraryScrubber` (in `lib/features/media/presentation/widgets/`) wraps
the scroll view in `MediaLibraryGrid` and `MediaLibraryGroupedList`, builds
and caches the slots, markers, ticks, stripes and density from the index the
way `DiveListScrubber._refreshCache` does, and supplies the mapping. Works in
selection mode, at phone and desktop widths, and on touch (the thumb shows
while scrolling, as in Dives).

## Range of divers

- 5 photos: no index fetched, no scrubber.
- 50,000 photos: one light index query; markers thinned; drop past the
  loaded pages loads through in one read.
- By dive with hundreds of one-photo dives: exact mapping keeps the label on
  the group under the thumb.
- Long file names and dive names: the panel's band wraps or ellipsizes as
  Dives' does.

## Testing

TDD. Unit tests for the index query order (matches `getPage` across every
sort, direction and grouping, including ties), the label, marker and
favourite builders, the mapping (exact offsets, interpolation, clamping,
group headers), and `loadThrough`. Widget tests: hover reveal, drag labels,
drop landing (loaded and unloaded), Dives scrubber unchanged with no mapping.

## Left to the builder

- The exact index-fetch threshold.
- How the scrubber reaches the primary scroll controller.
- File-size marker steps and the letter marker rule for digits and symbols.
