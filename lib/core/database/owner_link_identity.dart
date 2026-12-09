/// The id of the `media_owner_links` row linking [mediaId] to the record
/// [ownerId] of [kind] (issue #5272). [kind] is the owner kind's storage
/// name: `dive`, `site`, `trip`, `equipment` or `diveCenter`.
///
/// Derived from the link, so every device that makes the same link makes
/// the same row, and a tombstone written on one device matches the link
/// another device would make. Plain text rather than a hashed uuid so the
/// v433 owner-column triggers can build it in SQL ([ownerLinkIdSql]). The
/// form is frozen: changing it would fork every link in a synced fleet.
String mediaOwnerLinkId(String mediaId, String kind, String ownerId) =>
    '$mediaId:$kind:$ownerId';

/// The id of the `document_owner_links` row linking [documentId] to the
/// record [ownerId] of [kind] (issue #5272): `dive`, `site`, `trip`,
/// `equipment`, `course`, `certification`, `buddy` or `diveCenter`. Frozen
/// like [mediaOwnerLinkId]; the tables are apart, so the two never collide.
String documentOwnerLinkId(String documentId, String kind, String ownerId) =>
    '$documentId:$kind:$ownerId';

/// [mediaOwnerLinkId] / [documentOwnerLinkId] as SQL over the expressions
/// [itemId] and [ownerId].
String ownerLinkIdSql(String itemId, String kind, String ownerId) =>
    "$itemId || ':$kind:' || $ownerId";
