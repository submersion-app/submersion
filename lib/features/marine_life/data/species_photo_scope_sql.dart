import 'package:submersion/core/data/visibility/visibility_filter.dart';

/// The media row `m` is one of a diver's: on no dive, or on a dive of the
/// diver (issue #5272: a photo names its dives in owner links), and not on a
/// trip the diver may not see. Binds the diver's id twice.
///
/// What a species' pictures are drawn from, so a cover is judged by the rule
/// it is shown by.
final speciesPhotoInScopeSql =
    '(NOT EXISTS (SELECT 1 FROM media_owner_links dl WHERE dl.media_id = m.id '
    'AND dl.dive_id IS NOT NULL) OR EXISTS (SELECT 1 FROM media_owner_links dl '
    'JOIN dives dd ON dd.id = dl.dive_id WHERE dl.media_id = m.id '
    'AND dd.diver_id = ?)) '
    "AND ${VisibilityFilter.tripMediaVisibleSql('m', '?')}";
