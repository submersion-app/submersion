part of 'media_viewer_page.dart';

/// The live record of the item on screen.
extension _ViewerHydrate on _MediaViewerPageState {
  /// Resolves the live record for the item on screen when the caller passed a
  /// lean one.
  ///
  /// Two things make the passed item untrustworthy for dive context. The
  /// Media section's library query hydrates rows without the enrichment join
  /// on purpose (grids never render photo-time depth), so its items always
  /// carry `enrichment == null`. And [MediaViewerPage.mediaList] is an
  /// immutable snapshot taken when the route was pushed, so a re-link since
  /// then leaves it reporting the *old* dive link, or none at all.
  ///
  /// Reading the one item actually on screen straight from the database
  /// settles both: the library keeps its lean grid, and the viewer keeps
  /// showing the truth. [mediaByIdProvider] self-invalidates on media and
  /// enrichment changes, so a re-link or a backfill that happens while the
  /// viewer is open lands too.
  ///
  /// Deliberately unconditional. Skipping the read for a snapshot that
  /// already carries an enrichment would save one keyed lookup on the
  /// dive-detail path, but a snapshot holding an enrichment is no more
  /// current than one holding none: both were captured when the route was
  /// pushed. Trusting it is what produced this class of bug twice already,
  /// so the rule is that the on-screen item always comes from the database.
  /// The passed item stands in only while the read is in flight.
  MediaItem _hydrate(MediaItem item) => widget.scratch != null
      ? item
      : ref.watch(mediaByIdProvider(item.id)).value ?? item;
}
