/// Raw SQL over a photo's or video's owners, for queries that cannot use
/// the Drift expressions of `MediaOwnerLinkRepository` (issue #5272). The
/// owners are `media_owner_links` rows; the `media` columns of the same
/// names are always null from v433.
library;

/// The first record a media row [alias] links to through [column]
/// (`dive_id`, `site_id`, `trip_id`, `equipment_id` or `dive_center_id`),
/// or NULL: the one a join that needs a single owner per photo uses.
String mediaFirstOwnerSql(String alias, String column) =>
    '(SELECT ol.$column FROM media_owner_links ol '
    'WHERE ol.media_id = $alias.id AND ol.$column IS NOT NULL '
    'ORDER BY ol.created_at, ol.id LIMIT 1)';

/// True when the media row [alias] links through [column] to the record
/// [ownerSql] (an SQL expression or `?`).
String mediaOwnedBySql(String alias, String column, String ownerSql) =>
    'EXISTS (SELECT 1 FROM media_owner_links ol '
    'WHERE ol.media_id = $alias.id AND ol.$column = $ownerSql)';

/// True when the media row [alias] links to any record through [column].
String mediaHasOwnerSql(String alias, String column) =>
    'EXISTS (SELECT 1 FROM media_owner_links ol '
    'WHERE ol.media_id = $alias.id AND ol.$column IS NOT NULL)';
