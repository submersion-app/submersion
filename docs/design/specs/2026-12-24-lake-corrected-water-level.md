# Corrected water level and empty lakes in the 3D lake map

Issue: #6127. Part of the 3D lake map, see
[2026-12-13-lake-map-integration.md](2026-12-13-lake-map-integration.md).

## Problem

1. A pack release can correct a lake's `waterLevelM` while its archive (SHA-256)
   stays the same. The depth grids use the published level. The 3D views took
   the level from the entry kept beside the offline copy, which is written once,
   so they kept drawing the old level. Their key left the level out too, so an
   open view would not have rebuilt.
2. A lake whose wanted tiles all answered with nothing to draw was reported as
   drawn, and the view stayed blank.

## Design

- `lakeToDraw(water, copy)` picks what a 3D view draws: the published water,
  unless the offline copy is another archive revision. Only then does the
  copy's own entry apply, because its box, zoom range and level belong to it.
  Tiles still come from the copy, which is found by the archive's checksum.
- The entry beside the copy is brought in line with the published water when
  the copy is looked up (`LakeOfflineStore.refreshEntry`), for as long as the
  copy's archive is the published one. A later release that replaces the archive
  then leaves the copy with its corrected level.
- The key of both views uses `LakePackCoverage.revisionOf`, the archive and
  level pair the depth grids already use as their revision.
- `FirstViewState.empty` and `LakeViewStatus.empty` stand for "every wanted tile
  answered, none has data". The lake map shows its existing "no lake data"
  message, and a site's pane falls back to its seascape, as it does when a lake
  cannot be loaded. The pane remembers which archive gave no terrain, and why.
  It tries the lake again when it would read another archive: a release replaced
  it, or an older offline copy was removed. A lake that could not be loaded is
  also tried again when the network changes or its copy is downloaded; an empty
  archive is not, since it would answer the same again.
- An offline copy is checked by its SHA-256 alone. The published size does not
  count, so a release that lists a wrong one cannot get a good copy deleted.

## Decisions

| Question | Chosen | Rejected | Why |
| --- | --- | --- | --- |
| Where to correct the level | When the view picks its water, and in the entry beside the copy | Only one of the two | Picking alone loses the correction once a release replaces the archive and the copy is not updated yet. Rewriting alone shows the old level when the write fails. |
| What the key holds | Archive and level | The whole water | A corrected name or URL must not cost the diver the camera and every loaded tile. |
| Message for an empty lake | "No lake data is available.", no retry | The "could not be loaded, check the connection" message | The tiles did answer, so the connection is not the cause and a retry would change nothing. |
| When a view counts as empty | No answered tile has any data | No tile is drawn, or none has a mesh | A tile uploaded in this frame is drawn in the next one, and data too thin for a coarse tile is drawn by finer ones the camera may not want yet. Counted as empty, a site's pane would drop the lake for its seascape for good. |

## Limit

A correction reaches the entry only when the lake is looked up while its archive
is still the published one. A diver who skips that release keeps the older level
until the copy is updated.
