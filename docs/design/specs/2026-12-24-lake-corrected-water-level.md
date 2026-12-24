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
- The key of both views uses `LakePackCoverage.revisionOf`, the archive and
  level pair the depth grids already use as their revision.
- `FirstViewState.empty` and `LakeViewStatus.empty` stand for "every wanted tile
  answered, none has terrain". The lake map shows its existing "no lake data"
  message, and a site's pane falls back to its seascape, as it does when a lake
  cannot be loaded.

## Decisions

| Question | Chosen | Rejected | Why |
| --- | --- | --- | --- |
| Where to correct the level | When the view picks its water | Rewriting the entry kept beside the copy | No write to coordinate with downloads and removals. The published manifest is kept on the device, so the corrected level holds offline too. |
| What the key holds | Archive and level | The whole water | A corrected name or URL must not cost the diver the camera and every loaded tile. |
| Message for an empty lake | "No lake data is available.", no retry | The "could not be loaded, check the connection" message | The tiles did answer, so the connection is not the cause and a retry would change nothing. |
| When a view counts as empty | No answered tile has a mesh | No tile is drawn | A tile uploaded in this frame is drawn in the next one. For that frame the view would count as empty, and a site's pane would drop the lake for its seascape. |

## Limit

With no published manifest on the device (none was ever kept, or the pack was
withdrawn), the lakes are listed from the entries beside the copies, with the
level each was downloaded with.
